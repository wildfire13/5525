'use strict';
const assert=require('node:assert/strict'),C=require('./campaign'),{handle}=require('./bridge.cjs');
const p='character_yuno',offer='astaris-east-0-0';
const s=C.create();assert(C.select(s,[p]));
s.characters[p].inventory={potion:2};
function compare(accepted,slot,id,count){
  const state=C.serialize(s),token=C.inventoryToken(s);
  const q=C.packingQuotes(s,p,offer,token);
  assert(q.withCargo);assert.equal(C.serialize(s),state);
  assert(q.rows.some(r=>r.id==='porter-bag'&&r.fixed&&!r.loadPreview));
  const row=C.packingQuotes(s,p,offer,token,{slot,id,count}).rows[0];
  if(count===1)assert.deepEqual(row,q.rows.find(r=>r.id===id));
  assert(row.loadPreview);
  if(slot)assert(C.inventoryAction(s,p,id,'depositEquipped',null,1,slot,token));
  else assert(C.warehouseAction(s,p,id,'deposit',count,token));
  assert.equal(C.packingQuotes(s,p,offer,token),null);
  const actual=structuredClone(s);
  if(!accepted)assert(C.accept(actual,offer,p));
  const v=C.view(actual),load=row.loadPreview.after;
  assert.equal(v.inventoryByCharacter[p].weight.total,load.sender.total);
  assert.equal(load.sender.spd,C.stats(actual.characters[p]).speed*(load.sender.overloaded?.5:1));
  assert.equal(load.hours,C.inventoryQuote(actual,p,'cloth-feet','depositEquipped',null,1,'feet',true,offer).loadPreview.before.hours);
}
assert.equal(C.packingQuotes(s,p,'unknown',C.inventoryToken(s)),null);
assert(handle({op:'campaign_load',data:C.serialize(s)}).ok);
const c=handle({op:'view'}).campaign;
assert(handle({op:'campaign',action:'packingQuotes',args:[p,offer,c.inventoryToken]}).packingQuotes.withCargo);
compare(false,'upperBody','armor-cloth',1);
compare(false,null,'potion',2);
assert(C.accept(s,offer,p));compare(true,'lowerBody','cloth-skirt',1);
console.log('PASS packing, token, confirmation and actuals');
{
  const party=require('./test-current-fixture.cjs')(),other='character_teo';
  assert(C.select(party,[p,other]));
  const available=()=>C.view(party).cargoCandidates;
  assert.deepEqual(available(),[p,other]);
  party.characters[p].hp=0;assert.deepEqual(available(),[other]);
  party.characters[other].hp=0;assert.deepEqual(available(),[]);
  assert(!C.accept(party,offer,p));
  party.characters[p].hp=1;assert.deepEqual(available(),[p]);
  assert(!party.activeQuest);assert(C.accept(party,offer,p));
  assert(!C.accept(party,offer,p));
}
{
  const team=C.create(),t='character_teo',e='character_erne',D=C.desk;
  assert(C.select(team,[p,e,t]));
  assert(D.run(team,'split',D.view(team).key,t));
  const {key,parties}=D.view(team),q=parties[0].offers[0];
  assert.equal(q.carrier,undefined);
  assert.deepEqual(q.candidates.map(c=>c.carrier),[p,e]);
  assert.equal(parties[1].offers[0].carrier,t);
  assert(!D.run(team,'accept',key,q.id));
  assert(!D.run(team,'accept',key,q.id,t));
  assert(D.run(team,'accept',key,q.id,e));
  assert.equal(team.activeQuest.cargoOwnerId,e);
  assert(!D.run(team,'accept',key,q.id,e));
  assert.deepEqual(D.view(team).parties[0].loads[e],q.candidates[1].load);
}
