'use strict';
// The shooting route checks the result of landing its shots before ignition.
Math.random=()=>0.25;
const assert=require('node:assert/strict');
const C=require('./campaign'),B=require('./campaign-battle');
const id='outpost-beacon', outpost='bridge_outpost';
const starts=C.create();
starts.completed=3;starts.bridgeDefenseCompleted=true;starts.location='east';starts.gold=600;
for(const archer of ['character_rio','character_shion'])assert(C.buyGear(starts,archer,'bow-wood','rightHand'));
starts.location=outpost;
const offered=s=>C.board(s).some(q=>q.id===id);
for(const [recon,rescue] of [[false,false],[true,false],[false,true],[true,true]]){
  if(recon)starts.outpostReconCompleted=true;else delete starts.outpostReconCompleted;
  if(rescue)starts.northRescueCompleted=true;else delete starts.northRescueCompleted;
  assert.equal(offered(starts),recon&&rescue);
}
const entrance=C.serialize(starts);
if(process.argv[2]==='--entry')require('node:fs').writeFileSync(process.argv[3],entrance,{flag:'wx'});
const resume=s=>C.deserialize(C.serialize(s));
const deploy=[['character_rio',24],['character_shion',34],['character_mirei',14]];
for(const mode of ['cancel','retreat','battle-retreat','shot','rope','wait']){
  let s=C.deserialize(entrance);
  assert(C.accept(s,id));s=resume(s);
  if(mode==='cancel'){
    assert(C.retreat(s));assert(offered(resume(s)));continue;
  }
  assert(C.depart(s,'south'));assert(C.travel(s,'short',()=>.25));s=resume(s);
  let b=s.battle;
  assert.equal(b.beacon.rope,49);
  const flank=[['character_merina',14],['character_shion',44],['character_mirei',24]];
  for(const [member,cell] of mode==='rope'?flank:deploy)assert(C.deployment_assign(s,member,cell));
  assert(!C.deployment_assign(s,'character_rio',45));
  if(mode!=='retreat')assert(C.begin(s));
  if(mode.endsWith('retreat')){
    assert(C.retreat(s));assert.equal(s.result.gold,0);assert(C.acknowledge(s));assert(offered(resume(s)));continue;
  }
  let target=b.units.find(u=>u.id===b.beacon.targetId),resumed=false;
  const initialHp=target.hp,plan=[];
  const runnerSteps=[35,46,48],supportSteps=[16,18,28];
  while(!b.result&&plan.length<60){
    const a=b.units.find(u=>u.id===b.actor);let kind='action_defend',dest=null;
    if(mode==='rope'&&a.id==='character_shion'){
      if(B.legal(b,'action_cut_rope',null))kind='action_cut_rope';
      else {kind='action_move';dest=runnerSteps.shift();}
    }else if(mode==='rope'&&a.id==='character_merina'&&supportSteps.length){
      kind='action_move';dest=supportSteps.shift();
    }else if(mode==='shot'&&['character_shion','character_rio'].includes(a.id)){
      if(B.legal(b,'action_attack',target.id)){kind='action_attack';dest=target.id;}
      else if(B.legal(b,'action_skill',target.id)){kind='action_skill';dest=target.id;}
      else {kind='action_move';dest=35;}
    }
    plan.push({actor:a.id,kind,target:dest});
    assert(C.act(s,kind,dest));
    if(!b.result&&b.beacon.turns===2&&!resumed){s=resume(s);b=s.battle;target=b.units.find(u=>u.id===b.beacon.targetId);resumed=true;}
    const validation=C.validate(s);assert(validation.ok,validation.error);
  }
  const expected={rope:'rope_cut',shot:'signal_stopped',wait:'signal_lit'}[mode];
  assert.equal(b.resultKind,expected);assert.equal(b.beacon.cut,mode==='rope');
  if(mode==='rope')assert.equal(target.hp,initialHp);
  if(mode==='wait')assert.equal(b.beacon.turns,3);else assert(b.beacon.turns<3);
  if(process.argv[2]==='--entry'&&process.argv[4]==='--with-plans')require('node:fs').writeFileSync(require('node:path').join(require('node:path').dirname(process.argv[3]),mode+'.json'),JSON.stringify(plan));
  s=resume(s);assert(C.finishBattle(s));const won=mode!=='wait';
  assert.equal(s.result.gold,won?300:0);assert.equal(s.result.rp??0,won?120:0);
  s=resume(s);const {gold,partyRP}=s;assert(!C.finishBattle(s));assert(C.acknowledge(s));
  assert.equal(s.gold,gold);assert.equal(s.partyRP,partyRP);assert.equal(offered(s),!won);
  console.log(mode,expected,plan.length+' player actions',b.beacon.turns+' signal turns',target.hp+' HP left');
}
