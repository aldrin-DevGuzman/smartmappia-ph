// Default API origin is same-origin; VITE_API_BASE may point it elsewhere.
export const PRODUCTION_API_BASE = '';

export function resolveApiBase({ dev = import.meta.env.DEV, configured = import.meta.env.VITE_API_BASE } = {}) {
  if (dev) return '';
  // A single-origin Docker/Nginx deployment serves the API under /api.
  if (configured === '/') return '';
  return String(configured || PRODUCTION_API_BASE).replace(/\/$/, '');
}
