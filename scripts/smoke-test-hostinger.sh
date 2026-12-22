#!/usr/bin/env bash
# Smoke-test the live SmartMappia site after a deployment.
#
# Usage: scripts/smoke-test-hostinger.sh [site-url]
set -uo pipefail

BASE_URL="${1:-${SITE_URL:-https://www.smartmappia.com}}"
BASE_URL="${BASE_URL%/}"
APEX_URL="${BASE_URL/https:\/\/www./https://}"

TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT
RESPONSE="$TMP_DIR/response"

pass=0
fail=0

ok() {
  printf '  PASS  %s\n' "$1"
  pass=$((pass + 1))
}

bad() {
  printf '  FAIL  %s\n' "$1"
  fail=$((fail + 1))
}

check() { # label expected-status url
  local label="$1" expected="$2" url="$3" code
  code=$(curl -sS --max-time 30 -o "$RESPONSE" -w '%{http_code}' "$url" 2>/dev/null || true)
  code="${code:-000}"
  if [ "$code" = "$expected" ]; then
    ok "$label (HTTP $code)"
    return 0
  fi
  bad "$label (HTTP $code, expected $expected)"
  return 1
}

echo "Smoke-testing $BASE_URL"

# ---------------------------------------------------------------------------
# Public routes + SPA bundle
# ---------------------------------------------------------------------------
if check "Homepage" 200 "$BASE_URL/"; then
  if grep -q 'id="root"' "$RESPONSE"; then
    ok "Homepage serves the SPA shell"
  else
    bad "Homepage response is not the SPA shell"
  fi
  asset="$(grep -oE '/assets/index-[^"]+\.js' "$RESPONSE" | head -1 || true)"
  if [ -n "$asset" ]; then
    check "SPA bundle ($asset)" 200 "$BASE_URL$asset"
  else
    bad "Could not find the SPA entry bundle in the homepage HTML"
  fi
fi

if check "SPA deep link /portal/login" 200 "$BASE_URL/portal/login"; then
  grep -q 'id="root"' "$RESPONSE" && ok "Deep link serves the SPA shell" || bad "Deep link is not the SPA shell"
fi

# ---------------------------------------------------------------------------
# API routes
# ---------------------------------------------------------------------------
if check "API health" 200 "$BASE_URL/api/health"; then
  grep -q '"status":"ok"' "$RESPONSE" && ok "API health status is ok" || bad "API health status is not ok"
  grep -q '"db":"connected"' "$RESPONSE" && ok "API database is connected" || bad "API database is not connected"
fi

if check "Restaurant discovery" 200 "$BASE_URL/api/food/restaurants"; then
  grep -q '"restaurants"' "$RESPONSE" && ok "Restaurant response is JSON" || bad "Restaurant response shape is wrong"
fi

if check "Location search" 200 "$BASE_URL/api/locations/search?q=riyadh"; then
  grep -q '"results"' "$RESPONSE" && ok "Location search response is JSON" || bad "Location search response shape is wrong"
fi

if check "Unknown API path" 404 "$BASE_URL/api/not-a-route"; then
  grep -q '"error"' "$RESPONSE" && ok "Unknown API path returns JSON" || bad "Unknown API path does not return JSON"
fi

login_code=$(curl -sS --max-time 30 -o "$RESPONSE" -w '%{http_code}' \
  -X POST -H 'Content-Type: application/json' -d '{}' "$BASE_URL/api/auth/login" 2>/dev/null || true)
if [ "${login_code:-000}" = "400" ]; then
  ok "Login validation rejects an empty body (HTTP 400)"
else
  bad "Login validation returned HTTP ${login_code:-000} (expected 400)"
fi

# ---------------------------------------------------------------------------
# Hosting hardening / routing
# ---------------------------------------------------------------------------
code=$(curl -sS --max-time 30 -o "$RESPONSE" -w '%{http_code}' "$BASE_URL/.git/config" 2>/dev/null || true)
if grep -q '\[core\]' "$RESPONSE" 2>/dev/null; then
  bad ".git/config is publicly readable"
elif [ "${code:-000}" = "200" ]; then
  # A 200 SPA shell is fine (SPA fallback); it contains no git data.
  if grep -q 'id="root"' "$RESPONSE"; then
    ok ".git metadata is not exposed (SPA fallback)"
  else
    bad ".git/config returned unexpected content"
  fi
else
  ok ".git metadata is not exposed (HTTP ${code:-000})"
fi

code=$(curl -sS --max-time 30 -o "$RESPONSE" -w '%{http_code}' "$BASE_URL/README.md" 2>/dev/null || true)
if [ "${code:-000}" = "200" ] && grep -q 'id="root"' "$RESPONSE"; then
  ok "Repository files are not served raw (SPA fallback)"
elif [ "${code:-000}" = "404" ] || [ "${code:-000}" = "403" ]; then
  ok "Repository files are not served raw (HTTP ${code:-000})"
else
  bad "README.md was served outside the SPA fallback (HTTP ${code:-000})"
fi

redirect=$(curl -sS --max-time 30 -o /dev/null -w '%{http_code} %{redirect_url}' "$APEX_URL/" 2>/dev/null || true)
case "$redirect" in
  "301 https://www.smartmappia.com/"*)
    ok "Apex domain redirects to https://www.smartmappia.com"
    ;;
  *)
    bad "Apex redirect unexpected: $redirect"
    ;;
esac

apk_code=$(curl -sS --max-time 30 -I -o /dev/null -w '%{http_code}' "$BASE_URL/downloads/smartmappia-android.apk" 2>/dev/null || true)
case "${apk_code:-000}" in
  200|206) ok "Android APK download is reachable (HTTP $apk_code)" ;;
  *) bad "Android APK download returned HTTP ${apk_code:-000}" ;;
esac

echo
echo "Smoke test: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
