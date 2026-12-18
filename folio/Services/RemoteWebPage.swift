import Foundation

enum RemoteWebPage {
    static var html: String {
        let favicon = Bundle.main.url(forResource: "PhotoStoryFavicon", withExtension: "png")
            .flatMap { try? Data(contentsOf: $0) }?.base64EncodedString() ?? ""
        return template.replacingOccurrences(of: "PHOTO_STORY_FAVICON_DATA", with: favicon)
    }

    private static let template = #"""
<!doctype html><html><head><meta name="viewport" content="width=device-width,initial-scale=1"><link rel="icon" type="image/png" href="data:image/png;base64,PHOTO_STORY_FAVICON_DATA"><title>Photo Story</title>
<style>body{font:17px -apple-system,sans-serif;background:#f6f5f2;color:#252520;margin:0}main{max-width:1000px;margin:auto;padding:18px}h1{font-size:28px}button,input,textarea{font:inherit;padding:10px;border:1px solid #aaa;border-radius:8px}button{background:#344e41;color:white;cursor:pointer}button:disabled{opacity:.5}.bar{display:flex;gap:8px;flex-wrap:wrap;align-items:center}.panel{background:white;border-radius:14px;padding:16px;margin:14px 0}.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(130px,1fr));gap:10px}.photo{background:#eee;padding:4px;color:#222;position:relative}.photo.selected{outline:4px solid #3c7153}.photo img{width:100%;aspect-ratio:1;object-fit:cover;border-radius:5px}.photo span{display:block;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;font-size:12px}.error{color:#a12b2b}textarea{width:100%;min-height:250px;box-sizing:border-box}input[type=text]{box-sizing:border-box;max-width:100%}small{color:#555}#mergeDialog{border:0;border-radius:14px;max-width:min(460px,86vw);color:inherit}
#mergeDialog::backdrop{background:#0006}
#mergeChoices{margin:14px 0;max-height:40vh;overflow:auto}
#mergeChoices label{display:block;padding:12px 0;border-bottom:1px solid #ddd;overflow-wrap:anywhere}
#mergeDialog input[type=checkbox]{width:20px;height:20px;vertical-align:middle;accent-color:#344e41}
#mergeDialog .bar{justify-content:flex-end}
#mergeCancel{background:#eee;color:#222}
</style></head><body><main>
<h1>Photo Story</h1><p id="connection">Checking service…</p>
<div class="panel" id="login"><label>Access code <input id="token" type="password" autocomplete="off"></label> <button id="connect">Connect</button><p><small>Find the access code in the Mac app’s Remote settings.</small></p></div>
<div id="app" hidden><div class="panel"><h2>Find events</h2><div class="bar"><label>From <input id="start" type="date"></label><label>To <input id="end" type="date"></label><button id="scan">Scan photos</button></div><p id="scanstatus"></p><button id="mergeOpen" hidden>Merge Events…</button>
<dialog id="mergeDialog" aria-labelledby="mergeTitle">
<h2 id="mergeTitle">Merge Events</h2>
<p>Choose two or more events for this scan. Your photo selections are kept.</p>
<label>Event name <input id="mergeName" type="text" placeholder="Merged Event"></label>
<div id="mergeChoices"></div>
<label><input type="checkbox" id="mergeAll"> Select all photos in the merged event</label>
<p id="mergeError" role="alert"></p>
<div class="bar"><button id="mergeCancel">Cancel</button><button id="mergeApply" disabled>Merge Events</button></div>
</dialog>
<div id="events"></div><button id="create">Create draft from selected photos</button></div>
<div class="panel"><h2>Screenshot OCR</h2><div class="bar"><button id="ocrPrev">&lt;</button><label>From <input id="ocrStart" type="date"></label><label>To <input id="ocrEnd" type="date"></label><button id="ocrNext">&gt;</button><button id="ocrScan">Show screenshots</button><label>Thumbnail size <input id="ocrSize" type="range" min="80" max="240" value="130"></label></div><p id="ocrStatus"></p><div id="ocrPhotos" class="grid"></div><p><button id="ocrCompare">Compare Both</button> <button id="ocrPreview">Preview OCR</button> <button id="ocrConvert">Save Without Preview</button></p><div id="ocrResults"></div></div>
<div class="panel"><h2>Drafts</h2><div class="bar"><select id="drafts"></select><button id="open">Open</button><button id="refresh">Refresh</button></div><div id="editor" hidden><p><input type="text" id="title" placeholder="Post title"></p><textarea id="body" aria-label="Post text"></textarea><p><button id="save">Save draft</button></p></div></div></div><p id="error" class="error" role="alert"></p></main>
<script>
'use strict';let token=sessionStorage.getItem('photoStoryToken')||'',current=null,timer=null;
let sessionID=sessionStorage.getItem('photoStorySession');if(!sessionID){sessionID=crypto.randomUUID();sessionStorage.setItem('photoStorySession',sessionID)}
const base=location.pathname.endsWith('/')?location.pathname:location.pathname+'/';const endpoint=path=>base+path.replace(/^\//,'');
const $=id=>document.getElementById(id);function message(s){$('error').textContent=s||''}
async function api(path,body){let options={headers:{'X-Photo-Story-Token':token,'X-Photo-Story-Session':sessionID}};if(body!==undefined){options.method='POST';options.headers['Content-Type']='application/json';options.body=JSON.stringify(body)}let controller=new AbortController();options.signal=controller.signal;let timeout=setTimeout(()=>controller.abort(),path.startsWith('/api/ocr/')?190000:5000);try{let r=await fetch(endpoint(path),options);if(!r.ok)throw new Error(await r.text());return await r.json()}finally{clearTimeout(timeout)}}
async function health(){try{let h=await api('/api/health');if(!$('ocrEnd').value){let d=new Date();$('ocrEnd').value=localDay(d);d.setMonth(d.getMonth()-h.ocrMonths);$('ocrStart').value=localDay(d)}$('connection').textContent='Service available';$('app').hidden=false;$('login').hidden=true;return true}catch(e){$('connection').textContent='Service unavailable or access code is invalid. Check the Mac and retry.';$('login').hidden=false;return false}}
$('connect').onclick=async()=>{token=$('token').value.trim();sessionStorage.setItem('photoStoryToken',token);if(await health()){message('');await loadDrafts();await events()}};
function configureMerge(list) {
  $('mergeOpen').hidden=list.length<2;
  $('mergeOpen').onclick=()=>{
    const dialog=$('mergeDialog'), apply=$('mergeApply'), chosen=new Set();
    $('mergeChoices').replaceChildren();
    $('mergeName').value=''; $('mergeAll').checked=false; $('mergeError').textContent='';
    apply.disabled=true;
    for(const event of list){
      const row=document.createElement('label'), box=document.createElement('input');
      box.type='checkbox';
      box.onchange=()=>{
        if(box.checked)chosen.add(event.id);else chosen.delete(event.id);
        apply.disabled=$('mergeCancel').disabled || chosen.size<2;
      };
      row.append(box, event.name+' — '+event.date+' · '+event.photos.length+' photos');
      $('mergeChoices').append(row);
    }
    $('mergeCancel').onclick=()=>dialog.close();
    apply.onclick=async()=>{
      if(chosen.size<2)return;
      apply.disabled=true;
      $('mergeCancel').disabled=true;
      dialog.oncancel=e=>e.preventDefault();
      try {
        const data=await api('/api/events/merge',{ids:Array.from(chosen),name:$('mergeName').value,selectAll:$('mergeAll').checked});
        dialog.close();
        await events();
        document.getElementById('event-'+data.id)?.scrollIntoView({block:'start'});
      } catch(e) {
        $('mergeError').textContent=e.message;
        apply.disabled=chosen.size<2;
      } finally {
        $('mergeCancel').disabled=false;
        dialog.oncancel=null;
      }
    };
    dialog.showModal();
  };
}
async function events(){try{let data=await api('/api/events');$('scanstatus').textContent=data.busy?'Scanning or exporting…':data.events.length?'Select photos to include.':'No events loaded.';$('mergeOpen').hidden=true;if(data.busy){clearTimeout(timer);timer=setTimeout(events,1800);return}configureMerge(data.events);let root=$('events');root.replaceChildren();for(let event of data.events){let h=document.createElement('h3');h.id='event-'+event.id;h.textContent=event.name+' — '+event.date;root.append(h);let grid=document.createElement('div');grid.className='grid';root.append(grid);for(let photo of event.photos){let b=document.createElement('button');b.className='photo'+(photo.selected?' selected':'');let image=document.createElement('img');image.alt=photo.filename;let label=document.createElement('span');label.textContent=photo.filename;b.append(image,label);grid.append(b);fetch(endpoint('/api/photo/'+photo.id),{headers:{'X-Photo-Story-Token':token,'X-Photo-Story-Session':sessionID}}).then(r=>r.ok?r.blob():null).then(blob=>{if(blob)image.src=URL.createObjectURL(blob)}).catch(()=>{});b.onclick=async()=>{try{await api('/api/select',{id:photo.id,selected:!photo.selected});photo.selected=!photo.selected;b.classList.toggle('selected',photo.selected)}catch(e){message(e.message)}}}}}catch(e){message(e.message);health()}}
$('scan').onclick=async()=>{try{message('');await api('/api/scan',{start:$('start').value,end:$('end').value});await events()}catch(e){message(e.message)}};
$('create').onclick=async()=>{try{message('');let data=await api('/api/create',{});await loadDrafts();$('drafts').value=data.id;openDraft();message('Draft created.')}catch(e){message(e.message)}};
let available=[];async function loadDrafts(){try{available=await api('/api/drafts');let list=$('drafts');list.replaceChildren();for(let d of available){let o=document.createElement('option');o.value=d.id;o.textContent=d.title||'Untitled draft';list.append(o)}}catch(e){message(e.message)}}
function openDraft(){current=available.find(d=>d.id===$('drafts').value);if(!current)return;$('title').value=current.title;$('body').value=current.markdown;$('editor').hidden=false;message('')}
$('open').onclick=openDraft;$('refresh').onclick=loadDrafts;
$('save').onclick=async()=>{if(!current)return;try{let d=await api('/api/draft',{id:current.id,revision:current.revision,title:$('title').value,markdown:$('body').value});current=d;message('Draft saved.');await loadDrafts()}catch(e){message(e.message)}};
let ocrSelection=new Set();
async function ocrScan(){try{ocrSelection.clear();$('ocrResults').replaceChildren();$('ocrStatus').textContent='Loading screenshots…';let data=await api('/api/ocr/screenshots',{start:$('ocrStart').value,end:$('ocrEnd').value});let root=$('ocrPhotos');root.replaceChildren();$('ocrStatus').textContent=data.photos.length+' screenshots';for(let p of data.photos){let button=document.createElement('button');button.className='photo';let img=document.createElement('img'),label=document.createElement('span');img.alt=p.filename;label.textContent=p.filename;button.append(img,label);root.append(button);fetch(endpoint('/api/ocr/photo/'+p.id),{headers:{'X-Photo-Story-Token':token,'X-Photo-Story-Session':sessionID}}).then(r=>r.ok?r.blob():null).then(b=>{if(b)img.src=URL.createObjectURL(b)});button.onclick=()=>{if(ocrSelection.has(p.id))ocrSelection.delete(p.id);else ocrSelection.add(p.id);button.classList.toggle('selected')}}}catch(e){$('ocrStatus').textContent=e.message}}
$('ocrScan').onclick=ocrScan;$('ocrSize').oninput=()=>{$('ocrPhotos').style.gridTemplateColumns='repeat(auto-fill,minmax('+$('ocrSize').value+'px,1fr))'};
function ocrMove(n){for(let id of ['ocrStart','ocrEnd']){let d=new Date($(id).value+'T12:00:00');d.setMonth(d.getMonth()+n);$(id).value=localDay(d)}ocrScan()}
$('ocrPrev').onclick=()=>ocrMove(-1);$('ocrNext').onclick=()=>ocrMove(1);
async function ocrRun(mode){if(!ocrSelection.size){$('ocrStatus').textContent='Select screenshots first.';return}let results=$('ocrResults');results.replaceChildren();for(let id of ['ocrCompare','ocrPreview','ocrConvert'])$(id).disabled=true;try{for(let id of ocrSelection){$('ocrStatus').textContent='Processing screenshot…';try{let r=await api('/api/ocr/'+(mode==='compare'?'compare':mode==='preview'?'preview':'convert'),{id});let section=document.createElement('section');if(mode==='compare'){let heading=document.createElement('h3');heading.textContent=r.filename;section.append(heading);let columns=document.createElement('div');columns.className='bar';for(let item of [['Apple Vision',r.apple,r.appleSeconds],['PaddleOCR-VL',r.paddle,r.paddleSeconds]]){let box=document.createElement('div');box.style='flex:1;min-width:250px';let h=document.createElement('h4'),pre=document.createElement('pre');h.textContent=item[0]+' · '+item[2].toFixed(2)+' s';pre.style='white-space:pre-wrap;overflow-wrap:anywhere';pre.textContent=item[1]||'No text recognized.';box.append(h,pre);columns.append(box)}section.append(columns)}else if(mode==='preview'){let heading=document.createElement('h3'),editor=document.createElement('textarea'),save=document.createElement('button'),status=document.createElement('p');heading.textContent=r.filename;editor.value=r.text;editor.setAttribute('aria-label','OCR text for '+r.filename);save.textContent='Save Note';save.onclick=async()=>{save.disabled=true;try{let saved=await api('/api/ocr/save',{id,text:editor.value});status.textContent=saved.message;editor.disabled=true}catch(e){status.textContent=e.message;save.disabled=false}};section.append(heading,editor,save,status)}else section.textContent=r.message;results.append(section)}catch(e){let p=document.createElement('p');p.textContent=e.message;results.append(p)}}$('ocrStatus').textContent=mode==='preview'?'Review and edit the text, then save each note.':'Finished.'}finally{for(let id of ['ocrCompare','ocrPreview','ocrConvert'])$(id).disabled=false}}
$('ocrCompare').onclick=()=>ocrRun('compare');$('ocrPreview').onclick=()=>ocrRun('preview');$('ocrConvert').onclick=()=>ocrRun('convert');
let today=new Date();const localDay=d=>[d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-');$('end').value=localDay(today);today.setDate(today.getDate()-7);$('start').value=localDay(today);if(token)health().then(ok=>{if(ok){loadDrafts();events()}});setInterval(()=>{if(token)health()},15000);
</script></body></html>
"""#
}
