// Julegave-lås: hemmeligt link -> cookie (samme mekanisme som todo.rsvn.dk), siden bygget ind i workeren
// og billederne fra en privat R2-bucket. Uden gyldig cookie svarer ALT med 404, så intet afslører,
// at der findes noget her.

import PAGE from './index.html';

const COOKIE = 'julegave';
const COOKIE_MAX_AGE = 365 * 24 * 60 * 60;
const PHOTO_RE = /^\/billeder\/([1-9]\d{0,2})\.jpg$/;
// Gave-billeder: stien (tokenet) står kun i den krypterede besked, som kræver den rigtige kode.
const WIN_RE = /^\/vinder\/([A-Za-z0-9_-]{24,64})\/([1-9]\d{0,2})\.jpg$/;

const enc = new TextEncoder();

export default {
  async fetch(request, env) {
    return withCommonHeaders(await handle(request, env));
  },
};

async function handle(request, env) {
  if (!env.ACCESS_KEY || !env.SESSION_SECRET) {
    console.error('Mangler ACCESS_KEY eller SESSION_SECRET – se README.');
    return notFound();
  }
  if (request.method !== 'GET' && request.method !== 'HEAD') return notFound();

  const url = new URL(request.url);
  if (url.searchParams.has('k')) return login(url, env);
  if (!(await isAuthed(request, env))) return notFound();

  // Cookien tjekkes ovenfor, FØR vi overhovedet rører R2.
  const m = url.pathname.match(PHOTO_RE);
  if (m) return photo(`${m[1]}.jpg`, env);
  const w = url.pathname.match(WIN_RE);
  if (w) return photo(`vinder/${w[1]}/${w[2]}.jpg`, env);
  if (url.pathname === '/') return new Response(PAGE, { headers: { 'Content-Type': 'text/html; charset=utf-8' } });
  return notFound();
}

// ---------- Auth (samme som todo: HMAC af nøglen som session-token) ----------

async function sessionToken(env) {
  const key = await crypto.subtle.importKey('raw', enc.encode(env.SESSION_SECRET), { name: 'HMAC', hash: 'SHA-256' }, false, ['sign']);
  const sig = new Uint8Array(await crypto.subtle.sign('HMAC', key, enc.encode(env.ACCESS_KEY)));
  return btoa(String.fromCharCode(...sig)).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

function safeEqual(a, b) {
  const A = enc.encode(a);
  const B = enc.encode(b);
  if (A.length !== B.length) return false;
  return crypto.subtle.timingSafeEqual(A, B);
}

async function isAuthed(request, env) {
  const cookies = request.headers.get('Cookie') || '';
  const m = cookies.match(new RegExp(`(?:^|;\\s*)${COOKIE}=([^;]+)`));
  return !!m && safeEqual(m[1], await sessionToken(env));
}

async function login(url, env) {
  const k = (url.searchParams.get('k') || '').trim();
  // Forkert nøgle ser ud præcis som alt andet, der ikke findes.
  if (!k || !safeEqual(k, env.ACCESS_KEY)) return notFound();
  return new Response(null, {
    status: 302,
    headers: {
      Location: '/',
      'Set-Cookie': `${COOKIE}=${await sessionToken(env)}; Max-Age=${COOKIE_MAX_AGE}; Path=/; HttpOnly; Secure; SameSite=Lax`,
    },
  });
}

// ---------- Billeder fra R2 ----------

async function photo(key, env) {
  const obj = await env.PHOTOS.get(key);
  if (!obj) return notFound();
  const headers = new Headers();
  obj.writeHttpMetadata(headers);
  headers.set('Content-Type', 'image/jpeg');
  headers.set('ETag', obj.httpEtag);
  return new Response(obj.body, { headers });
}

// ---------- Fælles ----------

function notFound() {
  return new Response('Not Found', { status: 404, headers: { 'Content-Type': 'text/plain; charset=utf-8' } });
}

// Alle svar fra ruten: ingen indeksering, ingen cache (heller ikke i Cloudflares), ingen referrer.
function withCommonHeaders(res) {
  const out = new Response(res.body, res);
  out.headers.set('X-Robots-Tag', 'noindex, nofollow');
  out.headers.set('Cache-Control', 'private, no-store');
  out.headers.set('Referrer-Policy', 'no-referrer');
  out.headers.set('X-Content-Type-Options', 'nosniff');
  return out;
}
