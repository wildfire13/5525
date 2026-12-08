'use strict';
const fs = require('node:fs');
const path = require('node:path');
const {createHash,randomUUID} = require('node:crypto');
const {createInterface} = require('node:readline');
const D = require('../squad-dispatch.cjs');
const C = require('../campaign.js');
const bridge = require('../bridge.cjs');
const labels={short:'近道を進む',safe:'安全な道を進む',treat:'薬で手当てして近道へ',rest:'野営で休息する',onward:'街道へ進む',deliver:'荷物を引き渡す'};

function options(s) {
  const c=s.campaign, kind=s.wait?.kind;
  let actions=[];
  switch(kind){
  case 'dispatch': case 'road': actions=['short','safe'];break;
  case 'crisis': actions=C.view(c).crateCrisis?.count?['short','safe','treat']:['short','safe'];break;
  case 'camp': actions=c.journey.rested?['onward']:['onward','rest'];break;
  case 'delivery': actions=['deliver'];break;
  }
  return actions.map(action=>({label:labels[action],action,args:[]}));
}
function status(s) {
  const v=D.view(s);
  for(const [i,row] of v.squads.entries())row.options=options(s.squads[i]);
  return v;
}
function battlefield(state,request,playback) {
  const team=state.squads.find(s=>s.id===request.id);
  if(!team?.wait || !['deployment','battle'].includes(team.wait.kind) || team.revision!==request.revision)
    throw Error('この隊の戦闘指示を読み直してください。');
  const p=request.command;
  if(p.op==='presentation_next' || p.op==='presentation_finish'){
    const current=playback.frames?.[0]?.presentation;
    if(playback.team!==team.id || playback.revision!==team.revision || !current || p.id!==current.id || (p.op==='presentation_next' && p.index!==current.index))
      throw Error('演出の状態が変わりました。');
    if(p.op==='presentation_finish')playback.frames=playback.frames.slice(-1);
    else playback.frames.shift();
    return playback.frames[0];
  }
  if(p.op==='campaign' && ['finishBattle','retreat'].includes(p.action)){
    D.perform(state,team.id,team.revision,p.action);
    playback.frames=[];
    return {ok:true,closed:true};
  }
  const read=['view','preview','hover_preview','battle_equipment','record'].includes(p.op);
  const write=['act','select_skill','select_return_skill'].includes(p.op) ||
    (p.op==='campaign' && ['deploy','deployment_assign','chooseFormation','deployment_reset','begin'].includes(p.action));
  if(!read && !write)throw Error('本部の戦闘からは実行できない操作です。');
  const loaded=bridge.handle({op:'campaign_load',data:C.serialize(team.campaign)});
  if(!loaded.ok)throw Error(loaded.error);
  let reply=p.op==='view'?loaded:bridge.handle(p);
  if(!write || !reply.ok)return reply;
  // Commit the legal turn before playing its frames, so closing mid-animation never duplicates the turn.
  const frames=[];
  while(reply.presentation){
    frames.push(structuredClone(reply));
    const {id,index}=reply.presentation;
    reply=bridge.handle({op:'presentation_next',id,index});
    if(!reply.ok)throw Error(reply.error);
  }
  const saved=bridge.handle({op:'campaign_save',autosave:true});
  if(!saved.ok)throw Error(saved.error);
  team.campaign=C.deserialize(JSON.stringify(saved.data));
  team.wait.kind=team.campaign.phase;
  team.revision++;
  Object.assign(playback,{team:team.id,revision:team.revision,frames:[...frames,reply]});
  return playback.frames[0];
}
function inspect(state,request) {
  const team=state.squads.find(s=>s.id===request.id);
  if(!team)throw Error('隊を選択してください。');
  const c=structuredClone(team.campaign),home=request.op==='town';
  if(home){
    if(!D.view(state).canPack)throw Error('出発後は各隊の現在地を本部で確認してください。');
    for(const s of state.squads)for(const id of s.campaign.selected)c.characters[id]=structuredClone(s.campaign.characters[id]);
    Object.assign(c.characters,structuredClone(state.headquarters.characters));
    c.selected=state.squads.flatMap(s=>s.campaign.selected);
    c.gold=D.view(state).gold;
  }
  const cmd=request.command;
  const loaded=bridge.handle({op:'campaign_load',data:C.serialize(c)});
  if(!loaded.ok)throw Error(loaded.error);
  const preview=cmd.op==='record' || (cmd.op==='campaign' && ['previewGear','inventoryQuote'].includes(cmd.action));
  if(cmd.op!=='view' && !preview)
    return {ok:false,error:home?'派遣の指示はギルドの「派遣部隊」から行えます。':'この人員と装備は第'+team.id+'隊に所属しています。'};
  const reply=preview?bridge.handle(cmd):loaded;
  if(!home && reply.campaign){
    // Keep the party inspector open when inspecting gear while the squad is in combat.
    reply.state=null;
    reply.campaign.phase='town';
  }
  return reply;
}
function run(fixture,folder) {
  const initial=fs.readFileSync(fixture,'utf8');
  D.deserialize(initial);
  const seedHash=createHash('sha256').update(initial).digest('hex');
  const slot=path.join(folder,'two-squads.json'),lock=path.join(folder,'two-squads.lock');
  if(path.resolve(slot)===path.resolve(fixture))throw Error('試遊の入力セーブとは別の場所を選んでください。');
  fs.mkdirSync(folder,{recursive:true});
  const playback={};
  return request=>{
    const fd=fs.openSync(lock,'wx');
    let temp;
    try{
      let raw=initial;
      const exists=fs.existsSync(slot);
      if(exists){
        const saved=JSON.parse(fs.readFileSync(slot,'utf8'));
        if(saved.fixture!==seedHash || typeof saved.data!=='string')throw Error('この試遊枠は別の条件で使用されています。');
        raw=saved.data;
      }
      const s=D.deserialize(raw);
      const token=createHash('sha256').update(raw).digest('hex');
      if(request.op!=='status' && request.token!==token)throw Error('別の操作で進行しました。現在の画面を再読込してください。');
      let board;
      if(request.op==='board')board=battlefield(s,request,playback);
      else if(request.op==='town' || request.op==='roster')board=inspect(s,request);
      else if(request.op==='pack')D.pack(s,request.east);
      else if(request.op==='handoff')D.handoff(s,request.fromSquad,request.fromRevision,request.fromMember,request.toSquad,request.toRevision,request.toMember,request.item);
      else if(request.op==='advance')D.advance(s);
      else if(request.op==='perform'){
        const team=s.squads.find(t=>t.id===request.id);
        if(!team)throw Error('隊が見つかりません。');
        D.perform(s,team.id,request.revision,request.action,request.args||[]);
      }else if(request.op!=='status')throw Error('不明な操作です。');
      const next=D.serialize(s);
      if(!exists || next!==raw){
        temp=path.join(folder,'.two-squads-'+randomUUID()+'.tmp');
        fs.writeFileSync(temp,JSON.stringify({fixture:seedHash,data:next}),{flag:'wx'});
        fs.renameSync(temp,slot);temp=null;
      }
      return {ok:true,token:createHash('sha256').update(next).digest('hex'),view:status(s),...(board?{board}:{})};
    }finally{
      if(temp && fs.existsSync(temp))fs.unlinkSync(temp);
      fs.closeSync(fd);fs.unlinkSync(lock);
    }
  };
}
if(require.main===module){
  const [fixture,folder]=process.argv.slice(2);
  if(!fixture||!folder){console.error('node two-squads.cjs <条件セーブ> <試遊専用フォルダ>');process.exitCode=2;}
  else{
    let handle;
    createInterface({input:process.stdin}).on('line',line=>{
      try{handle??=run(fixture,folder);console.log(JSON.stringify(handle(JSON.parse(line))));}
      catch(error){console.log(JSON.stringify({ok:false,error:error.message}));}
    });
  }
}
module.exports={run};
