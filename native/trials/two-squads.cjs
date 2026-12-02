'use strict';
const fs = require('node:fs');
const path = require('node:path');
const {createHash,randomUUID} = require('node:crypto');
const {createInterface} = require('node:readline');
const D = require('../squad-dispatch.cjs');
const C = require('../campaign.js');
const B = require('../campaign-battle.js');
const {battleAction} = require('./two-squad-fixtures.cjs');
const labels={short:'近道を進む',safe:'安全な道を進む',treat:'薬で手当てして近道へ',begin:'戦闘開始',position:'ポーターを南端に配置',auto:'次の1手を任せる',retreat:'撤退',finishBattle:'戦闘結果を確定',rest:'野営で休息する',onward:'街道へ進む',deliver:'荷物を引き渡す'};

function options(s) {
  const c=s.campaign, kind=s.wait?.kind;
  let actions=[];
  switch(kind){
  case 'dispatch': case 'road': actions=['short','safe'];break;
  case 'crisis': actions=C.view(c).crateCrisis?.count?['short','safe','treat']:['short','safe'];break;
  case 'deployment': actions=['begin','position','retreat'];break;
  case 'battle': actions=c.battle.result?['finishBattle']:['auto','retreat'];break;
  case 'camp': actions=c.journey.rested?['onward']:['onward','rest'];break;
  case 'delivery': actions=['deliver'];break;
  }
  const result=actions.map(action=>({label:labels[action],action,args:[]}));
  if(kind==='battle' && !c.battle.result){
    const b=c.battle, actor=b.units.find(u=>u.id===b.actor);
    for(const [action,name] of [['action_attack','攻撃'],['action_skill','スキル'],['action_item','投薬'],['action_defend','防御'],['action_move','移動']]){
      const targets=action==='action_defend'?[null]:action==='action_move'?Array.from(B.paths(b,actor,B.moveReach(actor)).keys()):b.units.map(u=>u.id);
      for(const target of targets) if(B.legal(b,action,target)){
        const unit=b.units.find(u=>u.id===target);
        const suffix=unit?unit.name:typeof target==='number'?('マス '+target):'';
        result.push({label:name+' '+suffix,action:'act',args:[action,target]});
      }
    }
  }
  return result;
}
function status(s) {
  const v=D.view(s);
  for(const [i,row] of v.squads.entries())row.options=options(s.squads[i]);
  return v;
}
function run(fixture,folder) {
  const initial=fs.readFileSync(fixture,'utf8');
  D.deserialize(initial);
  const seedHash=createHash('sha256').update(initial).digest('hex');
  const slot=path.join(folder,'two-squads.json'),lock=path.join(folder,'two-squads.lock');
  if(path.resolve(slot)===path.resolve(fixture))throw Error('試遊の入力セーブとは別の場所を選んでください。');
  fs.mkdirSync(folder,{recursive:true});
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
      if(request.op==='advance')D.advance(s);
      else if(request.op==='perform'){
        const team=s.squads.find(t=>t.id===request.id);
        if(!team)throw Error('隊が見つかりません。');
        let action=request.action,args=request.args||[];
        if(action==='auto'){if(team.wait?.kind!=='battle'||team.campaign.battle.result)throw Error('戦闘の手番ではありません。');action='act';args=battleAction(team.campaign);}
        if(action==='position'){action='deploy';args=[team.carrier,43];}
        D.perform(s,team.id,request.revision,action,args);
      }else if(request.op!=='status')throw Error('不明な操作です。');
      const next=D.serialize(s);
      if(!exists || next!==raw){
        temp=path.join(folder,'.two-squads-'+randomUUID()+'.tmp');
        fs.writeFileSync(temp,JSON.stringify({fixture:seedHash,data:next}),{flag:'wx'});
        fs.renameSync(temp,slot);temp=null;
      }
      return {ok:true,token:createHash('sha256').update(next).digest('hex'),view:status(s)};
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
