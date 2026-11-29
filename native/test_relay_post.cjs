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
assert.deepEqual(C.destinations(s).map(t=>t.id).sort(),['north','west']);assert.deepEqual(C.board(s),[]);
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
