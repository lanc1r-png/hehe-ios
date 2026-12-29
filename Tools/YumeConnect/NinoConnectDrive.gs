// Optional Yume Connect adapter for Nino Bridge v0.6.0 (Apps Script V8).
// Requires explicit owner approval, private Drive folder and pinned account scope.
// Uses existing verified owner state and api_; no new bot token, Worker, or webhook.
const YC = Object.freeze({maxBytes:196608, live:900, display:86400, prefix:'Yume-Connect-',
  sites:{anime:'Аниме',manga:'Манга',ranobe:'Ранобэ'},
  statuses:{active:'В процессе',planned:'В планах',done:'Завершено',dropped:'Брошено'}});
function ycOwn_(obj,key) { return Object.prototype.hasOwnProperty.call(obj,key); }
function ycCommand_(text) {
  if(typeof text!=='string' || text.length>100) return null;
  const t=text.trim().split(/\s+/);
  if(t.length===1 && ['/yume','/yume_continue','/yume_updates','/yume_library','/yume_recommend'].includes(t[0])) return t;
  if(t.length===2 && t[0]==='/yume_library' && ycOwn_(YC.statuses,t[1])) return t;
  return null;
}
function ycRequire_(condition) { if(!condition) throw new Error('Invalid Connect snapshot'); }
function ycInt_(x,lo,hi) { return Number.isSafeInteger(x)&&x>=lo&&x<=hi; }
function ycLabel_(s) {
  if(typeof s!=='string'||!s.trim()||/[\p{Cc}\p{Cf}]/u.test(s)) return false;
  try { return encodeURIComponent(s).replace(/%[0-9A-F]{2}/g,'x').length<=384; } catch (_) { return false; }
}
function ycID_(r) {
  ycRequire_(r&&r.key&&ycOwn_(YC.sites,r.key.site)&&ycInt_(r.key.titleID,1,499999999));
  return r.key.site+':'+r.key.titleID;
}
function ycValidate_(d,device,now,scope) {
  ycRequire_(d&&d.version===1&&typeof d.deviceID==='string'&&d.deviceID.toLowerCase()===device&&d.scope===scope&&
    ycInt_(d.generatedAt,0,now+300)&&typeof d.libraryTruncated==='boolean');
  for(const [kind,max] of [['favorites',120],['resume',12]]) {
    ycRequire_(Array.isArray(d[kind])&&d[kind].length<=max);
    const seen=new Set();
    for(const r of d[kind]) {
      const id=ycID_(r); ycRequire_(!seen.has(id)&&ycLabel_(r.title)); seen.add(id);
      if(kind==='favorites') {
        ycRequire_((r.status==null||ycOwn_(YC.statuses,r.status))&&ycInt_(r.unread,0,1000000)&&
          (r.total==null||ycInt_(r.total,0,1000000))&&(r.checkedAt==null||ycInt_(r.checkedAt,0,d.generatedAt+300)));
      } else {
        ycRequire_(ycInt_(r.partID,1,2147483647)&&ycLabel_(r.partLabel)&&
          (r.percent==null||ycInt_(r.percent,0,100))&&ycInt_(r.updatedAt,0,d.generatedAt+300));
      }
    }
  }
  return d;
}
function ycLatest_(now) {
  const prop=props_();
  const id=prop.getProperty('YUME_CONNECT_DRIVE_FOLDER_ID')||'';
  const scope=prop.getProperty('YUME_CONNECT_SCOPE')||'';
  ycRequire_(/^[A-Za-z0-9_-]{10,150}$/.test(id)&&(scope==='guest'||/^[a-f0-9]{64}$/.test(scope)));
  const folder=DriveApp.getFolderById(id);
  ycRequire_(folder.getSharingAccess()===DriveApp.Access.PRIVATE);
  const files=folder.getFiles(), devices=new Set(), candidates=[];
  let inspected=0;
  while(files.hasNext()) {
    ycRequire_(++inspected<=250);
    const f=files.next(), m=/^Yume-Connect-([a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12})\.json$/i.exec(f.getName());
    if(!m) continue;
    const device=m[1].toLowerCase();
    ycRequire_(!devices.has(device)&&devices.size<12&&f.getSharingAccess()===DriveApp.Access.PRIVATE&&
      f.getSize()<=YC.maxBytes&&['application/json','application/octet-stream','text/plain'].includes(f.getMimeType()));
    devices.add(device);
    const blob=f.getBlob();
    ycRequire_(blob.getBytes().length<=YC.maxBytes);
    const v=ycValidate_(JSON.parse(blob.getDataAsString('UTF-8')),device,now,scope);
    if(now-v.generatedAt<=YC.display) candidates.push(v);
  }
  candidates.sort((a,b)=>b.generatedAt-a.generatedAt||a.deviceID.toLowerCase().localeCompare(b.deviceID.toLowerCase()));
  return candidates[0]||null;
}
function ycUpdates_(data) {
  return data.favorites.filter(r=>r.unread>0&&r.status!=='dropped').sort((a,b)=>b.unread-a.unread||
    a.key.site.localeCompare(b.key.site)||a.key.titleID-b.key.titleID);
}
function ycFavorite_(r) {
  return '• '+r.title+' · '+YC.sites[r.key.site]+' · '+(YC.statuses[r.status]||'Без статуса')+(r.unread?' · +'+r.unread:'');
}
function ycText_(cmd,data,now) {
  if(!data) return 'Нет актуальной сводки. Открой Yume и обнови Connect.';
  const age=Math.max(0,Math.floor((now-data.generatedAt)/60));
  const head='Yume Connect · '+age+' мин назад'+(now-data.generatedAt>YC.live?' (устаревшие сведения)':'');
  let lines=[];
  switch(cmd[0]) {
    case '/yume': lines=['Избранное в сводке: '+data.favorites.length,'С обновлениями: '+ycUpdates_(data).length,
      'Недавние позиции: '+data.resume.length,'/yume_continue /yume_updates /yume_library /yume_recommend']; break;
    case '/yume_continue': lines=data.resume.slice(0,5).map(r=>'• '+r.title+' · '+YC.sites[r.key.site]+' · '+r.partLabel+(r.percent==null?'':' · '+r.percent+'%')); break;
    case '/yume_updates': lines=ycUpdates_(data).slice(0,8).map(ycFavorite_); break;
    case '/yume_library': {
      const rows=cmd[1]?data.favorites.filter(r=>r.status===cmd[1]):data.favorites;
      lines=rows.slice(0,8).map(ycFavorite_);
      if(rows.length>8) lines.push('Показано 8 из '+rows.length+' в сводке.');
      break;
    }
    case '/yume_recommend': {
      const seen=new Set();
      for(const row of ycUpdates_(data).filter(r=>r.status!=='done').concat(data.favorites.filter(r=>r.status==='planned'))) {
        const id=ycID_(row); if(seen.has(id)) continue; seen.add(id);
        lines.push(ycFavorite_(row)+(row.unread?' — есть обновления':' — в планах'));
        if(lines.length===5) break;
      }
      break;
    }
  }
  if(data.libraryTruncated) lines.push('Сводка ограничена 120 избранными тайтлами.');
  const result=head+'\n'+(lines.length?lines.join('\n'):'Пока ничего нет.');
  return result.length<=2500?result:Array.from(result).slice(0,1200).join('')+'\n…';
}
// Called inside existing locked poll_, after privateMessage_ and before the mail route.
// Returns true only for an explicitly enabled, exact, verified owner command.
// Uses the same persisted lastOperation claim and monotonic offset as v0.6.0.
// No retry after uncertainty; existing resumeAfterReview remains authoritative.
function ycHandle_(s,u,m) {
  if(s.paused||props_().getProperty('YUME_CONNECT_ENABLED')!=='true'||!m||!m.from||!m.chat||
    String(m.from.id)!==s.ownerId||String(m.chat.id)!==s.chatId||s.ownerId!==s.chatId||
    !/^\d+$/.test(s.chatId)||!Number.isSafeInteger(u.update_id)||u.update_id<s.offset) return false;
  const cmd=ycCommand_(m.text);
  if(!cmd) return false;
  let text;
  try { const now=Math.floor(Date.now()/1000); text=ycText_(cmd,ycLatest_(now),now); }
  catch (_) { text='Не удалось безопасно прочитать сводку. Проверь личную папку Yume Connect.'; }
  s.offset=u.update_id+1;
  s.lastUpdateAt=Date.now();
  s.lastOperation={id:'NTB-YC-'+u.update_id,status:'claimed',at:Date.now()};
  save_(s);
  try {
    api_('sendMessage',{chat_id:s.chatId,text:text,link_preview_options:{is_disabled:true}});
  } catch (_) {
    s.lastOperation.status='uncertain'; s.paused=true; save_(s);
    console.log('Paused: Connect reply outcome uncertain. No auto-retry.');
    return true;
  }
  s.lastOperation.status='accepted_by_telegram';
  save_(s);
  return true;
}
