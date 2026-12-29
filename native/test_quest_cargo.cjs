'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js');
let checks=0;const test=(label,fn)=>{fn();checks++;console.log('PASS '+label);};
const round=s=>assert.deepEqual(C.deserialize(C.serialize(s)),JSON.parse(JSON.stringify(s)));
const make=()=>{const s=require('./test-current-fixture.cjs')();C.select(s,["character_mirei","character_yuno","character_teo"]);return s;};
test('west crate injury and route costs survive reload and charge only on a successful choice',()=>{
 const guard='character_mirei',porter='character_yuno',s=C.create();
 s.characters[porter].accessory2='empty-accessory2';
 s.characters[guard].inventory.potion=3; // 17/16 Wt; using one returns the party to normal speed.
 assert(C.accept(s,'astaris-west-0-1',porter)&&C.depart(s,'west')&&C.travel(s,'short',()=>.25)&&C.begin(s));
 for(const u of s.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
 s.battle.result='勝利';s.battle.resultKind='annihilation';
 assert(C.finishBattle(s)&&C.onward(s));
 assert(!C.view(s).westPassWatch);
 const raw=C.serialize(s),choice=C.view(s).crateCrisis;
 assert.deepEqual(choice,C.view(C.deserialize(raw)).crateCrisis);
 assert.equal(C.serialize(s),raw);
 assert.equal(choice.short-choice.treat,2);
 assert.equal(s.journey.party.find(u=>u.id===guard).hp,choice.hp);
 const empty=C.deserialize(raw);delete empty.characters[guard].inventory.potion;
 const before=C.serialize(empty);
 assert(!C.travel(empty,'treat')&&C.serialize(empty)===before);
 assert(!C.travel(s,'treat',()=>NaN)&&C.serialize(s)===raw);
 for(const id of ['short','treat','safe']){
   const trip=C.deserialize(raw);
   assert(C.travel(trip,id,()=>.25));
   assert.equal(trip.activeQuest.crateChoice,id);
   assert.equal(trip.characters[guard].inventory.potion,id==='treat'?2:3);
   assert.equal(trip.characters[guard].hp,id==='treat'?choice.healed:choice.hp);
   assert.equal(trip.journey.hours+(trip.battle?1:0),choice[id]);
   assert.equal(trip.phase,id==='safe'?'arrival':'deployment');
   const resolved=C.deserialize(C.serialize(trip)),paid=C.serialize(resolved);
   assert(!C.travel(resolved,id)&&C.serialize(resolved)===paid);
 }
 const invalid=JSON.parse(raw);invalid.state.activeQuest.crateChoice='other';
 assert.throws(()=>C.deserialize(invalid),/街道選択/);
 const ordinary=C.deserialize(raw);ordinary.activeQuest.crateChoice='short';
 assert.equal(C.view(ordinary).crateCrisis,undefined);
});
test('west crate settles once, preserves supply records and distinguishes the deadline',()=>{
 const id='astaris-west-0-1',porter='character_yuno',guard='character_mirei';
 for(const hours of [10,11]){
  const s=make();s.characters[guard].inventory.potion=1;s.characters[guard].hp=1;
  assert(C.accept(s,id,porter));
  const initial=C.serialize(s);
  assert(!C.completeQuest(s));assert.equal(C.serialize(s),initial);
  assert(C.useItem(s,'potion',guard,guard,C.view(s).inventoryToken));
  s.location='west';s.activeQuest.elapsedHours=hours;
  const missing=structuredClone(s);delete missing.characters[porter].inventory[s.activeQuest.cargoItemId];
  assert(!C.completeQuest(missing));assert.equal(missing.completed,s.completed);
  if(hours===11)delete s.activeQuest.usedSupplies; // Simulate a journey saved before usage was recorded.
  const start=[s.gold,s.characters[guard].xp,s.partyRP||0];
  assert(C.completeQuest(s));
  assert.equal(s.result.outcome,hours===10?'success':'late');
  assert.deepEqual([s.gold-start[0],s.characters[guard].xp-start[1],s.partyRP-start[2]],hours===10?[0,150,100]:[0,97,60]);
  assert.match(s.result.workDetail,hours===10?/使用品：ポーション×1/:/使用品：未記録/);
  const loaded=C.deserialize(C.serialize(s)),saved=C.serialize(loaded);
  assert.equal(loaded.result.workDetail,s.result.workDetail);
  assert(!C.completeQuest(loaded));assert.equal(C.serialize(loaded),saved);
  assert(C.acknowledge(loaded));assert.equal(loaded.location,'west');assert(!C.completeQuest(loaded));
 }
});
test('west repair crate forecast follows the carrier, other members and actual departure',()=>{
 const porter='character_yuno',other='character_teo',guard='character_mirei';
 for(const overload of [false,true]){
  const state=make();
  for(const id of [porter,other])state.characters[id].accessory2='empty-accessory2';
  if(overload)state.characters[other].inventory.potion=30;
  const before=C.serialize(state),offer=C.view(state).board.find(q=>q.id==='astaris-west-0-1');
  const quote=offer.cratePackingByPorter[porter];
  assert.equal(C.serialize(state),before);
  assert.equal(quote.overloaded,overload);
  assert.equal(quote.short,overload?4:2);
  assert.equal(quote.safe,overload?8:4);
  assert(C.accept(state,offer.id,porter));
  const town=C.view(state);
  assert.deepEqual(town.cratePacking,quote);
  const routes=town.crateRoutes;
  assert.equal(routes.deadline,offer.deadline);
  for(const [key,move] of [['short',2*quote.short],['safe',quote.safe+quote.short]]){
    assert.deepEqual(routes[key],{travel:move,battle:2,arrival:move+2,encounter:true});
  }
  assert.equal(C.view(state).departureHours,offer.hoursByPorter[porter]);
  assert(C.select(state,[guard,other]));
  assert.equal(C.view(state).cratePacking,null);
  assert.equal(C.view(state).crateRoutes,undefined);
  assert(C.select(state,[guard,other,porter]));
  assert(C.depart(state,'west'));
  assert.equal(C.view(state).travelTiming.short,quote.short);
  assert.deepEqual(C.view(state).crateRoutes,routes);
 }
});
let s=make(),id=C.board(s)[0].id,before=C.serialize(s);
test('no owner does not accept or issue cargo',()=>assert(!C.accept(s,id)&&C.serialize(s)===before));
test('non porter and reserve owners rejected atomically',()=>{assert(!C.accept(s,id,"character_mirei"));C.select(s,["character_mirei","character_yuno"]);before=C.serialize(s);assert(!C.accept(s,id,"character_teo")&&C.serialize(s)===before);C.select(s,["character_mirei","character_yuno","character_teo"]);});
test('selected owner receives one linked cargo',()=>{assert(C.accept(s,id,"character_yuno"));assert.equal(s.characters["character_yuno"].inventory[s.activeQuest.cargoItemId],1);assert.equal(s.activeQuest.cargoOwnerId,"character_yuno");round(s);});
const cargo=s.activeQuest.cargoItemId;
test('cargo has personal inventory entry',()=>{const entry=C.view(s).inventoryByCharacter["character_yuno"].entries.find(e=>e.id===cargo);assert.equal(entry.name,'荷物');assert.equal(entry.kind,'quest');});
test('second acceptance cannot duplicate cargo',()=>{before=C.serialize(s);assert(!C.accept(s,id,"character_teo")&&C.serialize(s)===before);});
test('use discard sell and non porter transfer forbidden',()=>{for(const action of ['use','discard','equip'])assert(!C.inventoryQuote(s,"character_yuno",cargo,action,"character_mirei").ok);for(const location of ["east","south"]){const quote=C.saleQuote({...s,location},"character_yuno",cargo);assert(!quote.ok);assert.equal(quote.reason,"売却できないアイテムです");}assert(!C.inventoryQuote(s,"character_yuno",cargo,'transfer',"character_mirei").ok);});
test('porter transfer moves exact item and current owner atomically',()=>{const q=C.inventoryQuote(s,"character_yuno",cargo,'transfer',"character_teo");assert(q.ok);assert(C.inventoryAction(s,"character_yuno",cargo,'transfer',"character_teo",1,null,q.token));assert(!Object.hasOwn(s.characters["character_yuno"].inventory,cargo));assert.equal(s.characters["character_teo"].inventory[cargo],1);assert.equal(s.activeQuest.cargoOwnerId,"character_teo");round(s);});
test('stale transfer cannot duplicate item',()=>{assert(!C.inventoryAction(s,"character_yuno",cargo,'transfer',"character_teo",1,null,'stale'));});
test('reserve retains cargo and cannot remotely transfer',()=>{assert(C.select(s,["character_mirei","character_yuno"]));assert.equal(s.characters["character_teo"].inventory[cargo],1);assert(!C.view(s).cargoAboard);assert(!C.inventoryQuote(s,"character_teo",cargo,'transfer',"character_yuno").ok);round(s);});
test('corrupt duplicate missing or non porter cargo saves rejected',()=>{for(const mutate of [x=>x.characters["character_yuno"].inventory[cargo]=1,x=>delete x.characters["character_teo"].inventory[cargo],x=>{delete x.characters["character_teo"].inventory[cargo];x.characters["character_mirei"].inventory[cargo]=1;x.activeQuest.cargoOwnerId='guard';}]){const bad=JSON.parse(C.serialize(s));mutate(bad.state);assert.throws(()=>C.deserialize(bad));}});
test('arrival with reserve cargo enters town with quest pending',()=>{assert(C.depart(s,'east'));s.journey.stage=2;s.journey.phase='delivery';s.phase='arrival';const cash=s.gold;assert(C.arrive(s));assert.equal(s.phase,'town');assert.equal(s.location,'east');assert.equal(s.gold,cash);assert(s.activeQuest);before=C.serialize(s);assert(!C.completeQuest(s)&&C.serialize(s)===before);round(s);});
s=make();C.accept(s,C.board(s)[0].id,"character_yuno");const delivered=s.activeQuest.cargoItemId;C.depart(s,'east');s.journey.stage=2;s.journey.phase='delivery';s.journey.hours=4;s.phase='arrival';const gold=s.gold;
test('delivery button consumes actual cargo and records handover',()=>{assert(C.arrive(s));assert.equal(s.gold,gold);assert.equal(s.characters["character_yuno"].inventory[delivered],1);assert(C.completeQuest(s));assert.equal(s.gold,gold+180);assert(!Object.hasOwn(s.characters["character_yuno"].inventory,delivered));assert(s.history.some(line=>line.includes('「荷物」を渡しました')));assert.equal(s.activeQuest,null);round(s);});
test('second completion cannot pay twice',()=>{before=C.serialize(s);assert(!C.completeQuest(s)&&C.serialize(s)===before);});
test('porter KO restores preaccept inventory and allows fresh acceptance',()=>{
 s=make();const original=JSON.parse(C.serialize(s)).state;
 assert(C.accept(s,C.board(s)[0].id,"character_yuno"));
 const failedCargo=s.activeQuest.cargoItemId;
 const q=C.inventoryQuote(s,"character_yuno",failedCargo,'transfer',"character_teo");
 assert(C.inventoryAction(s,"character_yuno",failedCargo,'transfer',"character_teo",1,null,q.token));
 assert(C.select(s,["character_teo"]));
 let seed=5525;const rng=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
 assert(C.depart(s,'east')&&C.travel(s,'short',rng)&&C.begin(s));
 for(let turn=0;turn<300&&!s.battle.result;turn++)assert(C.act(s,'action_defend'));
 assert(s.battle.result);assert(C.finishBattle(s));assert.equal(s.result.outcome,'failed');
 Object.assign(original.characters.character_teo,{hp:0,rescueExclusive:true,rescueUntil:s.worldTime+24});
 assert.deepEqual(s.characters,original.characters);assert.equal(s.activeQuest,null);
 assert(Object.values(s.characters).every(c=>!Object.keys(c.inventory).some(id=>id.startsWith('quest-cargo:'))));
 round(s);assert(C.acknowledge(s));
 assert(!C.accept(s,C.board(s)[0].id,"character_teo"));assert(C.inn(s));
 assert(C.accept(s,C.board(s)[0].id,"character_teo"));
 assert.equal(s.characters["character_teo"].inventory[s.activeQuest.cargoItemId],1);
 assert(Object.values(s.characters).flatMap(c=>Object.keys(c.inventory)).filter(id=>id.startsWith('quest-cargo:')).length===1);
 round(s);
});
test('retreat after moving cargo to reserve removes all issued cargo',()=>{
 s=make();assert(C.accept(s,C.board(s)[0].id,"character_yuno"));const issued=s.activeQuest.cargoItemId;
 assert(C.select(s,["character_mirei","character_teo"])&&C.depart(s,'east')&&C.travel(s,'short',()=>.5)&&C.begin(s));
 assert(C.retreat(s));assert.equal(s.result.outcome,'failed');assert(!s.characters["character_yuno"].inventory[issued]);
 round(s);assert(C.acknowledge(s)&&C.accept(s,C.board(s)[0].id,"character_yuno"));
 assert.equal(s.characters["character_yuno"].inventory[s.activeQuest.cargoItemId],1);round(s);
});
test('repeat west crate warns only on second approach and keeps the edge watch on reload',()=>{
 const s=C.create(),p='character_yuno';
 s.boardRound=8;
 assert(C.accept(s,'astaris-west-8-1',p)&&C.depart(s,'west'));
 assert(!C.view(s).westPassWatch);
 assert(C.travel(s,'short',()=>.25)&&C.begin(s));
 for(const u of s.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
 s.battle.result='勝利';s.battle.resultKind='annihilation';
 assert(C.finishBattle(s)&&C.onward(s)&&C.view(s).westPassWatch);
 const river=C.deserialize(C.serialize(s));
 assert(C.travel(river,'safe',()=>.25));
 assert(!river.battle?.deploymentHint?.includes('見張り'));
 assert(C.travel(s,'short',()=>.25));
 assert.match(s.battle.deploymentHint,/下端の列6/);
 assert(s.battle.units.some(u=>u.side==='enemy'&&u.pos===46));
 assert(!s.battle.units.some(u=>u.pos===36));
 assert(C.deploy(s,p,44));round(s);
 assert(C.begin(s));round(s);
});
console.log(JSON.stringify({passed:true,checks,arrivalFixtures:'controlled stage-2 boundary; not a full battle playthrough'}));
