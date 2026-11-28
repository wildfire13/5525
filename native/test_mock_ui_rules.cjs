'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js');
const make=()=>require('./test-current-fixture.cjs')();
const clone=x=>JSON.parse(JSON.stringify(x));
let checks=0;
const test=(name,fn)=>{fn();checks++;console.log('PASS '+name);};
const round=s=>{assert.equal(C.validate(s).ok,true,C.validate(s).error);return C.deserialize(C.serialize(s));};
function win(s){assert(C.begin(s));for(const u of s.battle.units.filter(u=>u.side==='enemy'))u.hp=0;s.battle.actor=null;s.battle.result='test victory';assert(C.finishBattle(s));}
test('travel considers everyone selected, and recalculates when excess weight is removed',()=>{
  const s=make(),timing=()=>C.view(s).travelTiming;
  const ids=['character_rio','character_shion'];
  for(const id of ids){
    const bag=C.view(s).inventoryByCharacter[id];
    assert.equal(bag.weight.total,bag.weightLimit);
  }
  assert.deepEqual(timing(),{short:2,safe:4,overloaded:false,remaining:6});
  for(const id of ids){
    s.characters[id].inventory.potion=(s.characters[id].inventory.potion||0)+1;
    assert.deepEqual(timing(),{short:4,safe:8,overloaded:true,remaining:10});
  }
  assert(C.depart(s,'east'));assert(C.travel(s,'safe',()=>.5));win(s);
  assert.equal(s.hours,9);assert.equal(C.view(s).returnHours,9);
  assert.equal(C.forecast(s,'turnBack').hours,18);
  const returning=round(s);assert(C.turnBack(returning,()=>.5));win(returning);
  assert.equal(returning.journey.hours,18);
  for(const id of ids)if(--s.characters[id].inventory.potion===0)delete s.characters[id].inventory.potion;
  assert.equal(C.view(s).returnHours,5);assert.equal(timing().remaining,3);
  assert(C.rest(s));assert.equal(s.hours,11);assert.equal(timing().remaining,3);
  assert(C.onward(s));assert(C.travel(s,'short',()=>.5));win(s);
  assert.equal(s.hours,14);assert.equal(timing().remaining,0);
});
test('cargo picker projects the selected carrier without issuing the cargo',()=>{
  const s=make(),porters=C.view(s).roster.filter(c=>c.job==='job_porter').slice(0,2).map(c=>c.id);
  assert.equal(porters.length,2);
  assert(C.select(s,porters));
  const [light,heavy]=porters;
  s.characters[heavy].inventory.potion=3;
  const before=C.serialize(s),q=C.view(s).board.find(offer=>offer.to==='east'&&!offer.scenario);
  assert.deepEqual([q.hoursByPorter[light],q.hoursByPorter[heavy]],[6,10]);
  for(const id of porters){
    const accepted=clone(s);assert(C.accept(accepted,q.id,id));
    assert.equal(q.hoursByPorter[id],C.view(accepted).travelTiming.remaining);
    assert(!Object.hasOwn(accepted.activeQuest,'hoursByPorter'));
  }
  assert.equal(C.serialize(s),before);
});
test('deployment retreat quote agrees with the board after a deadline passes',()=>{
  const s=make(),q=C.view(s).board.find(offer=>offer.eventId==='kiln');
  assert(!Object.hasOwn(q,'hoursByPorter'));
  s.worldTime=q.deadlineAt-1;
  assert(C.accept(s,q.id,'character_yuno'));
  assert(C.depart(s,q.to));assert(C.travel(s,'short',()=>.5));
  const quote=C.view(s).deploymentRetreat,now=s.worldTime;
  assert.deepEqual(quote,{town:'astaris',canReaccept:false});
  assert(C.retreat(s));assert(C.acknowledge(s));
  assert.equal(s.location,quote.town);assert.equal(s.worldTime,now);
  assert(!C.board(s).some(offer=>offer.id===q.id));
});
test('first delivery: ten hours without rest, preferred deadline missed, cargo accepted',()=>{
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{job:'job_porter',race:'human',sex:'female'}));
  const offer=C.view(s).board.find(q=>q.to==='east');
  assert.equal(offer.hoursByPorter[s.playerProfile.memberId],10);
  assert(C.accept(s,offer.id,s.playerProfile.memberId));
  assert(C.depart(s,'east'));const f=C.forecast(s,'short');
  assert.deepEqual([f.hours,f.travelRemaining,f.deadline,f.over,f.reward],[10,10,6,4,117]);
  for(const remaining of [6,1]){
    assert(C.travel(s,'short',()=>.5));assert.equal(C.view(s).travelTiming.remaining,remaining);
    win(s);if(s.phase==='camp')assert(C.onward(s));
  }
  assert(C.arrive(s));assert.equal(s.activeQuest.elapsedHours,10);
  assert.equal(C.view(s).travelTiming.remaining,0);
  assert(C.completeQuest(s));assert.equal(s.result.gold,117);assert.equal(s.result.rp,60);
  assert.equal(C.view(s).result.preferredMet,false);
});
test('tutorial second river forecast omits only a battle that will actually be skipped',()=>{
  const s=make();assert(C.depart(s,'east'));
  assert(C.travel(s,'short',()=>.5));win(s);assert(C.onward(s));
  s.tutorial={active:true};
  const f=C.forecast(s,'safe');assert.equal(f.travelRemaining,4);
  assert(C.travel(s,'safe',()=>.5));assert.equal(s.phase,'arrival');assert.equal(s.hours,f.hours);
});
function delivery(type,late=false){const s=make(),q=C.board(s).find(q=>q.rewardType===type&&!q.eventId);assert(q);assert(C.accept(s,q.id,"character_yuno"));s.location=q.to;s.activeQuest.elapsedHours=q.deadline+(late?1:0);return s;}
test('ordinary money pays RP only; exact deadline bonus and one settlement',()=>{let s=delivery('money'),before=clone(s);assert(C.completeQuest(s));assert.equal(s.partyRP,100);assert.equal(s.result.xp,0);for(const id of s.selected)assert.equal(s.characters[id].xp,before.characters[id].xp);const settled=C.serialize(s);assert(!C.completeQuest(s));assert.equal(C.serialize(s),settled);s=round(s);assert.equal(s.partyRP,100);});
test('late money pays base and base RP; bonus uses conserved total',()=>{const s=delivery('money',true);assert(C.completeQuest(s));assert.equal(s.result.gold,117);assert.equal(s.result.rp,60);const r=C.questRewards({reward:150,xp:100,rewardRevision:1});assert.equal(r.base,97);assert.equal(r.bonus,53);});
test('EXP pays each current member including sixth, not reserves or gold',()=>{let s=delivery('experience');const extra=Object.keys(s.characters).find(id=>!s.selected.includes(id));s.battleSelected=[...s.selected];s.selected.push(extra);const before=clone(s);assert(C.completeQuest(s));assert.equal(s.result.xp,150);assert.equal(s.result.gold,0);assert.equal(s.gold,before.gold);for(const id of Object.keys(s.characters))assert.equal(s.characters[id].xp,before.characters[id].xp+(s.selected.includes(id)?150:0));s=round(s);assert.equal(s.result.rp,100);});
test('late EXP pays 97 each plus 60 RP',()=>{const s=delivery('experience',true);assert(C.completeQuest(s));assert.equal(s.result.xp,97);assert.equal(s.result.rp,60);});
for(const route of ['short','safe'])test('return retraces '+route+' with real encounter and saved progress',()=>{let s=make();assert(C.accept(s,C.board(s)[0].id,"character_yuno"));assert(C.depart(s,'east'));assert(C.travel(s,route,()=>.5));win(s);s=round(s);const hours=s.hours,gold=s.gold,xp=s.characters["character_mirei"].xp;assert(C.canTurnBack(s));assert.equal(C.view(s).returnHours,route==='safe'?5:3);assert(C.turnBack(s,()=>.5));assert.equal(s.phase,'deployment');assert.equal(s.journey.destination,'astaris');assert.equal(s.journey.outboundDestination,'east');assert.equal(s.journey.route,route);assert.equal(s.hours,hours+(route==='safe'?4:2));s=round(s);const saved=C.serialize(s);assert(!C.turnBack(s));assert.equal(C.serialize(s),saved);win(s);assert.equal(s.phase,'arrival');assert(C.arrive(s));assert.equal(s.location,'astaris');assert.equal(s.gold,gold+8);assert.equal(s.characters["character_mirei"].xp,xp+20);assert(s.activeQuest);assert.equal(s.activeQuest.elapsedHours,route==='safe'?10:6);round(s);});
test('invalid turn-back and failed RNG are atomic, forecast is read-only',()=>{const s=make();let before=C.serialize(s);assert(!C.turnBack(s));assert.equal(C.serialize(s),before);C.depart(s,'east');C.travel(s,'short',()=>.5);win(s);before=C.serialize(s);assert(C.forecast(s,'turnBack'));assert.equal(C.serialize(s),before);assert(!C.turnBack(s,()=>NaN));assert.equal(C.serialize(s),before);});
test('return after resting retains extra time and can start after onward',()=>{const s=make();C.depart(s,'east');C.travel(s,'short',()=>.5);win(s);assert(C.rest(s));assert(C.onward(s));assert(C.turnBack(s,()=>.5));win(s);assert(C.arrive(s));assert.equal(s.result.hours,8);assert.equal(s.location,'astaris');round(s);});
test('invalid RP and return route saves are rejected',()=>{const s=make();s.partyRP=-1;assert(!C.validate(s).ok);s.partyRP=0;C.depart(s,'east');C.travel(s,'short',()=>.5);win(s);C.turnBack(s,()=>.5);s.journey.outboundDestination='missing';assert(!C.validate(s).ok);});
test('equipped transfer is atomic, removes equipment and adds recipient inventory once',()=>{const s=make(),id=s.characters["character_mirei"].weapon,q=C.inventoryQuote(s,"character_mirei",id,'transferEquipped',"character_yuno",1,'rightHand');assert(q.ok,q.reason);assert(C.inventoryAction(s,"character_mirei",id,'transferEquipped',"character_yuno",1,'rightHand',q.token));assert.equal(s.characters["character_mirei"].weapon,'empty-rightHand');assert.equal(s.characters["character_yuno"].inventory[id],1);assert(!s.characters["character_mirei"].inventory[id]);const before=C.serialize(s);assert(!C.inventoryAction(s,"character_mirei",id,'transferEquipped',"character_yuno",1,'rightHand',q.token));assert.equal(C.serialize(s),before);round(s);});
test('equipped transfer capacity failures preserve both members',()=>{const s=make(),id=s.characters["character_mirei"].weapon;s.characters["character_yuno"].inventory={potion:1,ether:1,'armor-cloth':1,'dagger-wood':1,'staff-wood':1,'bow-wood':1,'hammer-wood':1};assert.equal(C.view(s).inventoryByCharacter["character_yuno"].capacity.limit,7);let before=C.serialize(s),q=C.inventoryQuote(s,"character_mirei",id,'transferEquipped',"character_yuno",1,'rightHand');assert(!q.ok);assert(!C.inventoryAction(s,"character_mirei",id,'transferEquipped',"character_yuno",1,'rightHand',q.token));assert.equal(C.serialize(s),before);s.characters["character_yuno"].inventory={};s.characters["character_mirei"].inventory={potion:1,ether:1,'armor-cloth':1};before=C.serialize(s);q=C.inventoryQuote(s,"character_mirei",'pouch-belt-3','transferEquipped',"character_yuno",1,'accessory2');assert(!q.ok);assert(!C.inventoryAction(s,"character_mirei",'pouch-belt-3','transferEquipped',"character_yuno",1,'accessory2',q.token));assert.equal(C.serialize(s),before);});
console.log(JSON.stringify({passed:true,checks,battles:'controlled victory boundary; real encounter, deployment, settlement and serialization'}));
