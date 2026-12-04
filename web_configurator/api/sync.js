const SYNC_TTL_SECONDS = 900;

function setCorsHeaders(res) {
  res.setHeader('Access-Control-Allow-Origin', '*');
  res.setHeader('Access-Control-Allow-Methods', 'GET, POST, OPTIONS');
  res.setHeader('Access-Control-Allow-Headers', 'Content-Type, Authorization');
  res.setHeader('Cache-Control', 'no-store');
}

function normalizeCode(raw) {
  return String(raw || '')
    .replace(/-/g, '')
    .trim()
    .toUpperCase();
}

function getRedisConfig() {
  const url = (
    process.env.KV_REST_API_URL ||
    process.env.UPSTASH_REDIS_REST_URL ||
    ''
  )
    .trim()
    .replace(/\/+$/, '');
  const token = (
    process.env.KV_REST_API_TOKEN ||
    process.env.UPSTASH_REDIS_REST_TOKEN ||
    ''
  ).trim();
  return { url, token };
}

async function redisCommand(commandArgs) {
  const { url, token } = getRedisConfig();
  if (!url || !token) {
    throw new Error('Redis REST credentials are not configured on Vercel.');
  }

  const response = await fetch(url, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${token}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(commandArgs),
  });

  const text = await response.text();
  let json;
  try {
    json = JSON.parse(text);
  } catch {
    throw new Error(`Unexpected Redis response (${response.status}): ${text}`);
  }

  if (!response.ok || json.error) {
    throw new Error(json.error || `Redis HTTP ${response.status}`);
  }

  return json.result;
}

module.exports = async function handler(req, res) {
  setCorsHeaders(res);

  if (req.method === 'OPTIONS') {
    return res.status(204).end();
  }

  try {
    if (req.method === 'GET') {
      const code = normalizeCode(req.query && req.query.code);
      if (!code) {
        return res
          .status(400)
          .json({ ok: false, error: 'Missing query parameter: code' });
      }

      const raw = await redisCommand(['GET', `flox:sync:${code}`]);
      if (!raw) {
        return res.status(200).json({ ok: true, found: false });
      }

      let payload = raw;
      if (typeof raw === 'string') {
        try {
          payload = JSON.parse(raw);
        } catch {
          payload = { raw };
        }
      }

      return res.status(200).json({ ok: true, found: true, payload });
    }

    if (req.method === 'POST') {
      let body = req.body;
      if (typeof body === 'string') {
        try {
          body = JSON.parse(body);
        } catch {
          return res
            .status(400)
            .json({ ok: false, error: 'Invalid JSON request body' });
        }
      }

      if (!body || typeof body !== 'object') {
        return res
          .status(400)
          .json({ ok: false, error: 'Missing JSON request body' });
      }

      const code = normalizeCode(body.code);
      if (!code) {
        return res
          .status(400)
          .json({ ok: false, error: 'Missing pairing code' });
      }

      const updatedAt = new Date().toISOString();
      const payload = {
        app: 'FLOX',
        code,
        device: String(body.device || 'AFTKA').trim() || 'AFTKA',
        email: String(body.email || '').trim(),
        playlists: Array.isArray(body.playlists) ? body.playlists : [],
        servers: Array.isArray(body.servers) ? body.servers : [],
        addons: Array.isArray(body.addons) ? body.addons : [],
        cloudstreamRepos: Array.isArray(body.cloudstreamRepos)
          ? body.cloudstreamRepos
          : Array.isArray(body.repos)
            ? body.repos
            : [],
        favorites: Array.isArray(body.favorites) ? body.favorites : [],
        history: Array.isArray(body.history) ? body.history : [],
        progress:
          body.progress && typeof body.progress === 'object'
            ? body.progress
            : {},
        iptvSettings:
          body.iptvSettings && typeof body.iptvSettings === 'object'
            ? body.iptvSettings
            : {},
        keys: {
          ...(body.keys && typeof body.keys === 'object' ? body.keys : {}),
          rd: String((body.keys && body.keys.rd) || '').trim(),
          tb: String((body.keys && body.keys.tb) || '').trim(),
          ad: String((body.keys && body.keys.ad) || '').trim(),
          tmdb: String((body.keys && body.keys.tmdb) || '').trim(),
          trakt: String((body.keys && body.keys.trakt) || '').trim(),
          simkl: String((body.keys && body.keys.simkl) || '').trim(),
          mdblist: String((body.keys && (body.keys.mdblist || body.keys.mdb)) || '').trim(),
        },
        updatedAt,
      };

      await redisCommand([
        'SET',
        `flox:sync:${code}`,
        JSON.stringify(payload),
        'EX',
        SYNC_TTL_SECONDS,
      ]);

      return res.status(200).json({ ok: true, code, updatedAt });
    }

    return res
      .status(405)
      .json({ ok: false, error: `Method ${req.method} not allowed` });
  } catch (err) {
    return res.status(500).json({
      ok: false,
      error: err && err.message ? err.message : 'Internal server error',
    });
  }
};
