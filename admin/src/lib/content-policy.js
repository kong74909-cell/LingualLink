/**
 * The built panel tells the browser to run only its own scripts and to talk
 * only to its API and Supabase, so a script that slips in cannot send an
 * admin's session elsewhere. The development server needs inline scripts and
 * goes without.
 */
export function contentPolicy({ supabaseUrl, apiUrl }) {
  const origin = (url) => (/^https?:\/\//.test(url ?? '') ? new URL(url).origin : '');
  const from = (...sources) => [...new Set(["'self'", ...sources.filter(Boolean)])].join(' ');
  const supabase = origin(supabaseUrl);
  return [
    "default-src 'none'",
    "script-src 'self'",
    "style-src 'self'",
    "font-src 'self'",
    `img-src ${from('data:', supabase)}`,
    `connect-src ${from(origin(apiUrl), supabase)}`,
    "base-uri 'none'",
    "form-action 'self'",
  ].join('; ');
}
