'use strict';
// Opt in only when constructing a new battle. A loaded battle owns its rules.
const rules={
  max:4,recovery:2,opening:2,
  terrain:{spentHerbs:{recovery:1},trap:{max:-1}},
  costs:{action_move:1,action_attack:1,action_defend:1,action_return:2,action_trial_cast:2,action_skill:2,action_end_turn:0},
  skills:{skill_heal:1,skill_cover:1,skill_mana_gift:1,skill_stamp:2},
  terminal:['action_defend','action_end_turn','action_cut_rope','action_prepare_signal','action_return']
};
function repeatable(s,key){
  return s.apVersion===2&&(key==='action_move'||key==='action_attack');
}
function init(s,trial){
  s.apVersion=trial===2?2:1;
  if(typeof process!=='undefined'&&process.env.NATIVE5525_AP_LINE_CHARGE==='1')s.apLineCharge=true;
  for(const u of s.units)u.ap=0;
}
function begin(s,a){
  const f=s.field;
  const terrain=f?.looted&&a.pos===f.cache?'spentHerbs':f&&a.pos===f.trap?'trap':null;
  const mod=rules.terrain[terrain];
  const max=rules.max+(mod?.max??0);
  const bonus=a.lineCharge?1:0;
  delete a.lineCharge;
  const recovery=a.apStarted?rules.recovery+(mod?.recovery??0)+bonus:rules.opening;
  a.apStarted=true;
  a.ap=Math.min(max,a.ap+recovery);
  s.apTurn={actorId:a.id,max,recovery,terrain,used:[],...(bonus?{lineBonus:bonus}:{})};
}
function group(kind){
  if(kind==='action_move'||kind==='action_attack')return kind;
  if(kind==='action_skill'||kind==='action_return')return 'skill';
  if(kind==='action_defend'||kind==='action_end_turn'||kind.startsWith('action_order_'))return null;
  return 'tool';
}
function cost(kind,skill){
  if(kind==='action_end_turn'||kind.startsWith('action_order_'))return 0;
  return Math.max(1,(kind==='action_skill'?rules.skills[skill]:undefined)??rules.costs[kind]??1);
}
function reason(s,a,kind,skill){
  if(!s.apVersion)return null;
  if(typeof kind!=='string')return '行動未指定';
  if(!a||s.apTurn?.actorId!==a.id||s.result||s.deploying||a.hp<=0)return '手番外';
  if(!repeatable(s,kind)&&s.apTurn.used.includes(group(kind)))return 'この手番で使用済み';
  const need=cost(kind,skill);
  return a.ap<need?`AP不足（必要${need}／残り${a.ap}）`:null;
}
function terminal(kind,skill){
  return rules.terminal.includes(kind)||(kind==='action_skill'&&skill==='skill_stamp');
}
function charges(s,kind,skill){
  return s.apLineCharge&&kind==='action_skill'&&skill==='skill_defense_line';
}
function spend(s,a,kind,skill){
  if(charges(s,kind,skill))a.lineCharge=true;
  a.ap-=cost(kind,skill);
  const key=group(kind);
  if(key)s.apTurn.used.push(key);
}
function quote(s,a,kind,skill){
  const actionCost=cost(kind,skill);
  return {actionCost,...(charges(s,kind,skill)?{nextRecoveryBonus:1}:{}),apAfter:a.ap-actionCost,endsTurn:terminal(kind,skill)||a.ap===actionCost};
}
function token(s){
  return JSON.stringify([s.campaignToken,s.campaignStage,s.actor,s.units.find(u=>u.id===s.actor)?.selectedSkillKey,s.actions,s.apTurn?.used,s.commandGauge]);
}
function view(s,a,choices,skill){
  if(!s.apVersion||!a||!s.apTurn||s.result)return {};
  const actions={};
  for(const [kind,targets] of Object.entries(choices)){
    const q=quote(s,a,kind,skill);
    const why=a.side!=='ally'?'敵の手番':reason(s,a,kind,skill)||
      (targets.length?null:kind==='action_attack'&&a.job==='job_porter'?'ポーターは攻撃不可':'対象・射程・使用条件を確認');
    actions[kind]={cost:q.actionCost,...(q.nextRecoveryBonus?{nextRecoveryBonus:q.nextRecoveryBonus}:{}),available:!why,reason:why,endsTurn:q.endsTurn};
  }
  return {ap:{...s.apTurn,current:a.ap,token:token(s),actions}};
}
function valid(s){
  if(s.apLineCharge!==undefined&&(!s.apVersion||s.apLineCharge!==true))return false;
  if(s.units.some(u=>u.lineCharge!==undefined&&(!s.apLineCharge||u.lineCharge!==true||!u.apStarted)))return false;
  if(s.apVersion===undefined)return s.apTurn===undefined;
  if(![1,2].includes(s.apVersion)||!s.units.every(u=>Number.isInteger(u.ap)&&u.ap>=0&&u.ap<=rules.max&&
    (u.apStarted===true||u.apStarted===undefined&&u.ap===0)))return false;
  if(s.result||s.deploying)return s.apTurn===undefined;
  const t=s.apTurn,a=s.units.find(u=>u.id===s.actor);
  return !!a?.apStarted&&t?.actorId===a.id&&a.ap>0&&a.ap<=t.max&&
    [null,'spentHerbs','trap'].includes(t.terrain)&&t.max===rules.max+(rules.terrain[t.terrain]?.max??0)&&
    (t.lineBonus===undefined?[rules.opening,rules.recovery+(rules.terrain[t.terrain]?.recovery??0)].includes(t.recovery):
      s.apLineCharge&&t.lineBonus===1&&t.recovery===rules.recovery+(rules.terrain[t.terrain]?.recovery??0)+1)&&
    Array.isArray(t.used)&&t.used.length+a.ap<=t.max&&
    t.used.every((key,i)=>repeatable(s,key)||t.used.indexOf(key)===i)&&
    t.used.every(g=>['action_move','action_attack','skill','tool'].includes(g));
}
module.exports={init,begin,reason,terminal,spend,quote,view,valid,cost,token};
