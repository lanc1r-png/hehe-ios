import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
import {test} from 'node:test';
const code=fs.readFileSync(new URL('./NinoConnectDrive.gs',import.meta.url),'utf8');

function fixture({scope='guest',age=0,unread=2}={}) {
  const device='00000000-0000-0000-0000-000000000001', now=Math.floor(Date.now()/1000)-age;
  const row={key:{site:'manga',titleID:3},title:'Манга',status:'active',unread,total:12,checkedAt:now};
  const data={version:1,deviceID:device,scope,generatedAt:now,libraryTruncated:false,favorites:[row],
    resume:[{key:row.key,title:row.title,partID:10,partLabel:'Глава 10',percent:42,updatedAt:now}]};
  const bytes=Buffer.from(JSON.stringify(data));
  return {getName:()=>`Yume-Connect-${device}.json`,getSize:()=>bytes.length,getSharingAccess:()=>'private',
    getMimeType:()=>'application/json',getBlob:()=>({getBytes:()=>bytes,getDataAsString:()=>bytes.toString('utf8')})};
}
function env({enabled=true,files=[fixture()],sharing='private',failSend=false}={}) {
  const state={ownerId:'1234',chatId:'1234',offset:1,paused:false};
  const calls=[],saves=[];
  let reads=0;
  const props={YUME_CONNECT_ENABLED:enabled?'true':'false',YUME_CONNECT_DRIVE_FOLDER_ID:'test_folder_12345',YUME_CONNECT_SCOPE:'guest'};
  const ctx=vm.createContext({console:{log:()=>{}},
    props_:()=>({getProperty:k=>props[k]}),
    DriveApp:{Access:{PRIVATE:'private'},getFolderById:()=>{reads++;let i=0;return {getSharingAccess:()=>sharing,getFiles:()=>({hasNext:()=>i<files.length,next:()=>files[i++]})};}},
    api_:(method,body)=>{calls.push({method,body});if(failSend)throw new Error('test');},
    save_:s=>saves.push(JSON.parse(JSON.stringify(s)))});
  vm.runInContext(code,ctx);
  const handle=(text,owner=1234,id=5,chat=1234)=>ctx.ycHandle_(state,{update_id:id},{text,from:{id:owner},chat:{id:chat}});
  return {state,handle,calls,saves,get reads(){return reads;}};
}
test('owner gate and default-off feature flag',()=>{
  const x=env({enabled:false});
  assert.equal(x.handle('/yume'),false);assert.equal(x.reads,0); assert.equal(x.calls.length,0);
  const y=env();assert.equal(y.handle('/yume',55),false);assert.equal(y.handle('/yume',1234,5,55),false);
  assert.equal(y.handle('/unknown'),false);assert.equal(y.reads,0);assert.equal(y.calls.length,0);
});
test('only approved commands, exact recipient and no markup; replay ignored',()=>{
  const x=env();
  assert.equal(x.handle('/yume_continue'),true);
  assert.equal(x.calls[0].method,'sendMessage'); assert.equal(x.calls[0].body.chat_id,'1234');
  assert.match(x.calls[0].body.text,/Глава 10/); assert.equal(x.calls[0].body.parse_mode,undefined);
  assert.equal(x.saves[0].lastOperation.status,'claimed');
  assert.equal(x.saves[0].offset,6); assert.equal(x.state.lastOperation.status,'accepted_by_telegram');
  assert.equal(x.handle('/yume_continue'),false); assert.equal(x.calls.length,1);
  assert.equal(x.handle('/yume_library delete',1234,6),false);
  assert.equal(x.handle('/yume_updates',1234,6),true); assert.match(x.calls[1].body.text,/\+2/);
});
test('uncertain send pauses and never retries',()=>{
  const x=env({failSend:true});
  assert.equal(x.handle('/yume'),true);assert.equal(x.state.paused,true);
  assert.equal(x.state.lastOperation.status,'uncertain');assert.equal(x.handle('/yume',1234,6),false);
  assert.equal(x.calls.length,1);
});
test('old, public, malformed and different scope are not disclosed',()=>{
  for(const x of [env({sharing:'public'}),env({files:[fixture({scope:'a'.repeat(64)})]}),env({files:[fixture({unread:true})]})]){
    assert.equal(x.handle('/yume_updates'),true);assert.match(x.calls[0].body.text,/Не удалось безопасно/);
    assert.doesNotMatch(x.calls[0].body.text,/Манга/);
  }
  const old=env({files:[fixture({age:86401})]});old.handle('/yume_updates');assert.match(old.calls[0].body.text,/Нет актуальной/);
  const stale=env({files:[fixture({age:1000})]});stale.handle('/yume_updates');assert.match(stale.calls[0].body.text,/устаревшие/);
});
