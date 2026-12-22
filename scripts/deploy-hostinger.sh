#!/usr/bin/env bash
# Deploy SmartMappia to the Hostinger shared hosting account.
#
# Topology (see DEPLOYMENT-PLAN.md §1):
#   ~/smartmappia-api               Node API (SQLite runtime, Passenger app root)
#   ~/smartmappia-web/current  ->   active built SPA (FRONTEND_DIST_DIR)
#   public_html/.htaccess           tracked in git; restored by Hostinger's
#                                   generic Git auto-deploy on every push
#
# The SPA intentionally does NOT live inside public_html, because Hostinger's
# Git auto-deploy wipes that directory with a fresh clone on every push to main.
#
# Usage: scripts/deploy-hostinger.sh [options]
set -euo pipefail

ROOT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
APP_DIR="$ROOT_DIR/smartmappia-web-main"
ENV_FILE="$ROOT_DIR/.smartmappia-server-credentials.env"
SITE_URL="${SITE_URL:-https://www.smartmappia.com}"

usage() {
  cat <<'EOF'
Usage: scripts/deploy-hostinger.sh [options]

Builds the frontend, uploads a new release, syncs the backend code, switches
the live frontend symlink, restarts Passenger and smoke-tests the live site.

Options:
  --skip-tests     Skip backend + frontend unit tests before deploying.
  --skip-build     Reuse the existing frontend/dist build.
  --skip-backend   Deploy only the frontend.
  --rollback       Switch current back to the previous frontend release,
                   restart Passenger and smoke-test.
  -h, --help       Show this help.

Environment overrides: SITE_URL, HOSTINGER_SSH_HOST, HOSTINGER_SSH_PORT,
HOSTINGER_SSH_USER, HOSTINGER_API_ROOT, HOSTINGER_FRONTEND_ROOT.
Defaults are read from .smartmappia-server-credentials.env.
EOF
}

env_value() {
  local key="$1" line
  [ -f "$ENV_FILE" ] || return 0
  line="$(grep -m1 -E "^${key}=" "$ENV_FILE" || true)"
  line="${line#*=}"
  line="${line%$'\r'}"
  line="${line%\"}"
  line="${line#\"}"
  printf '%s' "$line"
}

log() { printf '\n==> %s\n' "$*"; }
fail() { printf '\nERROR: %s\n' "$*" >&2; exit 1; }

SKIP_TESTS=0
SKIP_BUILD=0
SKIP_BACKEND=0
ROLLBACK=0

for arg in "$@"; do
  case "$arg" in
    --skip-tests) SKIP_TESTS=1 ;;
    --skip-build) SKIP_BUILD=1 ;;
    --skip-backend) SKIP_BACKEND=1 ;;
    --rollback) ROLLBACK=1 ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; fail "Unknown option: $arg" ;;
  esac
done

SSH_HOST="${HOSTINGER_SSH_HOST:-$(env_value HOSTINGER_SSH_HOST)}"
SSH_HOST="${SSH_HOST:-178.16.135.22}"
SSH_PORT="${HOSTINGER_SSH_PORT:-$(env_value HOSTINGER_SSH_PORT)}"
SSH_PORT="${SSH_PORT:-65002}"
SSH_USER="${HOSTINGER_SSH_USER:-$(env_value HOSTINGER_SSH_USER)}"
SSH_USER="${SSH_USER:-u805024096}"
WEB_ROOT="${HOSTINGER_WEB_ROOT:-$(env_value HOSTINGER_WEB_ROOT)}"
WEB_ROOT="${WEB_ROOT:-/home/$SSH_USER/domains/smartmappia.com/public_html}"
API_ROOT="${HOSTINGER_API_ROOT:-$(env_value HOSTINGER_API_ROOT)}"
API_ROOT="${API_ROOT:-/home/$SSH_USER/smartmappia-api}"
FRONTEND_ROOT="${HOSTINGER_FRONTEND_ROOT:-$(env_value HOSTINGER_FRONTEND_ROOT)}"
FRONTEND_ROOT="${FRONTEND_ROOT:-/home/$SSH_USER/smartmappia-web}"

SSH_TARGET="$SSH_USER@$SSH_HOST"
SSH_OPTS=(-o BatchMode=yes -o ConnectTimeout=15 -p "$SSH_PORT")
RSYNC_RSH="ssh -o BatchMode=yes -o ConnectTimeout=15 -p $SSH_PORT"

ssh_remote() { ssh "${SSH_OPTS[@]}" "$SSH_TARGET" "$@"; }

restart_passenger() {
  ssh_remote "mkdir -p '$API_ROOT/tmp' && touch '$API_ROOT/tmp/restart.txt'"
}

run_smoke() {
  bash "$ROOT_DIR/scripts/smoke-test-hostinger.sh" "$SITE_URL"
}

ssh_remote 'true' >/dev/null || fail "Cannot SSH to $SSH_TARGET"
ssh_remote "test -d '$API_ROOT' && test -f '$API_ROOT/server.js'" || fail "API directory not found at $API_ROOT"
ssh_remote "mkdir -p '$FRONTEND_ROOT/releases'"

if [ "$ROLLBACK" = 1 ]; then
  log "Rolling back the frontend to the previous release"
  target="$(ssh_remote "cd '$FRONTEND_ROOT' && [ -L previous ] && readlink previous" || true)"
  [ -n "$target" ] || fail "No previous release recorded at $FRONTEND_ROOT/previous"
  current="$(ssh_remote "cd '$FRONTEND_ROOT' && [ -L current ] && readlink current" || true)"
  ssh_remote "cd '$FRONTEND_ROOT' && ln -sfn '$target' current.next && mv -Tf current.next current && if [ -n '$current' ]; then ln -sfn '$current' previous.next && mv -Tf previous.next previous; fi"
  restart_passenger
  sleep 3
  run_smoke
  log "Rolled back to $target"
  exit 0
fi

# ---------------------------------------------------------------------------
# Preflight
# ---------------------------------------------------------------------------
log "Preflight"
cd "$ROOT_DIR"

if [ -n "$(git status --porcelain)" ]; then
  fail "Working tree has uncommitted changes — commit or stash them before deploying."
fi

branch="$(git rev-parse --abbrev-ref HEAD)"
if [ "$branch" != "main" ]; then
  printf 'WARNING: deploying branch %s (expected main)\n' "$branch" >&2
fi

remote_dist_dir="$(ssh_remote "grep -m1 '^FRONTEND_DIST_DIR=' '$API_ROOT/.env' 2>/dev/null | cut -d= -f2-" | tr -d '\r' || true)"
if [ "$remote_dist_dir" != "$FRONTEND_ROOT/current" ]; then
  fail "API .env has FRONTEND_DIST_DIR='$remote_dist_dir', expected '$FRONTEND_ROOT/current'. Update it before deploying."
fi

echo "Target: $SSH_TARGET"
echo "API:    $API_ROOT"
echo "SPA:    $FRONTEND_ROOT/current (FRONTEND_DIST_DIR)"
echo "Commit: $(git rev-parse --short HEAD) $(git log -1 --format=%s)"

# ---------------------------------------------------------------------------
# Verify locally
# ---------------------------------------------------------------------------
if [ "$SKIP_TESTS" = 0 ]; then
  log "Backend tests"
  (cd "$APP_DIR/backend" && npm test)
  log "Frontend tests"
  (cd "$APP_DIR/frontend" && npm test)
fi

if [ "$SKIP_BUILD" = 0 ]; then
  log "Building the frontend for $SITE_URL"
  (
    cd "$APP_DIR/frontend"
    VITE_API_BASE="$SITE_URL" VITE_SUPABASE_URL= VITE_SUPABASE_ANON_KEY= npm run build
  )
fi
[ -f "$APP_DIR/frontend/dist/index.html" ] || fail "frontend/dist/index.html is missing"

# ---------------------------------------------------------------------------
# Upload a new immutable frontend release
# ---------------------------------------------------------------------------
RELEASE="$(date -u +%Y%m%dT%H%M%SZ)-$(git rev-parse --short HEAD)"
log "Uploading frontend release $RELEASE"
ssh_remote "mkdir -p '$FRONTEND_ROOT/releases/$RELEASE'"
COPYFILE_DISABLE=1 rsync -az --delete --exclude='._*' --exclude='.DS_Store' \
  -e "$RSYNC_RSH" "$APP_DIR/frontend/dist/" "$SSH_TARGET:$FRONTEND_ROOT/releases/$RELEASE/"

# ---------------------------------------------------------------------------
# Sync backend source (main is the source of truth; server-only state excluded)
# ---------------------------------------------------------------------------
if [ "$SKIP_BACKEND" = 0 ]; then
  log "Syncing backend code from main"

  backup_dir="$(ssh_remote "ts=\$(date -u +%Y%m%dT%H%M%SZ); d=\"\$HOME/smartmappia-backups/deploy-\$ts\"; mkdir -p \"\$d\" && cp -a '$API_ROOT/.env' \"\$d/api.env\" && cp -a '$API_ROOT/data' \"\$d/data\" >/dev/null 2>&1 || true; printf '%s' \"\$d\"")" \
    || backup_dir=""
  if [ -n "$backup_dir" ]; then echo "Server backup: $backup_dir"; fi

  lock_before="$(ssh_remote "sha256sum '$API_ROOT/package-lock.json' 2>/dev/null | cut -d' ' -f1" || true)"
  COPYFILE_DISABLE=1 rsync -az --delete --checksum \
    --exclude='/.env' --exclude='/data/' --exclude='/node_modules/' --exclude='/tmp/' \
    --exclude='/stderr.log' --exclude='/server.log' --exclude='._*' --exclude='.DS_Store' \
    -e "$RSYNC_RSH" "$APP_DIR/backend/" "$SSH_TARGET:$API_ROOT/"
  lock_after="$(ssh_remote "sha256sum '$API_ROOT/package-lock.json' 2>/dev/null | cut -d' ' -f1" || true)"
  if [ "$lock_before" != "$lock_after" ]; then
    log "Dependencies changed — installing production dependencies on the server"
    ssh_remote "cd '$API_ROOT' && PATH=\"\$HOME/node22/bin:\$PATH\" npm install --omit=dev --no-audit --no-fund"
  else
    echo "Dependencies unchanged — skipping npm install"
  fi
fi

# Hostinger's generic Git auto-deploy normally restores this file from the
# tracked repo copy; re-upload it so a manual deploy also self-heals.
log "Restoring the tracked public_html/.htaccess"
COPYFILE_DISABLE=1 scp -q -P "$SSH_PORT" -o BatchMode=yes "$ROOT_DIR/.htaccess" "$SSH_TARGET:$WEB_ROOT/.htaccess"

# ---------------------------------------------------------------------------
# Switch the live release, restart Passenger, smoke-test
# ---------------------------------------------------------------------------
old_release="$(ssh_remote "cd '$FRONTEND_ROOT' && [ -L current ] && readlink current" || true)"
log "Activating frontend release $RELEASE"
ssh_remote "cd '$FRONTEND_ROOT' && ln -sfn 'releases/$RELEASE' current.next && mv -Tf current.next current"
if [ -n "$old_release" ] && [ "$old_release" != "releases/$RELEASE" ]; then
  ssh_remote "cd '$FRONTEND_ROOT' && ln -sfn '$old_release' previous.next && mv -Tf previous.next previous"
fi

restart_passenger
sleep 3

log "Smoke-testing $SITE_URL"
run_smoke

log "Deployed $RELEASE ($(git rev-parse --short HEAD))"
printf 'Rollback: scripts/deploy-hostinger.sh --rollback\n'
