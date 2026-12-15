'use strict';
const assert=require('node:assert/strict');
const B=require('./campaign-battle.js'), C=require('./campaign.js');
const {items}=require('./character-inventory.js');
const counters=items.filter(i=>i.effect);
function encounter(){
  const s=B.create({ally:['porter','scout'],enemy:['mage','guard'],deployment:true});
  const [porter,scout,mage,guard]=s.units;
  porter.pos=24;scout.pos=23;mage.pos=26;guard.pos=38;
  porter.next=1;scout.next=2;mage.next=3;guard.next=70;
  s.commandGauge=0;s.roadCaster=mage.id;
  s.itemInventories=Object.fromEntries([porter,scout].map(u=>[u.id,Object.fromEntries(items.map(i=>[i.id,1]))]));
  assert(B.begin(s));assert.equal(s.actor,porter.id);
  return {s,porter,mage};
}
// The same saved encounter must forecast the damage applied immediately below the hit threshold.
for(const [difficulty,weather,night,evasion,blind,hawk,percent] of [
  ['normal','clear',false,false,false,false,95],['normal','clear',false,false,true,false,70],
  ['hard','clear',false,false,false,false,85],['hard','storm',true,false,false,false,67],
  ['hard','storm',true,true,false,false,57],['hard','fog',false,false,false,true,95],
]){
  const s=B.create({ally:['guard','porter'],enemy:['mage','guard'],deployment:true});
  Object.assign(s,{difficulty,weather,night});
  const [actor,,target]=s.units;
  s.units.forEach((u,i)=>{u.pos=[24,23,25,37][i];u.next=1+20*i;});
  if(evasion)target.effects=['skill_evasion'];
  if(blind)actor.blindTurns=2;
  if(hawk)actor.hawkTurns=2;
  assert(B.begin(s));
  const chance=B.attackAccuracy(s,actor,target);
  assert.equal(chance.percent,percent);
  assert.deepEqual(B.attackPreview(s,actor,target).accuracy,chance);
  const [preview]=B.damagePreview(s,actor,'action_attack',target.id);
  assert(preview.hpLoss>0);
  for(const hit of [true,false]){
    const copy=structuredClone(s);
    let draws=0;
    assert(B.act(copy,'action_attack',target.id,()=>{draws++;return (percent-(hit?0.01:0))/100;}));
    assert.equal(draws,1);
    assert.equal(target.hp-copy.units[2].hp,hit?preview.hpLoss:0);
  }
}
for(const item of counters){
  const {s,porter,mage}=encounter(),target=item.effect==='hawk'?porter:mage;
  const before=structuredClone(s),p=B.tacticalPreview(s,porter,item.battleKind,target.id);
  assert.deepEqual(s,before);assert.equal(p.effect,item.effect);assert.equal(p.hitPercent,100);
  assert(B.act(s,item.battleKind,target.id));assert.equal(s.itemInventories[porter.id][item.id],0);
  if(item.effect==='stun'){assert(p.castBreak);assert.equal(s.hardThreat.resolved,'interrupted');}
  if(item.effect==='delay'){assert.equal(p.targetNext,before.units.find(u=>u.id===mage.id).next+8);assert.equal(mage.next,p.targetNext);}
  if(item.effect==='slow'){assert.equal(mage.next,p.targetNext);assert.equal(mage.slowTurns,3);}
  if(item.effect==='blind')assert.equal(B.attackAccuracy(s,mage,porter).percent,75);
  if(item.effect==='hawk')assert.equal(porter.hawkTurns,2);
}
for(const kind of Object.keys(B.orders)){
  const {s,porter}=encounter();assert.equal(B.legal(s,kind,null),false);s.commandGauge=3;
  const before=[s.actor,s.actions,porter.next];assert(B.act(s,kind,null));assert.deepEqual([s.actor,s.actions,porter.next],before);
  assert(!B.act(s,kind,null));assert.equal(s.commandGauge,-1);assert.equal(B.effectPreview(s,porter,kind,null).length,0);
}
const c=C.create();c.location='south';
for(const item of counters){
  const uid=c.selected.find(id=>c.characters[id].id==='character_yuno');
  assert(C.shop(c).some(row=>row.id===item.id));assert(C.buyItem(c,item.id,1,uid,C.inventoryToken(c)));
  assert(!C.inventoryQuote(c,uid,item.id,'use',uid).ok);
}
assert.deepEqual(C.deserialize(C.serialize(c)),c);
// A potion cures the recipient even at full HP. Carry the result through a save and a real road leg.
for(const fullHp of [false,true]){
  const state=C.create(),owner='character_yuno',id=fullHp?'character_mirei':owner;
  state.location='south';
  const patient=state.characters[id],max=C.stats(patient).max;
  patient.hp=fullHp?max:30;patient.roadPoison=true;
  assert(C.buyItem(state,'potion',1,owner,C.inventoryToken(state)));
  const stock=state.characters[owner].inventory.potion;
  assert(C.useItem(state,'potion',id,owner,C.inventoryToken(state)));
  assert.equal(state.characters[owner].inventory.potion||0,stock-1);
  assert.equal(patient.hp,fullHp?max:Math.min(85,max));
  assert.equal(patient.roadPoison,undefined);
  const loaded=C.deserialize(C.serialize(state)),hp=loaded.characters[id].hp;
  assert(C.depart(loaded,'astaris'));assert(C.travel(loaded,'short',()=>0));
  assert.equal(loaded.characters[id].hp,hp);
  assert(!loaded.battle.units.find(u=>u.id===id).roadPoison);
}
console.log('PASS five purchased counters, preview parity, cast interruption, initiative delay, blindness, hawk eye and three zero-turn orders');


// Normal travel quotes and applies the same party-dependent crossing.
for (const [dest, event] of [['east','marker'],['south','ford'],['west','timber']]){
  const state=C.create();
  const offer=C.view(state).departurePassages[dest];
  assert(C.depart(state,dest));
  const passage=C.view(state).roadPassage;
  assert.deepEqual(passage,offer);
  assert.equal(passage.id,event);
  assert(passage.guide);
  const loaded=C.deserialize(C.serialize(state));
  const start=loaded.worldTime;
  assert(C.travel(loaded,event,()=>0.5));
  assert.equal(loaded.worldTime-start,passage.hours);
  assert.equal(loaded.journey.route,'safe');
  assert(C.validate(loaded).ok);
}
{
  const state=C.create();
  state.selected=['character_yuno'];
  assert(C.depart(state,'east'));
  assert.equal(C.view(state).roadPassage.guide,null);
  const before=C.serialize(state);
  assert.equal(C.travel(state,'marker'),false);
  assert.equal(C.serialize(state),before);
  assert(C.travel(state,'safe',()=>0.5));
}
