(function(){
  if(window.__ipnetLive)return;window.__ipnetLive=1;
  var API='https://ipnet-live.staicu-liviu.workers.dev/live';
  var css='#ipl-box{position:fixed;right:18px;bottom:18px;z-index:99999;font-family:Arial,sans-serif;color:#fff}'+
  '#ipl-btn{display:flex;align-items:center;gap:8px;background:linear-gradient(135deg,#ff1a2e,#c3001a);border:0;color:#fff;font-weight:800;font-size:14px;letter-spacing:1px;padding:10px 16px;border-radius:999px;cursor:pointer;box-shadow:0 6px 20px rgba(0,0,0,.45)}'+
  '#ipl-btn i{width:10px;height:10px;border-radius:50%;background:#fff;animation:iplp 1.2s infinite}@keyframes iplp{50%{opacity:.3}}'+
  '#ipl-pl{display:none;width:480px;max-width:calc(100vw - 36px);background:#06070b;border:2px solid #ff1a2e;border-radius:12px;overflow:hidden;margin-bottom:10px;box-shadow:0 10px 30px rgba(0,0,0,.6)}'+
  '#ipl-pl .h{display:flex;justify-content:space-between;align-items:center;padding:6px 10px;font-weight:800;font-size:13px}'+
  '#ipl-pl .h a{color:#ff1a2e;text-decoration:none}#ipl-pl .h b{cursor:pointer;padding:0 6px}'+
  '#ipl-pl iframe{display:block;width:100%;aspect-ratio:16/9;border:0}'+
  '.ipl-pill{display:inline-flex;align-items:center;gap:6px;background:#ff1a2e;color:#fff;font-weight:800;font-size:12px;letter-spacing:1px;padding:3px 9px;border-radius:999px;margin-left:8px;vertical-align:middle;text-decoration:none}'+
  '.ipl-pill i{width:8px;height:8px;border-radius:50%;background:#fff;animation:iplp 1.2s infinite}';
  function el(t,a,h){var e=document.createElement(t);for(var k in a)e.setAttribute(k,a[k]);if(h)e.innerHTML=h;return e}
  function show(info){
    if(document.getElementById('ipl-box'))return;
    document.head.appendChild(el('style',{},css));
    var box=el('div',{id:'ipl-box'});
    var pl=el('div',{id:'ipl-pl'},'<div class="h"><a href="https://kick.com/ipnetro" target="_blank" rel="noopener">kick.com/ipnetro</a><b title="Close">&times;</b></div>');
    var btn=el('button',{id:'ipl-btn',type:'button'},'<i></i>LIVE NOW &bull; WATCH');
    box.appendChild(pl);box.appendChild(btn);document.body.appendChild(box);
    btn.onclick=function(){var open=pl.style.display==='block';if(!open&&!pl.querySelector('iframe')){pl.appendChild(el('iframe',{src:'https://player.kick.com/ipnetro?autoplay=true&muted=true',allowfullscreen:'true',allow:'autoplay; fullscreen'}))}pl.style.display=open?'none':'block'};
    pl.querySelector('b').onclick=function(){pl.style.display='none';var f=pl.querySelector('iframe');if(f)f.remove()};
    var marks=document.querySelectorAll('[data-ipnet-live]');
    for(var i=0;i<marks.length;i++)marks[i].appendChild(el('a',{'class':'ipl-pill',href:'https://kick.com/ipnetro',target:'_blank',rel:'noopener'},'<i></i>LIVE'));
  }
  function check(){fetch(API,{cache:'no-store'}).then(function(r){return r.json()}).then(function(j){if(j.live)show(j)}).catch(function(){})}
  if(document.readyState==='loading')document.addEventListener('DOMContentLoaded',check);else check();
})();
