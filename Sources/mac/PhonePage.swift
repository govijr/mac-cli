// Embedded so copying the standalone mac executable also installs the phone client.
let phonePage = #"""
<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#080810">
<title>Mac Phone</title>
<style>
:root{color-scheme:dark;font:16px -apple-system,BlinkMacSystemFont,system-ui,sans-serif;color:#fafaff;background:#06060c;
 --top:max(10px,env(safe-area-inset-top));--bottom:max(12px,env(safe-area-inset-bottom));--edge:clamp(14px,5vw,24px)}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
body,h1,h2,p{margin:0}
body{background:radial-gradient(ellipse 85% 54% at 12% 4%,#34288f 0%,#141241 39%,transparent 86%),linear-gradient(142deg,#090917,#030305 75%);height:100dvh}
button,input{font:inherit;color:inherit;background:none;border:0;padding:0}
button{display:grid;place-items:center;cursor:pointer;min-width:44px;min-height:44px;border-radius:16px;touch-action:manipulation;user-select:none;-webkit-user-select:none}
button:active{background:#ffffff17;transform:scale(.94)}
button:focus-visible,input:focus-visible{outline:2px solid #afa9ff}
svg{width:23px;height:23px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
[hidden]{display:none!important}
#launcher{height:100%;overflow:auto;overscroll-behavior:contain}
main{max-width:660px;margin:auto;padding:calc(var(--top) + 16px) var(--edge) calc(var(--bottom) + 24px)}
header,label,.bar,.bar strong,nav,form{display:flex;align-items:center}
header{gap:10px;margin:0 0 11px 4px}
header>svg{width:36px;height:36px;stroke-width:1.45}
#dot{width:10px;height:10px;border-radius:50%;background:#96959e;flex:none}
#dot.online{background:#3bdf81}
h1{font-size:19px;letter-spacing:-.4px;white-space:nowrap;text-overflow:ellipsis;overflow:hidden;flex:1}
#refresh{margin-right:-6px}
#refresh:disabled svg{animation:spin 1s infinite linear}
@keyframes spin{to{transform:rotate(360deg)}}
label,form{background:#ffffff12;border:1px solid #ffffff24;border-radius:16px;padding:0 13px;gap:11px;min-height:43px}
label svg{width:20px}
input{width:100%;min-width:0;height:40px;outline-offset:2px}
input::placeholder{color:#ffffff99}
h2{font-size:17px;letter-spacing:-.35px;margin:26px 4px 14px}
.grid{display:grid;grid-template-columns:repeat(4,minmax(0,1fr));row-gap:17px;margin:0 -5px}
.app{width:100%;align-content:start;gap:2px;font-size:13px;line-height:16px;font-weight:500;letter-spacing:-.15px}
.app span{max-width:100%;padding:0 2px;display:-webkit-box;-webkit-line-clamp:2;-webkit-box-orient:vertical;overflow:hidden;overflow-wrap:anywhere}
.icon{display:grid;place-items:center;width:min(100%,clamp(62px,17vw,81px));aspect-ratio:1}
.icon img{width:100%;height:100%;object-fit:contain}
.icon:empty:before{content:attr(data-letter);display:grid;place-items:center;width:80%;height:80%;border-radius:24%;background:#ffffff15;font-size:22px}
#message{line-height:1.45;margin:22px 5px;color:#dddcec;overflow-wrap:anywhere}
#viewer{position:fixed;inset:0;margin:auto;max-width:1050px;display:flex;flex-direction:column;background:#0b0b12;padding:env(safe-area-inset-top) 0 var(--bottom);user-select:none;-webkit-user-select:none}
.bar{justify-content:space-between;min-height:51px;padding:0 7px}
.bar strong{gap:8px;justify-content:center;min-width:0}
#name{overflow:hidden;white-space:nowrap;text-overflow:ellipsis}
#badge{width:30px}
#stage{position:relative;flex:1;overflow:hidden;touch-action:none;min-height:0;background:black;border-radius:15px;display:grid;place-items:center}
#frame{position:absolute;pointer-events:none;transform-origin:0 0;top:0;left:0;max-width:none}
#loading{color:#ccc}
#toast{position:absolute;bottom:16px;max-width:94%;font-size:14px;text-align:center;background:#1e1e26eb;border:1px solid #ffffff24;padding:10px 14px;border-radius:17px;pointer-events:none}
nav{justify-content:space-around;align-self:center;width:min(90%,410px);border:1px solid #ffffff24;background:linear-gradient(145deg,#252637,#171823);box-shadow:0 6px 22px #0004;border-radius:40px;min-height:54px;margin-top:10px;touch-action:none}
nav button{width:22%;border-radius:30px}
nav svg{width:25px;height:25px}
button[aria-pressed=true]{color:#c8c6ff;background:#817bff38}
form,#keys{margin:8px 10px 0}
form{padding-right:2px}
form button{color:#a8adff}
#keys{display:flex;gap:5px;overflow:auto}
#keys button{background:#242432;min-width:48px;border-radius:11px}
@media(min-width:570px){.grid{grid-template-columns:repeat(6,minmax(0,1fr))}}
@media(max-height:520px){.bar{min-height:44px}nav{min-height:46px;margin-top:4px}#viewer{padding-bottom:2px}}
</style>
</head>
<body>
<div id="launcher"><main>
<header><i data-icon="laptop"></i><div id="dot"></div><h1 id="host">Mac Phone</h1>
<button id="refresh" aria-label="Refresh apps" data-icon="refresh"></button></header>
<label><i data-icon="search"></i><input type="search" id="search" placeholder="Search apps" autocomplete="off" autocorrect="off" spellcheck="false"></label>
<p id="message" role="status">Connecting…</p>
<div id="apps"></div>
</main></div>
<section id="viewer" hidden>
<div class="bar"><button id="back" aria-label="Back to apps" data-icon="back"></button>
<strong><img id="badge" alt=""><span id="name"></span></strong>
<button id="fit" aria-label="Toggle zoom" data-icon="fit"></button></div>
<div id="stage"><span id="loading">Opening…</span><img hidden alt="Live Mac window" id="frame" draggable="false"><div hidden id="toast" role="status"></div></div>
<div id="keys" hidden></div>
<form hidden id="compose"><input id="text" autocomplete="off" placeholder="Type on Mac" aria-label="Type on Mac" maxlength="512"><button aria-label="Send text" data-icon="send"></button></form>
<nav aria-label="Window controls">
<button id="home" aria-label="Home" data-icon="home"></button>
<button id="keyboard" aria-label="Keyboard" data-icon="keyboard"></button>
<button id="command" aria-label="Shortcuts" data-icon="command"></button>
<button id="hand" aria-label="Drag mode" data-icon="hand"></button>
</nav>
</section>
<script>
'use strict'
const $ = id => document.getElementById(id)
const icons = {
 laptop:'M3 18V5Q3 4 4 4H20Q21 4 21 5V18M1 19H23',
 refresh:'M20 3V9H14M4 21V15H10M20 9A8.5 8.5 0 0 0 4 8M4 15A8.5 8.5 0 0 0 20 16',
 search:'M17 10A7.5 7.5 0 1 1 2 10A7.5 7.5 0 1 1 17 10M15 15L22 22',
 back:'M15 3L6 12L15 21',fit:'M3 9V3H9M15 3H21V9M21 15V21H15M9 21H3V15',
 home:'M3 10L12 2L21 10V21H15V15H9V21H3Z',
 keyboard:'M3 5H21Q23 5 23 7V17Q23 19 21 19H3Q1 19 1 17V7Q1 5 3 5M5 9H5.1M9 9H9.1M13 9H13.1M17 9H17.1M5 12H5.1M9 12H9.1M13 12H13.1M17 12H17.1M8 15H16',
 command:'M9 9H6A3 3 0 1 1 9 6V18A3 3 0 1 1 6 15H18A3 3 0 1 1 15 18V6A3 3 0 1 1 18 9Z',
 hand:'M6 13V6A1.7 1.7 0 0 1 9.4 6V11V3.5A1.7 1.7 0 0 1 12.8 3.5V11V5A1.7 1.7 0 0 1 16.2 5V12V8A1.7 1.7 0 0 1 19.6 8V15Q19.6 22 13 22Q9 22 7 19L2 12Q1 9 4 10Z',
 send:'M12 20V4M5 11L12 4L19 11'
}
for(const item of document.querySelectorAll('[data-icon]')){
 const svg = '<svg aria-hidden="true" viewBox="0 0 24 24"><path d="'+icons[item.dataset.icon]+'"/></svg>'
 if(item.tagName==='I') item.outerHTML=svg
 else item.innerHTML=svg
}

const token = location.hash.slice(1)
const message = s => { $('message').textContent=s; $('message').hidden=!s }
const stage=$('stage'), frame=$('frame'), nav=document.querySelector('nav')
let apps=[], current=null, lease='', timer, toastTimer, queue=Promise.resolve()
async function api(action,fields={},id=lease){
 if(!token) throw Error('Open the complete private link printed by mac phone.')
 const response=await fetch('/api',{method:'POST',body:JSON.stringify({token,action,lease:id,...fields}),signal:AbortSignal.timeout(12000)})
 if(!response.ok) throw Error(await response.text())
 return response
}
const iconURLs=new Map()
const loadIcons=new IntersectionObserver(entries=>{
 for(const entry of entries) if(entry.isIntersecting){
  const el=entry.target, id=el.dataset.id
  loadIcons.unobserve(el)
  if(!iconURLs.has(id)) iconURLs.set(id,api('icon',{app:id}).then(r=>r.blob()).then(URL.createObjectURL))
  iconURLs.get(id).then(url=>{
   const img=new Image(); img.alt=''; img.src=url; el.replaceChildren(img)
   if(current?.id===id) $('badge').src=url
  }).catch(()=>iconURLs.delete(id))
 }
},{rootMargin:'140px'})

function render(){
 loadIcons.disconnect()
 $('apps').replaceChildren()
 const q=$('search').value.trim().toLowerCase()
 let count=0
 for(const running of [true,false]){
  const matches=apps.filter(a=>a.running===running && a.name.toLowerCase().includes(q))
  if(!matches.length) continue
  count+=matches.length
  const title=document.createElement('h2'), grid=document.createElement('div')
  title.textContent=running?'Running':'All apps'
  grid.className='grid'
  for(const app of matches){
   const b=document.createElement('button'), icon=document.createElement('div'), label=document.createElement('span')
   b.className='app'; b.title=label.textContent=app.name
   icon.className='icon'; icon.dataset.letter=app.name[0]; icon.dataset.id=app.id
   b.append(icon,label); b.onclick=()=>openApp(app); grid.append(b); loadIcons.observe(icon)
  }
  $('apps').append(title,grid)
 }
 message(count?'':'No matching apps')
}
async function refresh(){
 $('refresh').disabled=true
 try{
  const data=await (await api('list')).json()
  $('host').textContent=data.host
  $('dot').className='online'
  apps=data.apps.sort((a,b)=>a.name.localeCompare(b.name))
  render()
 }catch(e){ $('dot').className=''; message(e.message) }
 finally{ $('refresh').disabled=false }
}
$('refresh').onclick=refresh
$('search').oninput=render
$('search').onkeydown=e=>{ if(e.key==='Enter') document.querySelector('.app')?.click() }

function toast(text){
 clearTimeout(toastTimer)
 $('toast').textContent=text; $('toast').hidden=false
 toastTimer=setTimeout(()=>$('toast').hidden=true,2200)
}
function home(error=''){
 if(!lease) return
 const id=lease
 lease=''; current=null; clearTimeout(timer)
 navigator.sendBeacon('/api',JSON.stringify({action:'home',lease:id,token}))
 resetTouches()
 document.activeElement.blur()
 $('viewer').hidden=true; $('launcher').hidden=false
 $('text').value=''; $('keys').hidden=$('compose').hidden=$('toast').hidden=true
 for(const b of nav.children) b.setAttribute('aria-pressed','false')
 if(frame.src) URL.revokeObjectURL(frame.src)
 frame.removeAttribute('src'); frame.hidden=true
 render()
 if(error){ message(error); $('launcher').scrollTop=0 }
}
$('home').onclick=$('back').onclick=()=>home()
window.addEventListener('pagehide',()=>home())
document.addEventListener('visibilitychange',()=>{if(document.hidden) home()})

async function openApp(app){
 home()
 document.activeElement.blur()
 const id=lease=Array.from(crypto.getRandomValues(new Uint32Array(4))).join('-')
 current=app; queue=Promise.resolve()
 $('launcher').hidden=true; $('viewer').hidden=false; $('loading').hidden=false
 $('name').textContent=app.name; $('badge').removeAttribute('src')
 iconURLs.get(app.id)?.then(url=>{if(id===lease) $('badge').src=url}).catch(()=>{})
 zoom=1; dx=dy=0
 const ratio=Math.max(.2,Math.min(6,stage.clientWidth/Math.max(stage.clientHeight,1)))
 try {
  await api('open',{app:app.id,ratio},id)
  if(id!==lease) return
  app.running=true
  updateFrame(id)
 }catch(e){ if(id===lease) home(e.message) }
}
async function updateFrame(id){
 if(id!==lease) return
 const start=performance.now()
 try{
  const response=await api('frame',{},id)
  if(id!==lease) return
  if(response.status===204){
   timer=setTimeout(()=>updateFrame(id),135)
   return
  }
  const blob=await response.blob()
  if(id!==lease) return
  const url=URL.createObjectURL(blob), img=new Image()
  img.src=url
  try{ await img.decode() }catch(e){ URL.revokeObjectURL(url); throw e }
  if(id!==lease){ URL.revokeObjectURL(url); return }
  const old=frame.src
  frame.src=url; frame.hidden=false; $('loading').hidden=true
  aspect=img.naturalWidth/img.naturalHeight; layout()
  if(old) URL.revokeObjectURL(old)
  timer=setTimeout(()=>updateFrame(id),Math.max(0,110-performance.now()+start))
 }catch(e){ if(id===lease) home(e.message) }
}
function input(action,fields={}){
 const id=lease
 if(!id||frame.hidden) return
 queue=queue.then(async()=>{
  if(id===lease) await api(action,fields,id)
 }).catch(e=>{ if(id===lease) toast(e.message) })
}

let zoom=1, dx=0, dy=0, aspect=1
const clamp=(x,min,max)=>Math.max(min,Math.min(max,x))
function layout(){
 const w=stage.clientWidth,h=stage.clientHeight
 const width=Math.min(w,h*aspect)*zoom,height=width/aspect
 const mx=Math.max(0,(width-w)/2),my=Math.max(0,(height-h)/2)
 dx=clamp(dx,-mx,mx); dy=clamp(dy,-my,my)
 frame.style.width=width+'px'; frame.style.height=height+'px'
 frame.style.transform='translate('+((w-width)/2+dx)+'px,'+((h-height)/2+dy)+'px)'
}
new ResizeObserver(layout).observe(stage)
$('fit').onclick=()=>{zoom=zoom>1?1:2;dx=dy=0;layout()}
function point(e){
 const r=frame.getBoundingClientRect()
 const x=(e.clientX-r.left)/r.width,y=(e.clientY-r.top)/r.height
 if(x>=0&&x<=1&&y>=0&&y<=1) return {x,y}
}
const touches=new Map()
let gesture=null,dragMode=false
function resetTouches(){ touches.clear(); gesture=null; dragMode=false }
function pair(){
 const [a,b]=touches.values(),r=stage.getBoundingClientRect()
 return {x:(a.clientX+b.clientX-r.left-r.right)/2,y:(a.clientY+b.clientY-r.top-r.bottom)/2,
         distance:Math.max(1,Math.hypot(a.clientX-b.clientX,a.clientY-b.clientY))}
}
stage.onpointerdown=e=>{
 if(frame.hidden) return
 stage.setPointerCapture(e.pointerId)
 touches.set(e.pointerId,e)
 if(touches.size===1){
  const pos=point(e)
  gesture={pos,x:e.clientX,y:e.clientY,scrollY:e.clientY,drag:dragMode&&!!pos,at:-Infinity}
  if(gesture.drag) input('down',pos)
 }else if(touches.size===2){
  if(gesture?.drag) input('up')
  gesture={pair:pair(),zoom,dx,dy}
 }
}
stage.onpointermove=e=>{
 if(!touches.has(e.pointerId)||!gesture) return
 touches.set(e.pointerId,e)
 const g=gesture
 if(g.pair){
  if(touches.size!==2) return
  const p=pair()
  zoom=clamp(g.zoom*p.distance/g.pair.distance,1,5)
  dx=p.x-(g.pair.x-g.dx)*zoom/g.zoom; dy=p.y-(g.pair.y-g.dy)*zoom/g.zoom
  layout(); return
 }
 if(!g.pos) return
 if(Math.hypot(e.clientX-g.x,e.clientY-g.y)>7) g.moved=true
 if(!g.moved||performance.now()-g.at<45) return
 g.at=performance.now()
 if(g.drag){ const p=point(e); if(p) input('move',p) }
 else{
  const lines=Math.trunc((e.clientY-g.scrollY)/13)
  if(lines){ input('scroll',{...g.pos,lines}); g.scrollY=e.clientY }
 }
}
stage.onpointerup=stage.onpointercancel=e=>{
 if(!touches.delete(e.pointerId)) return
 const g=gesture
 if(g?.drag){ const p=point(e); if(p) input('move',p); input('up') }
 else if(e.type==='pointerup'&&g?.pos&&!g.moved) input('tap',g.pos)
 if(!touches.size) gesture=null
}
stage.onwheel=e=>{
 e.preventDefault()
 const pos=point(e)
 if(pos) input('scroll',{...pos,lines:-Math.sign(e.deltaY)*3})
}
$('hand').onclick=()=>{
 dragMode=!dragMode
 $('hand').setAttribute('aria-pressed',String(dragMode))
 toast(dragMode?'Drag mode · one finger moves items':'Scroll mode · swipe to scroll')
}
$('keyboard').onclick=()=>{
 const show=$('compose').hidden
 $('compose').hidden=!show; $('keyboard').setAttribute('aria-pressed',String(show))
 if(show) $('text').focus()
}
$('compose').onsubmit=e=>{
 e.preventDefault()
 if($('text').value) input('type',{text:$('text').value})
 else input('key',{text:'return'})
 $('text').value=''; $('text').focus()
}
$('text').onkeydown=e=>{
 if(e.key==='Backspace'&&!e.target.value) input('key',{text:'delete'})
}
$('command').onclick=()=>{
 $('keys').hidden=!$('keys').hidden
 $('command').setAttribute('aria-pressed',String(!$('keys').hidden))
}
for(const [label,text] of Object.entries({'Esc':'esc','Tab':'tab','↵':'return','⌫':'delete','⌘A':'cmd+a','⌘C':'cmd+c','⌘V':'cmd+v','⌘Z':'cmd+z','⌘L':'cmd+l','←':'left','↑':'up','↓':'down','→':'right'})){
 const button=document.createElement('button')
 button.textContent=label; button.onclick=()=>input('key',{text})
 $('keys').append(button)
}
let startTouch=null,suppress=false
nav.addEventListener('touchstart',e=>{suppress=false;startTouch=e.touches[0]})
nav.addEventListener('touchend',e=>{
 if(!startTouch||!current) return
 const end=e.changedTouches[0],x=end.clientX-startTouch.clientX,y=end.clientY-startTouch.clientY
 if(Math.max(Math.abs(x),Math.abs(y))<38) return
 e.preventDefault(); suppress=true
 if(Math.abs(y)>Math.abs(x)){ if(y<0) home(); return }
 const running=apps.filter(a=>a.running),index=running.indexOf(current)
 if(index>=0&&running.length>1) openApp(running[(index+(x<0?1:-1)+running.length)%running.length])
},{passive:false})
nav.addEventListener('click',e=>{if(suppress){e.stopPropagation();suppress=false}},true)
function viewport(){
 const v=window.visualViewport
 if(!v) return
 $('viewer').style.height=v.height+'px'; $('viewer').style.top=v.offsetTop+'px'; $('viewer').style.bottom='auto'
}
window.visualViewport?.addEventListener('resize',viewport)
window.visualViewport?.addEventListener('scroll',viewport)
viewport()
refresh()
</script>
</body>
</html>
"""#
