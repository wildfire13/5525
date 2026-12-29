'use strict';
// Only repeat ordinary freight and free travel after the tutorial use these boards.
const layouts=[
  {name:'石切りの狭路',walls:[15,35],trap:25,cache:14},
  {name:'石切りの狭路',walls:[25,45],trap:15,cache:34},
  {name:'分岐の広場',walls:[26],trap:35,cache:14},
  {name:'分岐の広場',walls:[16],trap:5,cache:34}
];
function select(s,j){
  const q=s.activeQuest;
  if(!s.playerProfile?.created||s.tutorial?.active||j.returning||j.banditAmbush||s.dispatch?.parties.length>1)return null;
  if(q&&(s.completed<2||!/^\w+-\w+-\d+-\d+$/.test(q.id)||q.scenario))return null;
  return 2*j.stage+(s.sequence%2);
}
function patrol(index,count){
  return (index%2?['guard','scout','mage','archer']:['guard','archer','mage','scout']).slice(0,count);
}
function install(b,index){
  const terrain=layouts[index];
  b.field={index,...terrain,looted:false};
  const foes=b.units.filter(u=>u.side==='enemy');
  const starts=[27,18,38,7];
  foes.forEach((u,i)=>{u.pos=starts[i];u.roadRole=i===0?'block':u.job==='job_archer'?'kite':'support';});
  b.deploymentHint=terrain.name+'・'+(1+index%2)+' ｜ 荷担ぎが右端へ到達、または敵全滅で勝利。岩は通行不可。';
}
const wall=(b,pos)=>b.field?.walls.includes(pos)===true;
function hazard(b,u,pos){
  if(!b.field)return null;
  if(pos===b.field.cache&&!b.field.looted)return {pickup:true,to:pos,heal:Math.min(12,u.max-u.hp)};
  if(pos!==b.field.trap)return null;
  const dest=pos+(u.side==='ally'?-1:1);
  const blocked=wall(b,dest)||b.units.some(t=>t.id!==u.id&&t.hp>0&&t.pos===dest);
  return {trap:true,collision:blocked,to:blocked?pos:dest,loss:Math.min(u.hp,blocked?12:6)};
}
function land(b,u,log){
  const effect=hazard(b,u,u.pos);
  if(!effect)return;
  if(effect.pickup){
    b.field.looted=true;u.hp+=effect.heal;
    log(b,u.name+'が薬草を拾った。HP＋'+effect.heal);
  }else{
    u.hp-=effect.loss;u.pos=effect.to;
    log(b,u.name+'：跳ね罠'+(effect.collision?'・衝突':'')+' HP−'+effect.loss);
  }
}
function cancel(b,u,why,log){
  if(!b.field||!b.hardThreat?.active||u.id!==b.hardThreat.caster)return;
  b.hardThreat.active=false;b.hardThreat.resolved='interrupted';
  log(b,why+'で毒の詠唱を阻止。');
}
function role(b,a,foes,steps,legal,range,make){
  if(!b.field||a.side!=='enemy')return null;
  const porter=foes.find(u=>u.job==='job_porter');
  if(!porter)return null;
  const legalSteps=[...steps.keys()].filter(p=>p!==b.field.trap);
  if(a.roadRole==='block'){
    if(legal(b,a,'action_attack',porter.id))return make('action_attack',porter.id);
    const goal={pos:porter.pos+1};
    const best=legalSteps.sort((p,q)=>range({pos:p},goal)-range({pos:q},goal))[0];
    if(best!==undefined&&range({pos:best},goal)<range(a,goal))return make('action_move',best);
  }
  if(a.roadRole==='kite'){
    const distance=p=>Math.min(...foes.map(u=>range({pos:p},u)));
    const best=legalSteps.sort((p,q)=>distance(q)-distance(p))[0];
    if(distance(a.pos)<2&&best!==undefined&&distance(best)>1)return make('action_move',best);
  }
  return null;
}
function chain(a,t){return a.focus&&a.focus.target===t.id?a.focus.count:0;}
function focus(b,a,kind,t,skill){
  if(!b.field||a.side!=='ally')return;
  const target=b.units.find(u=>u.id===t&&u.side==='enemy');
  if(target&&(kind==='action_attack'||kind==='action_skill'&&['skill_ambush','skill_snipe','skill_knockback','skill_retreat_slash','skill_pincer','skill_spear_throw'].includes(skill))){
    a.focus={target:t,count:Math.min(2,chain(a,target)+1)};
  }else delete a.focus;
}
// Session-only. Never accept a rollback payload from the client or a save.
const moves=new WeakMap();
function remember(b,snapshot){
  if(!snapshot||b.result||b.recentEnemies.length||b.actions!==snapshot.actions+1&&!(b.apVersion&&b.actions===snapshot.actions&&b.actor===snapshot.actor&&b.apTurn?.used.includes('action_move')))return;
  const next=b.units.find(u=>u.id===b.actor);
  if(next?.side!=='ally'||b.units.some(u=>u.hp!==snapshot.units.find(t=>t.id===u.id)?.hp))return;
  moves.set(b,{snapshot,actor:b.actor,actions:b.actions});
}
function canUndo(b){
  const m=moves.get(b);
  return !!m&&!b.result&&m.actor===b.actor&&m.actions===b.actions;
}
function undo(b){
  if(!canUndo(b))return false;
  const m=moves.get(b);moves.delete(b);
  for(const k of Object.keys(b))delete b[k];
  Object.assign(b,m.snapshot);return true;
}
function clear(b){moves.delete(b);}
function valid(b){
  const f=b.field,x=layouts[f?.index];
  return !!x&&Number.isInteger(f.index)&&x.trap===f.trap&&x.cache===f.cache&&x.name===f.name&&typeof f.looted==='boolean'&&
    Array.isArray(f.walls)&&JSON.stringify(f.walls)===JSON.stringify(x.walls)&&b.units.every(u=>!wall(b,u.pos)&&
      (!u.focus||[1,2].includes(u.focus.count)&&b.units.some(t=>t.id===u.focus.target&&t.side!==u.side)));
}
module.exports={select,patrol,install,wall,hazard,land,cancel,role,chain,focus,remember,canUndo,undo,clear,valid};
