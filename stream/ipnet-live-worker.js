// IP-NET live status for the Kick stream overlay, BotRix commands and the in-game LIVE message.
// Game servers POST their status every ~10 s (AMXX plugin ipnet_live); everyone else reads.
const SERVERS = { xmax: 'X-MAS', classic: 'CLASSIC', classy: 'CSGO CLASSY' };
const CORS = { 'Access-Control-Allow-Origin': '*', 'Access-Control-Allow-Methods': 'GET, POST, OPTIONS', 'Access-Control-Allow-Headers': 'Content-Type' };
const STALE_MS = 60000;
// Kick loyalty rewards (BotRix points): what each reward gives in game
const REWARDS = { credits: { v: 200, label: '200 credits' }, vip: { v: 3, label: 'VIP for 3 days' } };
const REDEEM_TTL = 24 * 3600 * 1000;

function txt(body, status = 200) { return new Response(body, { status, headers: { ...CORS, 'Content-Type': 'text/plain; charset=utf-8', 'Cache-Control': 'no-store' } }); }
function json(obj, status = 200) { return new Response(JSON.stringify(obj), { status, headers: { ...CORS, 'Content-Type': 'application/json; charset=utf-8', 'Cache-Control': 'no-store' } }); }

const BADGE_JS = "(function(){\n  if(window.__ipnetLive)return;window.__ipnetLive=1;\n  var API='https://ipnet-live.staicu-liviu.workers.dev/live';\n  var css='#ipl-box{position:fixed;right:18px;bottom:18px;z-index:99999;font-family:Arial,sans-serif;color:#fff}'+\n  '#ipl-btn{display:flex;align-items:center;gap:8px;background:linear-gradient(135deg,#ff1a2e,#c3001a);border:0;color:#fff;font-weight:800;font-size:14px;letter-spacing:1px;padding:10px 16px;border-radius:999px;cursor:pointer;box-shadow:0 6px 20px rgba(0,0,0,.45)}'+\n  '#ipl-btn i{width:10px;height:10px;border-radius:50%;background:#fff;animation:iplp 1.2s infinite}@keyframes iplp{50%{opacity:.3}}'+\n  '#ipl-pl{display:none;width:480px;max-width:calc(100vw - 36px);background:#06070b;border:2px solid #ff1a2e;border-radius:12px;overflow:hidden;margin-bottom:10px;box-shadow:0 10px 30px rgba(0,0,0,.6)}'+\n  '#ipl-pl .h{display:flex;justify-content:space-between;align-items:center;padding:6px 10px;font-weight:800;font-size:13px}'+\n  '#ipl-pl .h a{color:#ff1a2e;text-decoration:none}#ipl-pl .h b{cursor:pointer;padding:0 6px}'+\n  '#ipl-pl iframe{display:block;width:100%;aspect-ratio:16/9;border:0}'+\n  '.ipl-pill{display:inline-flex;align-items:center;gap:6px;background:#ff1a2e;color:#fff;font-weight:800;font-size:12px;letter-spacing:1px;padding:3px 9px;border-radius:999px;margin-left:8px;vertical-align:middle;text-decoration:none}'+\n  '.ipl-pill i{width:8px;height:8px;border-radius:50%;background:#fff;animation:iplp 1.2s infinite}';\n  function el(t,a,h){var e=document.createElement(t);for(var k in a)e.setAttribute(k,a[k]);if(h)e.innerHTML=h;return e}\n  function show(info){\n    if(document.getElementById('ipl-box'))return;\n    document.head.appendChild(el('style',{},css));\n    var box=el('div',{id:'ipl-box'});\n    var pl=el('div',{id:'ipl-pl'},'<div class=\"h\"><a href=\"https://kick.com/ipnetro\" target=\"_blank\" rel=\"noopener\">kick.com/ipnetro</a><b title=\"Close\">&times;</b></div>');\n    var btn=el('button',{id:'ipl-btn',type:'button'},'<i></i>LIVE NOW &bull; WATCH');\n    box.appendChild(pl);box.appendChild(btn);document.body.appendChild(box);\n    btn.onclick=function(){var open=pl.style.display==='block';if(!open&&!pl.querySelector('iframe')){pl.appendChild(el('iframe',{src:'https://player.kick.com/ipnetro?autoplay=true&muted=true',allowfullscreen:'true',allow:'autoplay; fullscreen'}))}pl.style.display=open?'none':'block'};\n    pl.querySelector('b').onclick=function(){pl.style.display='none';var f=pl.querySelector('iframe');if(f)f.remove()};\n    var marks=document.querySelectorAll('[data-ipnet-live]');\n    for(var i=0;i<marks.length;i++)marks[i].appendChild(el('a',{'class':'ipl-pill',href:'https://kick.com/ipnetro',target:'_blank',rel:'noopener'},'<i></i>LIVE'));\n  }\n  function check(){fetch(API,{cache:'no-store'}).then(function(r){return r.json()}).then(function(j){if(j.live)show(j)}).catch(function(){})}\n  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',check);else check();\n})();\n";

export class LiveState {
  constructor(ctx, env) { this.ctx = ctx; this.env = env; this.mem = null; }
  async load() { if (!this.mem) this.mem = (await this.ctx.storage.get('state')) || { servers: {}, kick: { live: false, checked: 0 } }; return this.mem; }
  async fetch(req) {
    const url = new URL(req.url); const st = await this.load();
    if (url.pathname === '/push') {
      const srv = url.searchParams.get('srv');
      const data = await req.json();
      data.ts = Date.now();
      if (Array.isArray(data.claimed) && data.claimed.length) { st.pending = (st.pending || []).filter(r => !data.claimed.includes(r.id)); st.saved = 0; }
      delete data.claimed;
      st.servers[srv] = data;
      // persist at most once a minute (keeps storage writes low)
      if (!st.saved || Date.now() - st.saved > 60000) { st.saved = Date.now(); await this.ctx.storage.put('state', st); }
      const kick = await this.kick(st);
      const now = Date.now();
      st.pending = (st.pending || []).filter(r => now - r.ts < REDEEM_TTL);
      return txt('OK LIVE=' + (kick.live ? 1 : 0) + '\n' + st.pending.map(r => ['R', r.id, r.t, r.v, r.n].join('|')).join('\n') + '\nEND');
    }
    if (url.pathname === '/redeem') {
      const r = await req.json();
      st.pending = (st.pending || []).filter(x => Date.now() - x.ts < REDEEM_TTL);
      if (st.pending.length > 200) return txt('busy');
      st.pending.push(r);
      st.saved = Date.now(); await this.ctx.storage.put('state', st);
      return txt('ok');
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
    if (p === '/redeem') {
      if (url.searchParams.get('k') !== env.REDEEM_KEY) return txt('forbidden', 403);
      const t = (url.searchParams.get('t') || '').toLowerCase(), rw = REWARDS[t];
      const u = (url.searchParams.get('u') || 'viewer').slice(0, 40);
      const n = (url.searchParams.get('n') || '').replace(/[|\r\n\t]/g, '').trim().slice(0, 31);
      if (!rw) return txt('Unknown reward.');
      if (!n || n === 'null') return txt(`@${u} type your in-game name after the command, e.g. !${t} YourName`);
      const id = Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
      await stub.fetch(new Request('https://do/redeem', { method: 'POST', body: JSON.stringify({ id, t, v: rw.v, n, u, ts: Date.now() }) }));
      return txt(`@${u} ${rw.label} reserved for "${n}". Join any IP-NET server (135.181.177.123:27015/27016/27017) with exactly that name and a Steam ID within 24h to receive it.`);
    }
    if (p === '/badge.js') return new Response(BADGE_JS, { headers: { ...CORS, 'Content-Type': 'application/javascript; charset=utf-8', 'Cache-Control': 'public, max-age=300' } });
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
