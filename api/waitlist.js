// Android waitlist: one email per person, kept in the project's Upstash Redis (Vercel Marketplace),
// only to say when Little Menace is on Google Play. Nothing else is stored: no IP, no cookies.
const EMAIL = /^[^\s@]{1,64}@[^\s@]{1,190}\.[^\s@]{2,24}$/;

module.exports = async (req, res) => {
  if (req.method !== 'POST') { res.setHeader('Allow', 'POST'); return res.status(405).end(); }
  const body = req.body || {};
  const wantsJSON = (req.headers.accept || '').includes('application/json');
  const done = (status, ok, error) => wantsJSON
    ? res.status(status).json(ok ? { ok: true } : { ok: false, error })
    : res.writeHead(303, { Location: ok ? '/?waitlist=ok#android' : '/?waitlist=error#android' }).end();
  // Bots fill every field; people never see this one.
  if (body.website) return done(200, true);
  const email = String(body.email || '').trim().toLowerCase();
  if (!EMAIL.test(email)) return done(400, false, 'That email doesn’t look right.');
  // Vercel may add a custom prefix to the Upstash keys, so accept any.
  const env = process.env;
  const pick = (re) => env[Object.keys(env).find((k) => re.test(k) && env[k])];
  const url = env.KV_REST_API_URL || env.UPSTASH_REDIS_REST_URL || pick(/_(KV_REST_API|REDIS_REST)_URL$/);
  const token = env.KV_REST_API_TOKEN || env.UPSTASH_REDIS_REST_TOKEN || pick(/_(KV_REST_API|REDIS_REST)_TOKEN$/);
  if (!url || !token) return done(503, false, 'The waitlist isn’t open yet. Try again soon.');
  try {
    const r = await fetch(url, {
      method: 'POST',
      headers: { Authorization: `Bearer ${token}`, 'Content-Type': 'application/json' },
      body: JSON.stringify(['ZADD', 'android_waitlist', 'NX', Date.now(), email]),
    });
    if (!r.ok) throw new Error(`redis ${r.status}`);
    return done(200, true);
  } catch {
    return done(502, false, 'Couldn’t save that. Try again in a minute.');
  }
};
