// IP-NET live status for the Kick stream overlay, BotRix commands and the in-game LIVE message.
// Game servers POST their status every ~10 s (AMXX plugin ipnet_live); everyone else reads.
const SERVERS = { xmax: 'X-MAS', classic: 'CLASSIC', classy: 'CSGO CLASSY' };
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS', 'Access-Control-Allow-Headers': 'Content-Type' };
const STALE_MS = 60000;

function txt(body, status = 200) { return new Response(body, { status, headers: { ...CORS, 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' } }); }
function json(obj, status = 200) { return new Response(JSON.stringify(obj), { status, headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' } }); }

export class LiveState {
  constructor(ctx, env) { this.ctx = ctx; this.env = env; this.mem = null; }
  async load() { if (!this.mem) this.mem = (await this.ctx.storage.get('state')) || { servers: {}, kick: { live: false, checked: 0 } }; return this.mem; }
  async fetch(req) {
    const url = new URL(req.url); const st = await this.load();
    if (url.pathname === '/push') {
      const srv = url.searchParams.get('srv');
      const data = await req.json();
      data.ts = Date.now();
      st.servers[srv] = data;
      // persist at most once a minute (keeps storage writes low)
      if (!st.saved || Date.now() - st.saved > 60000) { st.saved = Date.now(); await this.ctx.storage.put('state', st); }
      const kick = await this.kick(st);
      return txt('OK LIVE=' + (kick.live ? 1 : 0));
    }
    if (url.pathname === '/state') { await this.kick(st); return json(st); }
    return txt('not found', 404);
  }
  async kick(st) {
    if (Date.now() - st.kick.checked < 60000) return st.kick;
    st.kick.checked = Date.now();
    try {
      const r = await fetch('https://kick.com/api/v2/channels/ipnetro', { headers: { 'Accept': 'application/json', 'User-Agent': 'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36' } });
      if (r.ok) { const j = await r.json(); const ls = j.livestream; st.kick.live = !!(ls && ls.is_live); st.kick.title = ls ? ls.session_title : ''; st.kick.viewers = ls ? ls.viewer_count : 0; st.kick.ok = true; }
      else st.kick.ok = 'http ' + r.status;
    } catch (e) { st.kick.ok = String(e).slice(0, 80); }
    return st.kick;
  }
}

function view(st) {
  const now = Date.now(); const out = {};
  for (const k of Object.keys(SERVERS)) {
    const s = st.servers[k];
    out[k] = s && now - s.ts < STALE_MS ? { name: SERVERS[k], online: true, ...s } : { name: SERVERS[k], online: false };
  }
  return out;
}

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (req.method === 'OPTIONS') return new Response(null, { headers: CORS });
    const stub = env.LIVE.get(env.LIVE.idFromName('main'));
    const p = url.pathname.replace(/\/+$/, '') || '/';
    if (p === '/push' && req.method === 'POST') {
      if (url.searchParams.get('k') !== env.PUSH_KEY || !SERVERS[url.searchParams.get('srv')]) return txt('forbidden', 403);
      return stub.fetch(new Request('https://do/push?srv=' + url.searchParams.get('srv'), { method: 'POST', body: await req.text() }));
    }
    const st = await (await stub.fetch('https://do/state')).json();
    const sv = view(st);
    if (p === '/status' || p === '/') return json({ servers: sv, kick: { live: st.kick.live, viewers: st.kick.viewers || 0 }, ip: '135.181.177.123' });
    if (p === '/live') return json({ live: st.kick.live, viewers: st.kick.viewers || 0, title: st.kick.title || '', url: 'https://kick.com/ipnetro' });
    if (p === '/players') {
      return txt(Object.entries(sv).map(([k, s]) => s.online ? `${s.name}: ${s.players}/${s.max} on ${s.map}` : `${s.name}: offline`).join(' | ') + ' | IP 135.181.177.123');
    }
    if (p === '/top') {
      const want = (url.searchParams.get('srv') || '').toLowerCase().replace(/[^a-z]/g, '');
      const keys = Object.keys(SERVERS).filter(k => !want || k.startsWith(want) || SERVERS[k].toLowerCase().replace(/[^a-z]/g, '').startsWith(want));
      const parts = (keys.length ? keys : Object.keys(SERVERS)).map(k => { const s = sv[k]; if (!s.online || !s.top || !s.top.length) return `${s.name}: no data`; return `${s.name} (${s.map}): ` + s.top.slice(0, 3).map((t, i) => `${i + 1}. ${t.n} ${t.k}/${t.d}`).join(', '); });
      return txt('Top this map: ' + parts.join(' | '));
    }
    return txt('IP-NET live: /status /players /top /live', 404);
  }
};
