'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign');
const relay='relay_post',porter='character_yuno',owner='character_mirei',armor='cloth-lowerBody';
function party(town){
  const s=C.create();
  s.completed=1;s.location=town;s.characters[porter].accessory2='empty-accessory2';
  return s;
}
const fresh=C.create();
assert(!C.view(fresh).locations.some(t=>t.id===relay));
for(const [from,to] of [['west','north'],['north','west']]){
  const s=party(from);
  for(const overloaded of [false,true]){
    const detour=party(from);
    if(overloaded)detour.characters[owner].inventory[armor]=2;
    const leg=overloaded?8:4;
    assert.equal(C.view(detour).relayTravel.hours,leg);
    assert(C.depart(detour,relay));assert.equal(detour.worldTime,leg);
    assert(C.depart(detour,to));assert.equal(detour.worldTime,2*leg);
  }
  assert(C.destinations(s).some(t=>t.id===relay));
  assert(C.accept(s,C.board(s).find(q=>q.to===to).id,porter));
  const before=C.serialize(s);
  assert(!C.depart(s,relay));assert.equal(C.serialize(s),before);
  assert(C.depart(s,to));assert(C.travel(s,'short',()=>.25));assert.equal(s.phase,'deployment');
}
let s=party('west');
assert.equal(C.view(s).relayTravel.directHours,6);
assert(C.buyInventory(s,owner,armor,C.purchaseQuote(s,armor,owner,2).token,2));
assert.equal(C.view(s).relayTravel.directHours,10);assert(C.depart(s,relay));assert.equal(s.worldTime,8);
s=C.deserialize(C.serialize(s));
assert.deepEqual(C.destinations(s).map(t=>t.id).sort(),['north','west']);assert.deepEqual(C.board(s).map(q=>q.id),['relay-waymarks']);
assert(C.warehouseAction(s,owner,armor,'deposit',2,C.inventoryToken(s)));
assert(!C.view(s).travelTiming.overloaded);assert.equal(s.warehouse[armor],2);
assert(!C.relayAid(s));
const light=C.deserialize(C.serialize(s));
const member=s.characters[owner],cap=C.stats(member),hurt=s.characters.character_merina,ko=s.characters.character_rio;
member.hp=1;member.mp=0;hurt.hp--;hurt.mp--;ko.hp=0;ko.rescueUntil=s.worldTime+12;
const gold=s.gold,deadline=ko.rescueUntil;
s.gold=14;assert(!C.relayAid(s));s.gold=gold;
assert(C.relayAid(s));assert.equal(s.gold,gold-15);assert.equal(s.worldTime,10);
assert.equal(member.hp,Math.min(61,cap.max));assert.equal(member.mp,2);
assert.equal(hurt.hp,C.stats(hurt).max);assert.equal(hurt.mp,C.stats(hurt).maxMp);
assert.equal(ko.hp,0);assert.equal(ko.rescueUntil,deadline);
assert(C.view(s).travelTiming.overloaded); // The downed scout's equipment must still be carried.
s=light;assert(C.depart(s,'north'));assert.equal(s.worldTime,12);
assert(C.depart(s,relay));assert(C.depart(s,'west'));assert.equal(s.worldTime,20);
s.location='astaris';assert(C.warehouseAction(s,owner,armor,'withdraw',2,C.inventoryToken(s)));
assert(!C.relayAid(s));console.log('Relay travel, contracts, warehouse, aid, deadlines and return passed.');

for(const method of ['guide','walk']){
  const s=party('west');
  assert(!C.inspectWaymarks(s,method));
  assert(C.depart(s,relay));
  for(const id of s.selected)delete s.characters[id].inventory.potion;
  const offer=()=>C.view(s).board[0];
  assert(!offer().methods.find(m=>m.id==='guide').available);
  const without=C.serialize(s);
  assert(!C.inspectWaymarks(s,'guide'));
  assert(!C.inspectWaymarks(s,'unknown'));
  assert(!C.accept(s,offer().id,porter));
  assert.equal(C.serialize(s),without);
  s.characters[owner].inventory.potion=1;
  const time=s.worldTime,hours=s.hours,gold=s.gold,rp=s.partyRP||0;
  assert(C.inspectWaymarks(s,method));
  const spent=method==='guide'?1:4;
  assert.equal(s.worldTime-time,spent);assert.equal(s.hours-hours,spent);
  assert.equal(s.characters[owner].inventory.potion||0,Number(method==='walk'));
  assert.equal(s.gold-gold,80);assert.equal(s.partyRP-rp,30);
  assert.equal(s.battle,null);assert.equal(s.journey,null);
  const reload=C.deserialize(C.serialize(s));
  assert(!C.inspectWaymarks(reload,'walk'));assert(C.acknowledge(reload));
  assert(!C.acknowledge(reload));assert.deepEqual(C.board(reload).map(q=>q.id),['relay-parcels']);
  assert(!C.inspectWaymarks(reload,'guide'));assert.equal(reload.gold,s.gold);
  assert.equal(reload.partyRP,s.partyRP);assert.equal(reload.worldTime,s.worldTime);
}
console.log('Waymarks: both costs, eligibility, no-battle settlement, reload and duplicate requests passed.');

const manifestId='west-relay-manifest';
for(const [start,method,qualifies] of [[8,'guide',true],[8,'walk',false],[9,'guide',true],[10,'guide',false],[6,'walk',true],[7,'walk',false],[23,'guide',false],[32,'guide',true],[0,'walk',true]]){
  let s=party(relay);
  s.hours=s.worldTime=start;
  s.characters[owner].inventory.potion=1;
  const choice=C.view(s).board[0].methods.find(m=>m.id===method);
  assert.equal(choice.makesCourier,qualifies);
  assert(C.inspectWaymarks(s,method));
  assert.match(C.view(s).result.workDetail,method==='guide'?/道守と近道.*ポーション1個消費/:/尾根を巡回.*消費品なし/);
  const old=C.deserialize(C.serialize(s));delete old.relayManifestAt;
  assert(C.acknowledge(old));assert(C.depart(old,'west'));assert(!C.checkRelayManifest(old));
  s=C.deserialize(C.serialize(s));assert(C.acknowledge(s));
  assert(!C.checkRelayManifest(s));assert(C.depart(s,'west'));
  const due=Math.floor(start/24)*24+10;
  const available=qualifies&&s.worldTime>=due;
  assert.equal(C.view(s).board.some(q=>q.id===manifestId),available);
  const gold=s.gold,time=s.worldTime,rp=s.partyRP;
  assert.equal(C.checkRelayManifest(s),available);
  if(available){
    assert.equal(s.gold,gold+25);assert.equal(s.worldTime,time+1);assert.equal(s.partyRP,rp);
    s=C.deserialize(C.serialize(s));assert(!C.checkRelayManifest(s));assert(C.acknowledge(s));
    assert(!C.board(s).some(q=>q.id===manifestId));assert(!C.checkRelayManifest(s));
  }else{
    assert.equal(s.gold,gold);assert.equal(s.worldTime,time);assert(C.depart(s,relay));
  }
}
console.log('Courier cutoff, day rollover, optional work, old receipts and one-time payout passed.');

// Each parcel uses the same linked inventory slot until the final handoff.
for(const first of ['west','north']){
  let s=party('west');assert(C.depart(s,relay));assert(C.inspectWaymarks(s,'walk'));assert(C.acknowledge(s));
  const start=s.worldTime, cash=s.gold, rp=s.partyRP, other=first==='west'?'north':'west';
  assert(C.accept(s,'relay-parcels',porter));assert(!C.completeQuest(s));assert.equal(s.activeQuest.weight,9);
  assert(C.depart(s,first));assert.equal(s.worldTime-start,8);assert(C.completeQuest(s));
  assert.equal(s.gold,cash);assert.equal(s.partyRP,rp);assert.equal(s.activeQuest.weight,first==='west'?1:8);
  assert.deepEqual(C.view(s).activeQuest.deliveryStops,[other]);
  s=C.deserialize(C.serialize(s));assert(!C.completeQuest(s));
  const before=C.serialize(s);assert(!C.depart(s,'astaris'));assert.equal(C.serialize(s),before);
  assert(C.depart(s,relay));assert(!C.depart(s,first));assert(C.depart(s,other));
  assert(C.completeQuest(s));assert.equal(s.worldTime-start,first==='west'?16:24);
  assert.equal(s.result.gold,first==='west'?160:200);assert.equal(s.gold-cash,s.result.gold-10);assert.equal(s.partyRP-rp,60);assert.equal(s.result.outcome,'success');
  s=C.deserialize(C.serialize(s));assert(!C.completeQuest(s));assert(C.acknowledge(s));
  assert(C.depart(s,relay));assert(!C.board(s).some(q=>q.id==='relay-parcels'));
}
console.log('Two-stop delivery: both orders, cargo, clocks, reload and single settlement passed.');

for(const first of ['north','west']){
  let s=party('west');assert(C.depart(s,relay));assert(C.inspectWaymarks(s,'walk'));assert(C.acknowledge(s));
  const offer=C.view(s).board.find(q=>q.id==='relay-parcels');assert(C.accept(s,offer.id,porter));
  assert(C.depart(s,first));assert(C.depart(s,relay));assert(C.depart(s,first));assert(C.completeQuest(s));
  const other=s.activeQuest.to, invalid=JSON.parse(C.serialize(s));
  invalid.state.activeQuest.weight=9;assert.throws(()=>C.deserialize(invalid));
  assert(C.depart(s,relay));assert(C.depart(s,other));assert(C.completeQuest(s));
  assert.equal(s.result.outcome,'late');assert.equal(s.result.gold,offer.orderQuotes[first].late);
}
console.log('Late handoffs in either order match posted rates; inconsistent partial cargo rejected.');
