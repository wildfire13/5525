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
for(const item of counters){
  const {s,porter,mage}=encounter(),target=item.effect==='hawk'?porter:mage;
  const before=structuredClone(s),p=B.tacticalPreview(s,porter,item.battleKind,target.id);
  assert.deepEqual(s,before);assert.equal(p.effect,item.effect);assert.equal(p.hitPercent,100);
  assert(B.act(s,item.battleKind,target.id));assert.equal(s.itemInventories[porter.id][item.id],0);
  if(item.effect==='stun'){assert(p.castBreak);assert.equal(s.hardThreat.resolved,'interrupted');}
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
console.log('PASS four purchased counters, preview parity, cast interruption, initiative delay, blindness, hawk eye and three zero-turn orders');

