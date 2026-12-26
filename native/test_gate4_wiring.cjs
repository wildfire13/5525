'use strict';
const assert = require('node:assert/strict');
const { spawn } = require('node:child_process');
const readline = require('node:readline');
const path = require('node:path');
const C = require('./campaign.js');
const Clock = require('./party-clock.cjs');
const Packing = require('./packing-context.cjs');

function makeFreshCampaign() {
  const s = C.create({ returningPlayer: false });
  assert.equal(C.createPlayer(s, { race: 'human', sex: 'female', job: 'job_porter', name: 'ナギ' }), true);
  assert.equal(C.tutorialAction(s, 'intro_done'), true);
  return s;
}

function findReserve(s, predicate = () => true) {
  const active = new Set(s.selected);
  for (const p of s.dispatch?.parties || []) if (Array.isArray(p.selected)) for (const id of p.selected) active.add(id);
  return Object.keys(s.characters).find(id => !active.has(id) && s.characters[id].hp > 0 && !s.characters[id].buried && predicate(id, s.characters[id]));
}

function testAspirationAndOldSaveCompat() {
  // Old save without any Gate 4 fields validates cleanly and stays unpolluted on tickWorld.
  const old = makeFreshCampaign();
  delete old.workshop;
  delete old.reserveTraining;
  delete old.trainingSeq;
  delete old.trainingDoneTokens;
  delete old.bonds;
  delete old.clearRecords;
  delete old.qualitySCount;
  assert.equal(C.validate(old).ok, true);
  const tickRes = C.tickWorld(old, 1);
  assert.equal(typeof tickRes, 'number');
  assert.equal(old.workshop, undefined);
  assert.equal(old.reserveTraining, undefined);
  assert.equal(old.trainingDoneTokens, undefined);
  assert.equal(C.validate(old).ok, true);
  const v = C.view(old);
  assert.deepEqual(v.workshop, { active: null, completed: [], seq: 0 });
  assert.deepEqual(v.reserveTraining, {});
  assert.deepEqual(v.clearRecords, []);
  assert.equal(v.aspiration, null);

  // chooseAspiration applies once only and persists through serialize/deserialize.
  const s = makeFreshCampaign();
  const r1 = C.chooseAspiration(s, 'trust');
  assert.equal(r1.ok, true);
  assert.equal(r1.applied, 'trust');
  assert.equal(C.townCreditOf(s, 'astaris'), 1);
  assert.equal(s.playerProfile.aspiration, 'trust');
  const r2 = C.chooseAspiration(s, 'steady');
  assert.equal(r2.ok, false);
  const reloaded = C.deserialize(C.serialize(s));
  assert.equal(reloaded.playerProfile.aspiration, 'trust');
  assert.equal(C.townCreditOf(reloaded, 'astaris'), 1);
  console.log('PASS testAspirationAndOldSaveCompat');
}

function testTrainingBusyHoldAndIdempotency() {
  const s = makeFreshCampaign();
  s.gold = 500;
  const reserveId = findReserve(s);
  assert.ok(reserveId, 'reserve member required');
  const goldBefore = s.gold;

  // Start & cancel refunds cost.
  const t0 = C.startTraining(s, { memberId: reserveId, stat: 'str' });
  assert.equal(t0.ok, true);
  assert.equal(s.gold, goldBefore - t0.training.cost);
  // Busy reserve cannot be newly hired into active squad.
  assert.equal(C.select(s, [...s.selected, reserveId]), false);
  const memberView = C.view(s).roster.find(m => m.id === reserveId);
  assert.equal(memberView.busy.busy, true);
  assert.equal(memberView.busy.kind, 'training');

  const cancel = C.cancelTraining(s, reserveId);
  assert.equal(cancel.ok, true);
  assert.equal(cancel.refunded, t0.training.cost);
  assert.equal(s.gold, goldBefore);
  assert.equal(s.reserveTraining[reserveId], undefined);

  // Restart training and resolve across tickWorld; trained lives outside allocations/earnedPoints.
  const baseStr = C.stats(s.characters[reserveId]).str;
  const allocBefore = { ...s.characters[reserveId].allocations };
  const t1 = C.startTraining(s, { memberId: reserveId, stat: 'str' });
  assert.equal(t1.ok, true);
  const remaining = t1.training.finishAt - s.worldTime;
  C.tickWorld(s, remaining);
  assert.equal(s.reserveTraining[reserveId], undefined);
  assert.equal(s.characters[reserveId].trained.str, 1);
  assert.deepEqual(s.characters[reserveId].allocations, allocBefore);
  assert.equal(C.stats(s.characters[reserveId]).str, baseStr + 1);
  assert.equal(C.validate(s).ok, true);

  // Round-trip save & further ticks never double-apply trained bonus.
  const reloaded = C.deserialize(C.serialize(s));
  C.tickWorld(reloaded, 10);
  assert.equal(reloaded.characters[reserveId].trained.str, 1);
  assert.equal(C.validate(reloaded).ok, true);

  // If an active member somehow becomes busy, depart is blocked.
  const activeId = s.selected[0];
  s.reserveTraining = {
    [activeId]: { token: 'hold-test', memberId: activeId, stat: 'agi', startedAt: s.worldTime, finishAt: s.worldTime + 4, cost: 40, delta: 1 },
  };
  assert.equal(C.depart(s, 'east'), false);
  console.log('PASS testTrainingBusyHoldAndIdempotency');
}

function testWorkshopTickOrderAndClaim() {
  assert.deepEqual(Clock.TICK_ORDER, ['train', 'craft', 'delivery']);
  const stages = [];
  Clock.runTickOrder({}, {
    onTrain: () => stages.push('train'),
    onCraft: () => stages.push('craft'),
    onDelivery: () => stages.push('delivery'),
  });
  assert.deepEqual(stages, ['train', 'craft', 'delivery']);

  const s = makeFreshCampaign();
  s.gold = 500;
  s.warehouse = { ...(s.warehouse || {}), 'north-silver': 1 };
  const assistantId = findReserve(s);
  assert.ok(assistantId);
  const before = C.serialize(s);
  const preview = C.workshopPreview(s, { recipeId: 'armor-silver-1', assistantId, targetId: s.selected[0] });
  assert.equal(preview.ok, true);
  assert.equal(preview.canStart, true);
  assert.ok(preview.comparison && preview.comparison.ok);
  // Zero side effects from preview.
  assert.equal(C.serialize(s), before);

  const started = C.startCraft(s, { recipeId: 'armor-silver-1', assistantId });
  assert.equal(started.ok, true);
  assert.equal(s.warehouse['north-silver'], undefined);
  assert.equal(C.validate(s).ok, true);

  // Advance to finish craft and confirm deterministic resolution.
  const wait = started.craft.finishAt - s.worldTime;
  C.tickWorld(s, wait);
  assert.equal(s.workshop.active, null);
  assert.equal(s.workshop.completed.length, 1);
  assert.equal(s.workshop.completed[0].claimed, false);
  assert.equal(C.validate(s).ok, true);

  const claim = C.claimCraft(s, started.craft.id);
  assert.equal(claim.ok, true);
  assert.equal(claim.autoAssigned, false);
  assert.ok(Array.isArray(claim.returnCandidates) && claim.returnCandidates.length >= 2);
  assert.equal(s.warehouse['armor-silver-1'], 1);
  // Double-claim rejected.
  const claimAgain = C.claimCraft(s, started.craft.id);
  assert.equal(claimAgain.ok, false);
  assert.equal(s.warehouse['armor-silver-1'], 1);
  console.log('PASS testWorkshopTickOrderAndClaim');
}

function testDeliverStockAndBondsAndClearRecord() {
  const s = makeFreshCampaign();
  s.warehouse = { ...(s.warehouse || {}), bandage: 2 };
  const rpBefore = s.partyRP || 0;
  const bad = C.deliverStock(s, { town: 'south', itemId: 'bandage', count: 1 });
  assert.equal(bad.ok, false);
  const ok = C.deliverStock(s, { town: 'astaris', itemId: 'bandage', count: 1 });
  assert.equal(ok.ok, true);
  assert.equal(ok.creditGain, 1);
  assert.equal(C.townCreditOf(s, 'astaris'), 1);
  assert.equal(s.partyRP || 0, rpBefore);
  assert.equal(s.warehouse.bandage, 1);

  // Bonds dedupe by eventId.
  const a = s.selected[0];
  const b = findReserve(s);
  const b1 = C.recordBondEvent(s, { idA: a, idB: b, eventId: 'ev-1', label: '同じ荷物を守った' });
  assert.equal(b1.ok, true);
  assert.equal(b1.added, true);
  const b2 = C.recordBondEvent(s, { idA: b, idB: a, eventId: 'ev-1', label: '同じ荷物を守った' });
  assert.equal(b2.ok, true);
  assert.equal(b2.added, false);
  assert.equal(C.validate(s).ok, true);

  // Endgame summary & clearRecord MUST derive strictly from real saved state (worldlineInheritance stays HOLD).
  const forgedPending = C.endgameSummary(s, { finalBattleWon: true, finalDelivery: null });
  assert.equal(forgedPending.phase, 'in_progress', 'synthetic caller flags must be ignored');
  assert.equal(forgedPending.worldlineInheritance, 'HOLD');
  const rejected = C.commitClearRecord(s, { recordId: 'clear-forged', summary: { phase: 'cleared' } });
  assert.equal(rejected.ok, false);
  assert.equal(rejected.reason, 'final_delivery_incomplete');
  assert.equal((s.clearRecords || []).length, 0);

  // With real validated climax flags, endgameSummary is cleared and clearRecord uses fixed finalDeliveryId (idempotent).
  s.bridgeDefenseCompleted = true;
  s.northRescueCompleted = true;
  s.outpostReconCompleted = true;
  s.signalCompleted = true;
  s.finalBattleWon = true;
  s.completed = 1;
  s.finalDeliveryCompleted = true;
  s.finalDeliveryId = 'astaris-east-0-0:7';
  s.finalDeliveryResult = { id: 'astaris-east-0-0:7', quest: 'astaris-east-0-0', name: '東便', outcome: 'success', quality: 'S', hours: 8, deadline: 10, worldTime: s.worldTime };
  const cleared = C.endgameSummary(s);
  assert.equal(cleared.phase, 'cleared');
  assert.equal(cleared.finalDeliveryId, 'astaris-east-0-0:7');
  assert.equal(cleared.clearRecordId, 'clear:astaris-east-0-0:7');
  assert.equal(cleared.continueWorld, true);
  assert.equal(cleared.worldlineInheritance, 'HOLD');
  const goldBefore = s.gold;
  const cr1 = C.commitClearRecord(s, { recordId: 'ignored-clock-id' });
  assert.equal(cr1.ok, true);
  assert.equal(cr1.added, true);
  assert.equal(s.clearRecords[0].recordId, 'clear:astaris-east-0-0:7');
  s.worldTime += 12;
  const cr2 = C.commitClearRecord(s, { recordId: 'another-ignored-id' });
  assert.equal(cr2.ok, true);
  assert.equal(cr2.added, false);
  assert.equal(s.clearRecords.length, 1);
  assert.equal(s.gold, goldBefore);
  assert.equal(C.validate(s).ok, true);
  console.log('PASS testDeliverStockAndBondsAndClearRecord');
}

function testInnTalkPairAndPackingContext() {
  const s = makeFreshCampaign();
  const second = 'character_teo';
  assert.equal(C.desk.run(s, 'split', C.desk.view(s).key, second), true);
  // Both idle in astaris -> available on both desk.view and campaign.view.dispatch.
  const dv = C.desk.view(s);
  const cv = C.view(s);
  assert.equal(dv.innTalkPair.available, true);
  assert.equal(cv.dispatch.innTalkPair.available, true);
  assert.equal(dv.innTalkPair.town, 'astaris');

  // Different town -> unavailable.
  s.dispatch.parties[1].location = 'east';
  assert.equal(C.desk.view(s).innTalkPair.available, false);
  assert.equal(C.view(s).dispatch.innTalkPair.available, false);

  // Same town but paused by encounter -> unavailable.
  s.dispatch.parties[1].location = 'astaris';
  s.dispatch.encounter = { id: 'party-1' };
  assert.equal(C.desk.view(s).innTalkPair.available, false);
  assert.equal(C.view(s).dispatch.innTalkPair.available, false);
  delete s.dispatch.encounter;

  // Packing context contribution-based MVP + legacy fallback.
  const legacyMvp = Packing.highlights({
    result: 'ok',
    units: [
      { id: 'u1', side: 'ally', job: 'job_warrior', hp: 50, max: 100 },
      { id: 'u2', side: 'ally', job: 'job_archer', hp: 90, max: 100 },
    ],
  });
  assert.equal(legacyMvp.id, 'u2');
  assert.equal(legacyMvp.reason, '残りHPの割合が味方で最高');

  const contribMvp = Packing.highlights({
    result: 'ok',
    units: [
      { id: 'u1', side: 'ally', job: 'job_warrior', hp: 40, max: 100, damageDealt: 10, guardCount: 2 },
      { id: 'u2', side: 'ally', job: 'job_archer', hp: 100, max: 100, damageDealt: 30 },
    ],
  });
  assert.equal(contribMvp.id, 'u1');
  assert.match(contribMvp.reason, /護衛/);

  // Packing context handDown read-only projection.
  const base = makeFreshCampaign();
  const owner = base.selected[0];
  const receiver = base.selected[0];
  base.characters[owner].inventory.potion = 2;
  const serializedBefore = C.serialize(base);
  const proj = Packing.project(
    {
      state: base,
      owner,
      id: 'potion',
      target: receiver,
      count: 1,
      slot: null,
      offer: null,
      deposit: true,
      replacementItem: { targetId: owner, slot: 'armor', itemId: 'armor-silver-1' },
    },
    {
      I: require('./character-inventory.js'),
      S: require('./equipment-slots.js'),
      move: () => true,
      stats: C.stats,
      loads: st => Object.fromEntries(st.selected.map(id => [id, { own: { total: 0 }, total: 0 }])),
      forecast: () => ({}),
    }
  );
  assert.ok(proj.handDown);
  assert.ok(proj.handDown.after.def > proj.handDown.before.def);
  assert.equal(C.serialize(base), serializedBefore);
  console.log('PASS testInnTalkPairAndPackingContext');
}

async function testBridgeRoundTrip() {
  const child = spawn(process.execPath, [path.join(__dirname, 'bridge.cjs')], {
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, NATIVE5525_USER_DATA_DIR: '' },
  });
  const rl = readline.createInterface({ input: child.stdout });
  const pending = [];
  rl.on('line', line => {
    const fn = pending.shift();
    if (fn) fn(JSON.parse(line));
  });
  const send = obj => new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error('bridge timeout: ' + JSON.stringify(obj))), 10000);
    pending.push(msg => { clearTimeout(timer); resolve(msg); });
    child.stdin.write(JSON.stringify(obj) + '\n');
  });
  try {
    const startRes = await send({ op: 'campaign_start', returningPlayer: false });
    assert.equal(startRes.ok, true);
    const created = await send({ op: 'campaign', action: 'createPlayer', args: [{ race: 'human', sex: 'female', job: 'job_porter', name: 'ナギ' }] });
    assert.equal(created.ok, true);
    const asp = await send({ op: 'campaign', action: 'chooseAspiration', args: ['steady'] });
    assert.equal(asp.ok, true);
    assert.equal(asp.aspiration.applied, 'steady');
    assert.equal(asp.campaign.aspiration, 'steady');

    const road = await send({ op: 'campaign', action: 'roadChoiceEvent', args: [{ weather: 'fog' }] });
    assert.equal(road.ok, true);
    assert.equal(road.roadChoiceEvent.choices.length, 2);

    const post = await send({ op: 'campaign', action: 'postDeliveryChoice', args: [{ result: { outcome: 'success', quality: 'S', gold: 100, rp: 2 }, detourOffer: 'd1', detourExtraHours: 3 }] });
    assert.equal(post.ok, true);
    assert.equal(post.postDeliveryChoice.ok, false, 'synthetic postDeliveryChoice result must not override missing s.result');

    const summary = await send({ op: 'campaign', action: 'endgameSummary', args: [{ finalBattleWon: true, finalDelivery: { outcome: 'success', quality: 'S' } }] });
    assert.equal(summary.ok, true);
    assert.equal(summary.endgameSummary.phase, 'in_progress', 'synthetic endgameSummary flags must be ignored');
    assert.equal(summary.endgameSummary.worldlineInheritance, 'HOLD');

    const rec = await send({ op: 'campaign', action: 'commitClearRecord', args: [{ recordId: 'bridge-clear-1', summary: { phase: 'cleared' } }] });
    assert.equal(rec.ok, false);
    assert.equal(rec.clearRecord.reason, 'final_delivery_incomplete');
    assert.equal(rec.campaign.clearRecords.length, 0);

    const logCmp = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    assert.equal(logCmp.ok, true);
    assert.equal(logCmp.logisticsComparison.targetGear.id, 'armor-silver-1');
    assert.equal(logCmp.logisticsComparison.options.find(o => o.id === 'directBuy').price, 190);

    const preview = await send({ op: 'campaign', action: 'workshopPreview', args: [{ recipeId: 'armor-silver-1', assistantId: 'character_teo' }] });
    assert.equal(preview.ok, true);
    assert.equal(preview.workshopPreview.ok, true);
    console.log('PASS testBridgeRoundTrip');
  } finally {
    rl.close();
    child.kill();
  }
}

(async () => {
  testAspirationAndOldSaveCompat();
  testTrainingBusyHoldAndIdempotency();
  testWorkshopTickOrderAndClaim();
  testDeliverStockAndBondsAndClearRecord();
  testInnTalkPairAndPackingContext();
  await testBridgeRoundTrip();
  console.log('ALL GATE 4A WIRING CHECKS PASSED');
})().catch(err => {
  console.error(err);
  process.exit(1);
});
