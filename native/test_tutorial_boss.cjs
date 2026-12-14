'use strict';
// Reproduce the same hit/miss sequence on every run of this standalone route test.
let combatSeed = 1;
Math.random = () => ((combatSeed = (Math.imul(combatSeed, 1664525) + 1013904223) >>> 0) / 4294967296);
const assert = require('node:assert/strict');
const C = require('./campaign.js');
const B = require('./campaign-battle.js');

function secondLeg(solo) {
  const s = C.create({returningPlayer:false});
  for (const job of ['job_warrior', 'job_scout', 'job_mage']) {
    assert.equal(C.createPlayer(s, {job, skipTutorial:true}), false);
  }
  assert(C.createPlayer(s, {race:'human', sex:'female', job:'job_porter', name:'ナギ'}));
  const porter = s.playerProfile.memberId;
  assert.deepEqual(s.selected, [porter]);
  assert.deepEqual(C.view(s).battleSelected, [porter]);
  assert.equal(C.createPlayer(s, {job:'job_porter'}), false);
  if (!solo) assert(C.select(s, [porter, 'character_mirei', 'character_rio', 'character_merina', 'character_shion']));
  assert(C.tutorialAction(s, 'intro_done'));
  const offer=C.view(s).board.find(q=>q.id==='astaris-east-0-0');
  assert.deepEqual(offer.packingHintFor,[porter]);
  const quote=offer.openingByPorter[porter];
  assert.equal(quote.firstArrival,s.worldTime+4);
  assert.equal(quote.delivery,s.worldTime+offer.hoursByPorter[porter]);
  assert(C.view(s).board.filter(q=>q.id!==offer.id).every(q=>!q.packingHintFor));
  assert(C.accept(s, offer.id, porter));
  // This isolated trial gives the new porter a Wt 1 bandage.
  assert.equal(s.characters[porter].inventory.bandage, 1);
  assert.deepEqual(C.view(s).packingLoads[porter], {total:22, limit:14});
  assert(C.depart(s, 'east'));
  assert.equal(C.view(s).packingLoads, undefined);
  let seed = 1;
  const draw = () => ((seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0) / 4294967296);
  if(!solo)checkScoutOpening(s);
  assert(C.travel(s, 'safe', draw));
  assert.equal(s.battle.banditChiefId, undefined);
  assert.deepEqual(s.battle.units.filter(u => u.side === 'enemy').map(u => u.name), ['切り込みの斥候']);
  const retreat = C.deserialize(C.serialize(s));
  assert(C.retreat(retreat));
  assert(C.acknowledge(retreat));
  assert.equal(retreat.location,'astaris');
  assert.equal(retreat.activeQuest,null);
  assert(C.accept(retreat,C.board(retreat).find(q=>q.to==='east').id,porter));
  assert(C.begin(s));
  if (solo) {
    for (const cell of [24, 26, 28, 29]) assert(C.act(s, 'action_move', cell));
    assert.equal(s.battle.resultKind, 'breakthrough');
  } else {
    playWithEscorts(s);
  }
  assert(C.finishBattle(s));
  assert(C.tutorialAction(s,'camp_seen'));
  assert.equal(C.deserialize(C.serialize(s)).tutorial.campShown,true);
  assert(C.rest(s));
  assert(C.onward(s));
  return s;
}

function checkScoutOpening(road) {
  const pass = C.deserialize(C.serialize(road));
  assert(C.travel(pass, 'short', () => 0));
  for (const guarded of [true, false]) {
    const s = C.deserialize(C.serialize(pass));
    if (!guarded) assert(C.deploy(s, 'character_mirei', 14));
    const b = s.battle;
    const scout = b.units.find(u => u.id === 'enemy-scout');
    const porter = b.units.find(u => u.id === s.playerProfile.memberId);
    assert.equal(scout.pos, 26);
    assert.equal(B.ambush(b, scout, porter)?.destination, guarded ? undefined : 23);
    assert(C.begin(s));
    for (const id of ['character_shion', 'character_merina', 'character_rio']) {
      assert.equal(b.actor, id);
      assert(C.act(s, 'action_defend', null));
    }
    assert.equal(scout.pos, guarded ? 25 : 23);
    assert.equal(scout.mp, scout.maxMp - 1);
    assert(b.log.includes('切り込みの斥候の奇襲 → ' + (guarded ? 'ミレイ' : porter.name)));
  }
}

function playWithEscorts(s) {
  const b = s.battle;
  for (let turn = 0; turn < 200 && !b.result; turn++) {
    const actor = b.units.find(u => u.id === b.actor);
    let {kind, target} = B.chooseAction(b, actor);
    if (actor.job === 'job_porter') {
      const cells = [...B.paths(b, actor, B.moveReach(actor)).keys()]
        .filter(p => p % 10 > actor.pos % 10 && B.legal(b, 'action_move', p));
      cells.sort((a, b) => b % 10 - a % 10);
      kind = cells.length ? 'action_move' : 'action_defend';
      target = cells[0] ?? null;
    } else if (b.banditChiefId && B.legal(b, 'action_attack', b.banditChiefId)) {
      kind = 'action_attack';
      target = b.banditChiefId;
    }
    assert(C.act(s, kind, target));
  }
  assert(b.result);
}

const returning = C.create({returningPlayer:true});
assert(C.createPlayer(returning, {race:'elf', sex:'male', job:'job_scout', skipTutorial:true}));
assert.deepEqual(C.deserialize(C.serialize(returning)).selected, [returning.playerProfile.memberId]);

const solo = secondLeg(true);
for (const route of ['safe', 'short']) {
  const s = C.deserialize(C.serialize(solo));
  assert(C.tutorialAction(s, 'skip'));
  const forecast = C.view(s).banditRoutes[route];
  assert(C.travel(s, route, () => 0));
  if (route === 'safe') {
    assert.equal(s.phase, 'arrival');
    assert.equal(s.battle, null);
    assert(C.arrive(s));
    assert(C.completeQuest(s));
    assert.equal(s.result.hours, forecast.hours);
    assert.equal(s.result.gold, forecast.reward);
    const saved=C.serialize(s);
    const hint=C.view(C.deserialize(saved)).nextRescue;
    assert.equal(hint.burden,6);
    assert.equal(hint.transport[0].carrying,hint.transport[0].weight+6);
    assert(C.view(s).result.crewLine);
    assert.equal(C.serialize(s),saved);
    assert(C.acknowledge(s));
    const eastBoard = C.board(C.deserialize(C.serialize(s))).filter(q => /^east-.*-[0-9]+-[0-9]+$/.test(q.id));
    assert.deepEqual(Object.fromEntries(eastBoard.map(q => [q.to, [q.weight, q.deadline, q.reward]])), {
      north:[5,10,150], astaris:[3,6,120], south:[5,10,150],
    });
    const later = {...s, boardRound:2};
    assert.deepEqual(C.board(later), C.board({...later, firstBandageDelivered:undefined}));
    continue;
  }
  assert(C.deploy(s, s.playerProfile.memberId, 44));
  const loaded = C.deserialize(C.serialize(s));
  assert(C.begin(loaded));
  const b = loaded.battle;
  assert.equal(B.canBreakThrough(b), false);
  for (const cell of [46, 48, 49]) {
    if (b.result) break;
    assert(C.act(loaded, 'action_move', cell));
  }
  // Misses can let the porter reach the back row alive; the chief still blocks escape.
  for (let turn=0;turn<60&&!b.result;turn++) {
    assert.equal(B.canBreakThrough(b), false);
    assert(C.act(loaded, 'action_defend'));
  }
  assert.equal(b.resultKind, 'defeat');
  assert(b.units.find(u => u.id === b.banditChiefId).hp > 0);
  assert(C.finishBattle(loaded));
  assert.equal(loaded.result.outcome, 'failed');
  assert.equal(loaded.result.firstDeath, true);
  assert.equal(C.acknowledge(loaded), false);
  assert.equal(loaded.characters[loaded.playerProfile.memberId].hp, 0);
  assert(C.validate(loaded).ok, C.validate(loaded).error);
}

const party = secondLeg(false);
assert(C.travel(party, 'short', () => 0));
assert(C.deploy(party, party.playerProfile.memberId, 44));
assert(C.begin(party));
playWithEscorts(party);
assert(['breakthrough','annihilation'].includes(party.battle.resultKind));
assert.equal(party.battle.units.find(u => u.id === party.battle.banditChiefId).hp, 0);
assert.deepEqual(party.battle.units.filter(u => u.side === 'enemy').map(u => u.name), ['山賊の頭目ガンザ','見張りの弓手','切り込みの斥候']);
assert(C.finishBattle(C.deserialize(C.serialize(party))));

// Returning without accepting an intervening parcel keeps the hinted job next.
assert(C.finishBattle(party));
assert(C.arrive(party));
assert(C.completeQuest(party));
assert(C.view(party).nextRescue);
assert(C.acknowledge(party));
assert(C.view(party).roster.every(u=>!u.practicePoints));
assert(C.depart(party,'astaris'));
assert(C.travel(party,'safe',()=>0.25));
assert(C.begin(party));
playWithEscorts(party);
assert(C.finishBattle(party));
assert(C.onward(party));
assert(C.travel(party,'safe',()=>0.25));
assert(C.arrive(party));
assert(C.acknowledge(party));
const back=C.deserialize(C.serialize(party));
assert.deepEqual(C.view(back).board.filter(q=>q.suggested).map(q=>q.id),['north-rescue']);
assert.equal(back.activeQuest,null);
const uid=back.playerProfile.memberId;
const offered=s=>C.view(s).roster.filter(u=>u.practicePoints).map(u=>[u.id,u.practicePoints]);
assert.deepEqual(offered(back),[[uid,3]]);
assert(!C.view(back).roster.some(m=>m.practiceAdvanced));
const saved=C.serialize(back),trained=C.deserialize(saved);
const packing=s=>C.view(s).board.find(q=>q.id==='north-rescue')?.packingHelp;
const offer=packing(back);
assert.equal(offer.owner,uid);
assert(C.view(back).roster.some(u=>u.name===offer.helper&&!back.selected.includes(u.id)&&u.hp>0));
assert.equal(C.serialize(back),saved);
const changed=C.deserialize(saved);
const oldHelp=packing(changed);
const helper=C.view(changed).roster.find(u=>u.name===oldHelp.helper);
assert(C.select(changed,[...changed.selected,helper.id]));
assert.notEqual(packing(changed)?.helper,oldHelp.helper);
assert(!C.answerPacking(changed,'store',oldHelp.token));
const ignored=C.deserialize(saved);
assert(C.accept(ignored,'north-rescue')&&C.depart(ignored,'north'));
assert(!C.answerPacking(ignored,'skip',C.inventoryToken(ignored)));
const skip=C.deserialize(saved);
assert(!C.answerPacking(skip,'store',offer.token)); // another session
assert(!C.answerPacking(skip,'other',packing(skip).token));
assert.equal(C.serialize(skip),saved);
assert(C.answerPacking(skip,'skip',packing(skip).token));
assert.equal(packing(C.deserialize(C.serialize(skip))),undefined);
assert.deepEqual(skip.characters,back.characters);
assert.deepEqual(skip.warehouse,back.warehouse);
const store=C.deserialize(saved),proposal=packing(store);
assert.deepEqual(proposal.beforeRoute, Object.fromEntries(Object.keys(proposal.beforeRoute).map(k=>[k,C.view(store).travelTiming[k]])));
assert(C.answerPacking(store,'store',proposal.token));
assert(!C.answerPacking(store,'store',proposal.token));
const packed=C.deserialize(C.serialize(store));
assert.equal(packing(packed),undefined);
assert.equal(packed.warehouse[proposal.item],(back.warehouse?.[proposal.item]||0)+1);
assert.deepEqual(C.view(packed).board.find(q=>q.id==='north-rescue').transport.find(u=>u.id===uid),proposal.after);
assert.equal(packed.gold,back.gold);
assert.equal(packed.worldTime,back.worldTime);
assert.deepEqual(offered(packed),[[uid,3]]);
assert(C.accept(packed,'north-rescue')&&C.depart(packed,'north'));
for(const route of ['short','safe']){
  const trip=C.deserialize(C.serialize(packed));
  const start=trip.worldTime;
  assert(C.travel(trip,route,()=>0.25));
  assert.equal(trip.worldTime-start,proposal.afterRoute[route]);
}
const token=C.allocationToken(trained,uid),delta={str:3,int:0,agi:0};
const hard=C.deserialize(saved);
hard.difficulty='hard';
assert.deepEqual(offered(hard),[]);
const later=C.deserialize(saved),member=later.characters[uid];
Object.assign(member,{level:2,xp:100,statPoints:2,skillPoints:1});
assert.deepEqual(offered(later),[[uid,1]]);
const point={str:0,int:0,agi:1};
assert(C.allocateBatch(later,uid,point,C.allocationToken(later,uid)));
assert.equal(later.openingPractice,undefined);
assert(C.allocateBatch(later,uid,{...point,int:1},C.allocationToken(later,uid),true));
assert.deepEqual(offered(C.deserialize(C.serialize(later))),[]);
const partial=C.deserialize(saved);
assert(C.allocateBatch(partial,uid,point,C.allocationToken(partial,uid),true));
assert.equal(C.deserialize(C.serialize(partial)).characters[uid].statPoints,2);
partial.characters[uid].statPoints++;
assert(!C.validate(partial).ok);
assert(!C.allocateBatch(trained,uid,delta,token));
assert(!C.allocateBatch(trained,uid,delta,C.allocationToken(back,uid),true));
assert(!C.allocateBatch(trained,uid,{...delta,str:4},token,true));
assert.equal(C.growthPreview(trained,uid,delta,token,'north-rescue').transport.limit,17);
assert.equal(C.serialize(trained),saved);
assert(C.allocateBatch(trained,uid,delta,token,true));
assert(!C.allocateBatch(trained,uid,delta,token,true));
const loaded=C.deserialize(C.serialize(trained));
assert.deepEqual(offered(loaded),[]);
assert.equal(loaded.characters[uid].allocations.str,3);
assert.equal(loaded.characters[uid].statPoints,0);
assert(!C.allocateBatch(loaded,uid,delta,C.allocationToken(loaded,uid),true));
// Put each road battle just before a level threshold and fix the hit rolls.
const previousRandom=Math.random;
Math.random=()=>0.25;
for(const [xp,level,points] of [[80,2,0],[180,3,1]]){
  const trained=C.deserialize(C.serialize(loaded));
  Object.assign(trained.characters[uid],{level:level-1,xp,skillPoints:level-2});
  assert(C.depart(trained,'east'));
  assert(C.travel(trained,'safe',()=>0.25));
  assert(C.deploy(trained,uid,44));
  assert(C.begin(trained),C.validate(trained).error);
  playWithEscorts(trained);
  assert(!trained.battle.failure,trained.battle.result);
  assert(C.finishBattle(trained));
  const hero=C.deserialize(C.serialize(trained)).characters[uid];
  assert.equal(hero.level,level);
  assert.deepEqual(C.view(trained).roster.filter(m=>m.practiceAdvanced).map(m=>m.id),[uid]);
  assert.equal(hero.statPoints,points);
  assert.equal(hero.skillPoints,level-1);
}
Math.random=previousRandom;
assert(C.accept(loaded,'north-rescue'));
assert(C.depart(loaded,'north'));
assert(C.travel(loaded,'short'));
assert(C.retreat(loaded));
assert(C.acknowledge(loaded));
assert.deepEqual(offered(C.deserialize(C.serialize(loaded))),[]);
assert(C.accept(back,'north-rescue'));
assert.deepEqual(offered(back),[]);
