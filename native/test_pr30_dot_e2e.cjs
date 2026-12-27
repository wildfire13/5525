'use strict';
// End-to-end Draft PR #30 Round-2 verification driving a single isolated save
// through real native/bridge.cjs stdio JSON requests.
//
// Initial setup fixtures (explicitly marked below) ONLY seed campaign unlock prerequisites
// (funds, unlocked dispatch permit, beacon prerequisites, or clean party roster).
// Material acquisition (astaris -> north -> buyNorthSilver -> north -> astaris -> deposit),
// crafting (startCraft -> real clock rest/advance -> claimCraft), crossing/re-crossing linkup,
// climax battle, final delivery lock, subsequent normal delivery, and clear-record locking
// ALL run through real bridge.cjs operations (NO direct mutation of location/warehouse/craft completion).
const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const readline = require('node:readline');
const { spawn } = require('node:child_process');
const B = require('./campaign-battle.js');

function startBridge(userDataDir) {
  const child = spawn(process.execPath, [path.join(__dirname, 'bridge.cjs')], {
    stdio: ['pipe', 'pipe', 'pipe'],
    env: { ...process.env, NATIVE5525_USER_DATA_DIR: userDataDir },
  });
  let stderr = '';
  child.stderr.on('data', chunk => { stderr += chunk.toString(); });
  const rl = readline.createInterface({ input: child.stdout });
  const queue = [];
  rl.on('line', line => {
    const resolve = queue.shift();
    if (resolve) resolve(JSON.parse(line));
  });
  const send = obj => new Promise((resolve, reject) => {
    const timer = setTimeout(() => reject(new Error(`bridge timeout on ${JSON.stringify(obj)}\nstderr:${stderr}`)), 15000);
    queue.push(msg => { clearTimeout(timer); resolve(msg); });
    child.stdin.write(JSON.stringify(obj) + '\n');
  });
  const close = () => { rl.close(); child.kill(); };
  return { send, close };
}

async function saveAndReload(bridge, savePath) {
  const saved = await bridge.send({ op: 'campaign_save' });
  assert.equal(saved.ok, true, 'campaign_save failed: ' + saved.error);
  fs.writeFileSync(savePath, JSON.stringify(saved.data), 'utf8');
  const loaded = await bridge.send({ op: 'campaign_load', data: JSON.parse(fs.readFileSync(savePath, 'utf8')) });
  assert.equal(loaded.ok, true, 'campaign_load failed: ' + loaded.error);
  return loaded;
}

// Helper driving real desk advance / road-short response until party-1 arrives at `dest`.
async function travelDeskParty1To(send, dest, onMidTransit) {
  let viewRes = await send({ op: 'campaign', action: 'logisticsComparison', args: [{}] });
  let res = viewRes;
  if (viewRes.campaign.desk.focus !== 'party-1') {
    res = await send({ op: 'campaign', action: 'desk', args: ['focus', viewRes.campaign.desk.key, 'party-1'] });
    assert.equal(res.ok, true, 'desk focus party-1 failed: ' + res.error);
  }
  res = await send({ op: 'campaign', action: 'desk', args: ['move', res.campaign.desk.key, dest] });
  assert.equal(res.ok, true, `desk move to ${dest} failed: ${res.error}`);
  let midChecked = false;
  for (let step = 0; step < 20; step++) {
    res = await send({ op: 'campaign', action: 'desk', args: ['advance', res.campaign.desk.key] });
    assert.equal(res.ok, true, `desk advance failed: ${res.error}`);
    const p1 = res.campaign.desk.parties[0];
    const roadEvt = (res.campaign.desk.pending || []).find(e => e.partyId === 'party-1' && e.kind === 'road');
    if (roadEvt) {
      if (!midChecked && typeof onMidTransit === 'function') {
        midChecked = true;
        await onMidTransit(res);
      }
      res = await send({ op: 'campaign', action: 'desk', args: ['respond', res.campaign.desk.key, 'party-1', roadEvt.id, 'short'] });
      assert.equal(res.ok, true, `desk respond road short failed: ${res.error}`);
      continue;
    }
    if (!p1.order && p1.location === dest) {
      // Acknowledge arrival notice through real desk respond op (clears pending before merge).
      for (const notice of (res.campaign.desk.pending || []).filter(e => e.partyId === 'party-1' && e.kind === 'arrival')) {
        res = await send({ op: 'campaign', action: 'desk', args: ['respond', res.campaign.desk.key, 'party-1', notice.id] });
        assert.equal(res.ok, true, `desk respond arrival failed: ${res.error}`);
      }
      return res;
    }
  }
  throw new Error(`party-1 did not arrive at ${dest} within 20 advance steps`);
}

// Branch from the actual post-beacon save. Only board, arrival and damage
// are fixtures. Each restart loads the bridge's own save in a fresh process.
async function checkFirstQuality(tmpDir, preDelivery, offerId, impacted) {
  let worker = startBridge(tmpDir);
  const request = async obj => {
    const reply = await worker.send(obj);
    assert.equal(reply.ok, true, (obj.action || obj.op) + ': ' + reply.error);
    return reply.campaign;
  };
  const act = (action, ...args) => request({ op: 'campaign', action, args });
  const save = async () => (await worker.send({ op: 'campaign_save' })).data;
  const load = data => request({ op: 'campaign_load', data });
  async function restart() {
    const data = await save();
    worker.close();
    worker = startBridge(tmpDir);
    return load(data);
  }
  async function deliver(data, id, hit) {
    data.state.location = 'astaris';
    data.state.boardRound = 2;
    await load(data);
    await act('accept', id, 'character_yuno');
    const arrival = await save();
    arrival.state.location = arrival.state.activeQuest.to;
    Object.assign(arrival.state.activeQuest, { elapsedHours: 8, impacted: hit });
    await load(arrival);
    return act('completeQuest');
  }
  try {
    const first = await deliver(structuredClone(preDelivery), offerId, impacted);
    const quality = impacted ? 'A' : 'S';
    const prior = preDelivery.state.qualitySCount ?? 0;
    assert.equal(first.endgameSummary.achievements.qualitySCount, prior + Number(!impacted));
    const locked = first.finalDeliveryResult;
    assert.equal(first.postDeliveryChoice.lockedResult.quality, quality);
    const recorded = await act('commitClearRecord', {});
    const record = recorded.clearRecords[0];
    console.log(offerId, quality, 'result / lock / record', first.result.quality, locked.quality, record.summary.finalDelivery.quality);
    assert.equal(locked.quest, offerId);
    assert.equal(locked.quality, quality);
    assert.equal(record.summary.finalDelivery.quality, quality);
    function verify(campaign) {
      assert.deepEqual(campaign.finalDeliveryResult, locked);
      assert.equal(campaign.endgameSummary.finalDelivery.quality, quality);
      assert.deepEqual(campaign.clearRecords, [record]);
      assert.equal(campaign.clearRecordId, record.recordId);
    }
    verify(await restart());
    await act('acknowledge');
    const later = await deliver(await save(), 'astaris-north-2-1', !impacted);
    assert.equal(later.result.quality, impacted ? 'S' : 'A');
    verify(later);
    assert.equal(later.endgameSummary.achievements.qualitySCount, prior + 1);
    const resumed = await restart();
    verify(resumed);
    assert.equal(resumed.endgameSummary.achievements.qualitySCount, prior + 1);
  } finally {
    worker.close();
  }
}

async function run() {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'pr30-dot-r2-e2e-'));
  const savePath = path.join(tmpDir, 'save.json');
  const bridge = startBridge(tmpDir);
  const send = bridge.send;

  try {
    // -----------------------------------------------------------------------
    // 1. REAL OP: Start isolated campaign & create player.
    // -----------------------------------------------------------------------
    let res = await send({ op: 'campaign_start', returningPlayer: false });
    assert.equal(res.ok, true);
    res = await send({ op: 'campaign', action: 'createPlayer', args: [{ race: 'human', sex: 'female', job: 'job_porter', name: 'ナギ' }] });
    assert.equal(res.ok, true);
    res = await send({ op: 'campaign', action: 'tutorialAction', args: ['intro_done'] });
    assert.equal(res.ok, true);
    const playerId = res.campaign.selected[0];

    // REAL OP: Fix 3 guard early — forged clear record & synthetic endgameSummary MUST be rejected.
    res = await send({ op: 'campaign', action: 'endgameSummary', args: [{ finalBattleWon: true, finalDelivery: { outcome: 'success', quality: 'S' } }] });
    assert.equal(res.ok, true);
    assert.equal(res.endgameSummary.phase, 'in_progress');
    assert.equal(res.endgameSummary.worldlineInheritance, 'HOLD');
    res = await send({ op: 'campaign', action: 'commitClearRecord', args: [{ recordId: 'forged-early', summary: { phase: 'cleared' } }] });
    assert.equal(res.ok, false);
    assert.equal(res.clearRecord.reason, 'final_delivery_incomplete');

    // REAL OP: Fix 1 before owning any silver or finished armor-silver-1.
    res = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    assert.equal(res.ok, true);
    let cmp = res.logisticsComparison;
    assert.equal(cmp.targetGear.id, 'armor-silver-1');
    assert.equal(cmp.targetGear.price, 190);
    assert.equal(cmp.usableSilver, 0);
    assert.equal(cmp.remoteOrMovingSilver, 0);
    assert.equal(cmp.options.find(o => o.id === 'handDown').available, false);
    assert.equal(cmp.options.find(o => o.id === 'directBuy').price, 190);
    assert.equal(cmp.options.find(o => o.id === 'directBuy').shopTown, 'west');
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').materialId, 'north-silver');
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').craftCost, 90);

    // -----------------------------------------------------------------------
    // [SETUP FIXTURE #1]: Seed starting funds & unlocked dispatch permit ONLY
    // (location stays 'astaris', warehouse stays empty, workshop stays untouched).
    // -----------------------------------------------------------------------
    const snap = (await send({ op: 'campaign_save' })).data;
    snap.state.gold = 900;
    snap.state.selected = [playerId, 'character_mirei', 'character_teo'];
    snap.state.characters[playerId].inventory = {}; // avoid overburdening across real round-trip
    snap.state.completed = 2;
    snap.state.sequence = 2;
    snap.state.boardRound = 0;
    snap.state.dispatch.permit = { quest: 'astaris-east-0-0', token: 1 };
    res = await send({ op: 'campaign_load', data: snap });
    assert.equal(res.ok, true, 'load setup fixture #1 failed: ' + res.error);

    // -----------------------------------------------------------------------
    // 2. REAL OPS: Astaris -> split -> move to North -> buy north-silver ->
    //    return to Astaris (verifying remote & moving silver separation!) ->
    //    merge -> deposit to warehouse -> startCraft -> real clock rest/advance ->
    //    claimCraft -> verify local warehouse handDown & remote/moving handDown!
    // -----------------------------------------------------------------------
    res = await send({ op: 'campaign', action: 'desk', args: ['split', res.campaign.desk.key, 'character_teo'] });
    assert.equal(res.ok, true, 'desk split failed: ' + res.error);

    const purchasePlan = async assistantId => (await send({ op: 'campaign', action: 'logisticsComparison',
      args: [{ targetItemId: 'armor-silver-1', targetId: playerId, assistantId }] })).logisticsComparison.selfPurchase;
    const purchase = await purchasePlan('character_rio');
    const quick = () => purchasePlan('character_erne');
    const projected = await quick();
    assert.deepEqual([projected.outboundHours, projected.returnHours, projected.craftHours,
      projected.price, projected.remainingGold, projected.creditDelta, projected.deadline], [10,10,6,150,746,0,null]);

    // Real travel: Astaris -> North.
    res = await travelDeskParty1To(send, 'north');
    assert.equal(res.campaign.town, 'north');

    // Real purchase at North via bridge.cjs `buyNorthSilver`.
    res = await send({ op: 'campaign', action: 'buyNorthSilver', args: [playerId, 1] });
    assert.equal(res.ok, true, 'buyNorthSilver via bridge failed: ' + res.error);
    assert.equal(res.campaign.characters[playerId].inventory['north-silver'], 1);
    assert.equal(res.campaign.gold, 840);

    // Fix 1 check at North: silver in player's bag at North is REMOTE (NOT usable at Astaris workshop!).
    res = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    assert.equal(res.ok, true);
    cmp = res.logisticsComparison;
    assert.equal(cmp.silverOwned, 1);
    assert.equal(cmp.usableSilver, 0);
    assert.equal(cmp.remoteSilver, 1);
    assert.equal(cmp.remoteOrMovingSilver, 1);
    assert.equal(cmp.gearOwned, 0);
    assert.equal(cmp.options.find(o => o.id === 'handDown').available, false);
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').materialNeeded, 1);

    const remotePlan = await quick();
    assert.deepEqual([remotePlan.price, remotePlan.hours, remotePlan.purchaseCount, remotePlan.remainingGold], [90,16,0,746]);

    // Real return travel: North -> Astaris, verifying mid-transit movingSilver separation!
    res = await travelDeskParty1To(send, 'astaris', async midRes => {
      const midCmpRes = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
      assert.equal(midCmpRes.ok, true);
      assert.equal(midCmpRes.logisticsComparison.usableSilver, 0, 'in-transit silver must NOT count as usableSilver');
      assert.equal(midCmpRes.logisticsComparison.movingSilver, 1, 'in-transit silver must be reported as movingSilver');
      assert.equal(midCmpRes.logisticsComparison.remoteOrMovingSilver, 1);
      assert.ok(midRes.campaign.desk.parties[0].order);
      const movingPlan = await quick();
      assert.deepEqual([movingPlan.price, movingPlan.hours, movingPlan.purchaseCount, movingPlan.remainingGold], [90,11,0,746]);
    });
    assert.equal(res.campaign.town, 'astaris');

    // Back stationary at Astaris: silver in stationary bag counts as usableSilver!
    res = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    assert.equal(res.ok, true);
    cmp = res.logisticsComparison;
    assert.equal(cmp.usableSilver, 1);
    assert.equal(cmp.remoteOrMovingSilver, 0);
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').materialNeeded, 0);
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').price, 90); // craft cost only when usable silver at Astaris

    assert.equal((await quick()).hours, 6);
    // Real merge -> real warehouse deposit via bridge.cjs `warehouseAction`.
    res = await send({ op: 'campaign', action: 'desk', args: ['merge', res.campaign.desk.key] });
    assert.equal(res.ok, true, 'desk merge failed: ' + res.error);
    const depositToken = res.campaign.warehouseView.token;
    res = await send({ op: 'campaign', action: 'warehouseAction', args: [playerId, 'north-silver', 'deposit', 1, depositToken] });
    assert.equal(res.ok, true, 'warehouseAction deposit failed: ' + res.error);
    assert.equal(res.campaign.warehouse['north-silver'], 1);
    assert.equal(res.campaign.characters[playerId].inventory['north-silver'] || undefined, undefined);

    // Real crafting via bridge.cjs `startCraft` using reserve assistant `character_rio`.
    res = await send({ op: 'campaign', action: 'startCraft', args: [{ recipeId: 'armor-silver-1', assistantId: 'character_rio' }] });
    assert.equal(res.ok, true, 'startCraft failed: ' + res.error);
    const craftId = res.craft.craft.id;
    const finishAt = res.craft.craft.finishAt;

    // Real clock progression via desk split + `rest` (2h each) + `advance` (calls Clock.runTickOrder -> resolveWorkshopTick).
    res = await send({ op: 'campaign', action: 'desk', args: ['split', res.campaign.desk.key, 'character_teo'] });
    assert.equal(res.ok, true, 'desk split for craft clock failed: ' + res.error);
    for (let i = 0; i < 10 && res.campaign.worldTime < finishAt; i++) {
      res = await send({ op: 'campaign', action: 'desk', args: ['rest', res.campaign.desk.key] });
      assert.equal(res.ok, true, 'desk rest failed: ' + res.error);
      res = await send({ op: 'campaign', action: 'desk', args: ['advance', res.campaign.desk.key] });
      assert.equal(res.ok, true, 'desk advance (craft clock) failed: ' + res.error);
      for (const notice of (res.campaign.desk.pending || []).filter(e => e.kind === 'rest')) {
        res = await send({ op: 'campaign', action: 'desk', args: ['respond', res.campaign.desk.key, notice.partyId, notice.id] });
        assert.equal(res.ok, true, 'desk respond rest failed: ' + res.error);
      }
    }
    assert.ok(res.campaign.worldTime >= finishAt, 'real clock must reach craft finishAt');
    assert.equal(res.campaign.workshop.active, null, 'workshop tick must complete active craft');
    assert.ok(res.campaign.workshop.completed.some(e => e.id === craftId && !e.claimed), 'completed craft entry must exist');

    // Real claim via bridge.cjs `claimCraft`.
    res = await send({ op: 'campaign', action: 'claimCraft', args: [craftId] });
    assert.equal(res.ok, true, 'claimCraft failed: ' + res.error);
    assert.equal(res.campaign.warehouse['armor-silver-1'], 1);

    assert.equal(res.campaign.worldTime, purchase.finishAt);
    assert.equal(res.campaign.gold, purchase.remainingGold);
    assert.equal(res.campaign.townCredit.north, 0);
    assert.equal(res.claim.sourceOfferId, undefined);

    // Fix 1 check at stationary Astaris: finished armor-silver-1 in warehouse IS locally usable (0h, リスクなし)!
    res = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    assert.equal(res.ok, true);
    let hd = res.logisticsComparison.options.find(o => o.id === 'handDown');
    assert.equal(hd.available, true);
    assert.equal(hd.localCount, 1);
    assert.equal(hd.remoteCount, 0);
    assert.equal(hd.movingCount, 0);
    assert.equal(hd.hours, 0);
    assert.equal(hd.risk, 'なし');
    assert.equal(hd.localHolders[0].ownerId, 'warehouse');

    // Real merge -> withdraw armor-silver-1 into playerId -> split player/teo -> verify moving & remote holder separation!
    res = await send({ op: 'campaign', action: 'desk', args: ['merge', res.campaign.desk.key] });
    assert.equal(res.ok, true, 'desk merge after claim failed: ' + res.error);
    const wdToken = res.campaign.warehouseView.token;
    res = await send({ op: 'campaign', action: 'warehouseAction', args: ['character_teo', 'armor-silver-1', 'withdraw', 1, wdToken] });
    assert.equal(res.ok, true, 'warehouseAction withdraw failed: ' + res.error);
    assert.equal(res.campaign.characters.character_teo.inventory['armor-silver-1'], 1);

    // Real split putting character_teo (carrying finished armor-silver-1) in party-2, then move party-2 to East.
    res = await send({ op: 'campaign', action: 'desk', args: ['split', res.campaign.desk.key, 'character_teo'] });
    assert.equal(res.ok, true, 'desk split party-2 failed: ' + res.error);
    res = await send({ op: 'campaign', action: 'desk', args: ['focus', res.campaign.desk.key, 'party-2'] });
    assert.equal(res.ok, true);
    res = await send({ op: 'campaign', action: 'desk', args: ['move', res.campaign.desk.key, 'east'] });
    assert.equal(res.ok, true);
    res = await send({ op: 'campaign', action: 'desk', args: ['advance', res.campaign.desk.key] });
    assert.equal(res.ok, true);
    // Mid-transit party-2: handDown MUST report movingHolders (NOT 0h / リスクなし)!
    const mvCmpRes = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    hd = mvCmpRes.logisticsComparison.options.find(o => o.id === 'handDown');
    assert.equal(hd.available, false);
    assert.equal(hd.localCount, 0);
    assert.equal(hd.movingCount, 1);
    assert.equal(hd.movingHolders[0].ownerId, 'character_teo');
    assert.equal(hd.movingHolders[0].moving, true);
    assert.ok(hd.hours > 0);
    assert.notEqual(hd.risk, 'なし');

    // Finish party-2 arrival at East -> handDown MUST report remoteHolders (town:'east', NOT 0h / リスクなし)!
    const p2Road = (res.campaign.desk.pending || []).find(e => e.partyId === 'party-2' && e.kind === 'road');
    if (p2Road) {
      res = await send({ op: 'campaign', action: 'desk', args: ['respond', res.campaign.desk.key, 'party-2', p2Road.id, 'short'] });
      assert.equal(res.ok, true);
      res = await send({ op: 'campaign', action: 'desk', args: ['advance', res.campaign.desk.key] });
      assert.equal(res.ok, true);
    }
    assert.equal(res.campaign.desk.parties[1].location, 'east');
    const remCmpRes = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    hd = remCmpRes.logisticsComparison.options.find(o => o.id === 'handDown');
    assert.equal(hd.available, false);
    assert.equal(hd.localCount, 0);
    assert.equal(hd.remoteCount, 1);
    assert.equal(hd.remoteHolders[0].ownerId, 'character_teo');
    assert.equal(hd.remoteHolders[0].town, 'east');
    assert.ok(hd.hours > 0);
    assert.notEqual(hd.risk, 'なし');

    // -----------------------------------------------------------------------
    // 3. REAL OPS: Fix 2 — Linkup crossing (first grant) + guard absorb +
    //    re-crossing after guard consumed (preview parity, no re-grant, -1h only).
    // -----------------------------------------------------------------------
    res = await send({ op: 'campaign', action: 'desk', args: ['focus', res.campaign.desk.key, 'party-1'] });
    assert.equal(res.ok, true);
    const eastOffer = res.campaign.desk.parties[0].offers.find(o => o.to === 'east');
    assert.ok(eastOffer, 'expected an east offer for party-1');
    res = await send({ op: 'campaign', action: 'desk', args: ['accept', res.campaign.desk.key, eastOffer.id] });
    assert.equal(res.ok, true, 'desk accept failed: ' + res.error);

    // [SETUP FIXTURE #2]: Pin exact 4h opposite-direction crossing with NO road stops to test tCross boundary deterministically.
    const crossState = (await send({ op: 'campaign_save' })).data;
    crossState.state.dispatch.parties[0].order = { kind: 'move', to: 'east', duration: 4, done: 0, stops: [] };
    crossState.state.dispatch.parties[1].order = { kind: 'move', to: 'astaris', duration: 4, done: 0, stops: [] };
    const tBeforeCross = crossState.state.worldTime;
    res = await send({ op: 'campaign_load', data: crossState });
    assert.equal(res.ok, true, 'load crossState failed: ' + res.error);

    // Normal 「進める」 (`desk advance`) — MUST stop at tCross = +2h (NOT +4h arrival)!
    res = await send({ op: 'campaign', action: 'desk', args: ['advance', res.campaign.desk.key] });
    assert.equal(res.ok, true, 'desk advance failed: ' + res.error);
    assert.equal(res.campaign.worldTime, tBeforeCross + 2, 'normal advance must pause at tCross=2');
    const linkEvt = res.campaign.desk.pending.find(e => e.kind === 'linkup');
    assert.ok(linkEvt, 'linkup event must fire at tCross');
    assert.equal(res.campaign.desk.linkupPreview.parties[0].qualityGuardGrantable, true);
    assert.match(res.campaign.desk.linkupPreview.parties[0].qualityAfter, /品質S保護/);
    assert.equal(res.campaign.desk.linkupPreview.parties[0].slackBenefit, 1);

    // Resolve with 'link' via bridge.cjs -> ETA -1h and linkupQualityGuard = true.
    res = await send({ op: 'campaign', action: 'desk', args: ['respond', res.campaign.desk.key, 'party-1', linkEvt.id, 'link'] });
    assert.equal(res.ok, true, 'desk respond link failed: ' + res.error);
    assert.equal(res.campaign.dispatch.parties[0].order.duration, 3);
    assert.equal(res.campaign.activeQuest.linkupQualityGuard, true);

    // Save & reload through bridge.cjs -> linkupQualityGuard MUST survive reload!
    res = await saveAndReload(bridge, savePath);
    assert.equal(res.campaign.activeQuest.linkupQualityGuard, true);

    // Verify linkupQualityGuard absorbs 1 freightHit inside campaign-battle receive() cleanly.
    {
      const sampleBattle = {
        units: [{ id: 'p', name: 'ナギ', side: 'ally', pos: 14, hp: 50, max: 50, def: 0, carriesFreight: true }],
        linkupQualityGuard: true,
        linkupQualityGuardUsed: false,
        log: [],
      };
      B.receive(sampleBattle, sampleBattle.units[0], 10, false);
      assert.equal(sampleBattle.linkupQualityGuardUsed, true);
      assert.equal(!!sampleBattle.freightHit, false, 'first freight hit must be absorbed');
      B.receive(sampleBattle, sampleBattle.units[0], 10, false);
      assert.equal(sampleBattle.freightHit, true, 'second freight hit must NOT be absorbed');
    }

    // [SETUP FIXTURE #3]: Mark linkupQualityGuardUsed = true and stage a re-crossing on the same edge
    // with a fresh meeting token so we can verify Fix 2 preview/commit parity on re-crossing.
    const recrossSnap = (await send({ op: 'campaign_save' })).data;
    recrossSnap.state.activeQuest.linkupQualityGuard = false;
    recrossSnap.state.activeQuest.linkupQualityGuardUsed = true;
    recrossSnap.state.dispatch.linkups = [];
    recrossSnap.state.dispatch.parties[0].order = { kind: 'move', to: 'east', duration: 4, done: 0, stops: [] };
    recrossSnap.state.dispatch.parties[1].order = { kind: 'move', to: 'astaris', duration: 4, done: 0, stops: [] };
    const tBeforeRecross = recrossSnap.state.worldTime;
    res = await send({ op: 'campaign_load', data: recrossSnap });
    assert.equal(res.ok, true, 'load recrossSnap failed: ' + res.error);

    res = await send({ op: 'campaign', action: 'desk', args: ['advance', res.campaign.desk.key] });
    assert.equal(res.ok, true, 'desk advance recross failed: ' + res.error);
    assert.equal(res.campaign.worldTime, tBeforeRecross + 2);
    const linkEvt2 = res.campaign.desk.pending.find(e => e.kind === 'linkup');
    assert.ok(linkEvt2, 're-crossing linkup event must fire');
    const recrossPreview = res.campaign.desk.linkupPreview.parties[0];
    const deadlineAtRecross = recrossPreview.deadline;
    assert.equal(recrossPreview.qualityGuardGrantable, false);
    assert.equal(recrossPreview.qualityGuardUsed, true);
    assert.equal(recrossPreview.qualityAfter, '品質S保護：消費済み（再付与なし）');
    assert.equal(recrossPreview.slackBenefit, 1);

    res = await send({ op: 'campaign', action: 'desk', args: ['respond', res.campaign.desk.key, 'party-1', linkEvt2.id, 'link'] });
    assert.equal(res.ok, true, 'desk respond recross link failed: ' + res.error);
    assert.equal(res.campaign.dispatch.parties[0].order.duration, 3, 're-crossing still applies -1h');
    assert.equal(res.campaign.activeQuest.linkupQualityGuard, false, 're-crossing must NOT re-grant guard');
    assert.equal(res.campaign.activeQuest.linkupQualityGuardUsed, true);
    res = await saveAndReload(bridge, savePath);
    assert.equal(res.campaign.activeQuest.linkupQualityGuard, false);
    assert.equal(res.campaign.activeQuest.linkupQualityGuardUsed, true);
    assert.equal(res.campaign.worldTime + (res.campaign.activeQuest.deadline - (res.campaign.activeQuest.elapsedHours || 0)), deadlineAtRecross);

    // -----------------------------------------------------------------------
    // 4. REAL OP: Climax battle (`outpost-beacon`) through bridge.cjs ->
    //    sets finalBattleWon & auto-records bonds.
    //    [SETUP FIXTURE #4]: Seed beacon unlock flags & East battle party.
    // -----------------------------------------------------------------------
    const beaconState = (await send({ op: 'campaign_save' })).data;
    beaconState.state.dispatch = { version: 1, serial: 0, focus: 'party-1', parties: [{ id: 'party-1', order: null, pending: [], settlement: null }] };
    beaconState.state.activeQuest = null;
    for (const ch of Object.values(beaconState.state.characters)) {
      for (const k of Object.keys(ch.inventory || {})) if (k.startsWith('quest-cargo:')) delete ch.inventory[k];
    }
    beaconState.state.rollback = null;
    beaconState.state.journey = null;
    beaconState.state.battle = null;
    beaconState.state.phase = 'town';
    beaconState.state.location = 'east';
    beaconState.state.completed = 3;
    beaconState.state.bridgeDefenseCompleted = true;
    beaconState.state.northRescueCompleted = true;
    beaconState.state.outpostReconCompleted = true;
    beaconState.state.selected = ['character_mirei', 'character_rio', 'character_merina', 'character_shion', 'character_yuno'];
    beaconState.state.battleSelected = ['character_mirei', 'character_rio', 'character_merina', 'character_shion', 'character_yuno'];
    beaconState.state.characters.character_yuno.inventory = {};
    beaconState.state.bonds = {};
    beaconState.state.clearRecords = [];
    beaconState.state.gold = 600;
    res = await send({ op: 'campaign_load', data: beaconState });
    assert.equal(res.ok, true, 'load beaconState failed: ' + res.error);
    // Buy bows at East shop via bridge.cjs (same setup as test_outpost_beacon.cjs)
    res = await send({ op: 'campaign', action: 'buyGear', args: ['character_rio', 'bow-wood', 'rightHand'] });
    assert.equal(res.ok, true, 'buy bow for rio failed: ' + res.error);
    res = await send({ op: 'campaign', action: 'buyGear', args: ['character_shion', 'bow-wood', 'rightHand'] });
    assert.equal(res.ok, true, 'buy bow for shion failed: ' + res.error);
    const outpostSnap = (await send({ op: 'campaign_save' })).data;
    outpostSnap.state.location = 'bridge_outpost';
    res = await send({ op: 'campaign_load', data: outpostSnap });
    assert.equal(res.ok, true, 'load outpostSnap failed: ' + res.error);

    res = await send({ op: 'campaign', action: 'accept', args: ['outpost-beacon'] });
    assert.equal(res.ok, true, 'accept outpost-beacon failed: ' + res.error);
    res = await send({ op: 'campaign', action: 'depart', args: ['south'] });
    assert.equal(res.ok, true, 'depart failed: ' + res.error);
    res = await send({ op: 'campaign', action: 'travel', args: ['short'] });
    assert.equal(res.ok, true, 'travel failed: ' + res.error);
    for (const [member, cell] of [['character_merina', 14], ['character_shion', 44], ['character_mirei', 24]]) {
      res = await send({ op: 'campaign', action: 'deployment_assign', args: [member, cell] });
      assert.equal(res.ok, true, `deploy ${member} failed: ${res.error}`);
    }
    res = await send({ op: 'campaign', action: 'begin' });
    assert.equal(res.ok, true, 'begin failed: ' + res.error);

    const runnerSteps = [35, 46, 48];
    const supportSteps = [16, 18, 28];
    let guardSteps = 0;
    while (!res.state.result && guardSteps < 60) {
      guardSteps++;
      const actorId = res.state.actor;
      let kind = 'action_defend';
      let target = null;
      if (actorId === 'character_shion') {
        if (res.choices.action_cut_rope?.length) {
          kind = 'action_cut_rope';
          target = null;
        } else if (runnerSteps.length && res.choices.action_move?.includes(runnerSteps[0])) {
          kind = 'action_move';
          target = runnerSteps.shift();
        } else if (res.choices.action_move?.length) {
          const dist = p => Math.abs(Math.floor(p / 10) - 4) + Math.abs((p % 10) - 9);
          const best = [...res.choices.action_move].sort((a, b) => dist(a) - dist(b))[0];
          kind = 'action_move';
          target = best;
        }
      } else if (actorId === 'character_merina' && supportSteps.length && res.choices.action_move?.includes(supportSteps[0])) {
        kind = 'action_move';
        target = supportSteps.shift();
      }
      res = await send({ op: 'act', kind, target });
      assert.equal(res.ok, true, `act ${kind}(${actorId},${target}) failed: ${res.error}`);
    }
    assert.equal(res.state.resultKind, 'rope_cut', 'expected rope_cut victory');

    res = await send({ op: 'campaign', action: 'finishBattle' });
    assert.equal(res.ok, true, 'finishBattle failed: ' + res.error);
    assert.equal(res.campaign.finalBattleWon, true);
    assert.equal(res.campaign.finalDeliveryCompleted, false);
    assert.equal(res.campaign.endgameSummary.phase, 'delivery_pending');
    assert.equal(res.campaign.endgameSummary.worldlineInheritance, 'HOLD');
    assert.ok(Object.keys(res.campaign.bonds).length >= 3, 'expected auto-recorded bonds across 3 alive allies');

    // Fix 3: commitClearRecord MUST STILL reject before first post-victory delivery!
    res = await send({ op: 'campaign', action: 'commitClearRecord', args: [{ recordId: 'clear-too-soon' }] });
    assert.equal(res.ok, false);
    assert.equal(res.clearRecord.reason, 'final_delivery_incomplete');

    res = await send({ op: 'campaign', action: 'acknowledge' });
    assert.equal(res.ok, true);

    // -----------------------------------------------------------------------
    // 5. REAL OPS: Fix 3 — First delivery after final battle locks
    //    finalDeliveryId & finalDeliveryResult ONCE; subsequent normal delivery
    //    MUST NOT overwrite them, and clearRecordId is strictly fixed (no clock).
    // -----------------------------------------------------------------------
    // [SETUP FIXTURE #5]: Place party back at Astaris with a clean delivery roster.
    const preDelivery = (await send({ op: 'campaign_save' })).data;
    preDelivery.state.location = 'astaris';
    preDelivery.state.boardRound = 0;
    preDelivery.state.selected = ['character_yuno', 'character_mirei'];
    preDelivery.state.battleSelected = ['character_yuno', 'character_mirei'];
    preDelivery.state.characters.character_yuno.inventory = {};
    for (const id of ['astaris-south-2-0', 'astaris-north-silver-2']) {
      for (const hit of [false, true]) await checkFirstQuality(tmpDir, preDelivery, id, hit);
    }
    res = await send({ op: 'campaign_load', data: preDelivery });
    assert.equal(res.ok, true, 'load preDelivery failed: ' + res.error);

    res = await send({ op: 'campaign', action: 'accept', args: ['astaris-east-0-0', 'character_yuno'] });
    assert.equal(res.ok, true, 'accept first post-beacon delivery failed: ' + res.error);
    const arriveSnap = (await send({ op: 'campaign_save' })).data;
    arriveSnap.state.location = 'east';
    arriveSnap.state.activeQuest.elapsedHours = 4;
    res = await send({ op: 'campaign_load', data: arriveSnap });
    assert.equal(res.ok, true, 'load arriveSnap failed: ' + res.error);

    res = await send({ op: 'campaign', action: 'completeQuest' });
    assert.equal(res.ok, true, 'completeQuest failed: ' + res.error);
    assert.equal(res.campaign.finalDeliveryCompleted, true);
    const lockedDeliveryId = res.campaign.finalDeliveryId;
    const lockedClearId = res.campaign.clearRecordId;
    const lockedDeliveryResult = res.campaign.finalDeliveryResult;
    assert.ok(lockedDeliveryId && lockedDeliveryId.startsWith('astaris-east-0-0:'), 'expected deterministic quest:token finalDeliveryId');
    assert.equal(lockedClearId, 'clear:' + lockedDeliveryId);
    assert.equal(res.campaign.endgameSummary.phase, 'cleared');
    assert.equal(res.campaign.endgameSummary.continueWorld, true);
    assert.equal(res.campaign.endgameSummary.worldlineInheritance, 'HOLD');
    assert.equal(res.campaign.postDeliveryChoice?.ok, true);
    assert.equal(res.campaign.postDeliveryChoice.lockedResult.quality, 'S');

    // commitClearRecord accepted ONCE with fixed ID derived from finalDeliveryId (NOT clock!).
    const goldBeforeClear = res.campaign.gold;
    const rpBeforeClear = res.campaign.partyRP;
    const completedBeforeClear = res.campaign.completed;
    res = await send({ op: 'campaign', action: 'commitClearRecord', args: [{}] });
    assert.equal(res.ok, true, 'commitClearRecord after final delivery failed: ' + res.error);
    assert.equal(res.clearRecord.added, true);
    assert.equal(res.clearRecord.recordId, lockedClearId);
    assert.equal(res.campaign.clearRecords.length, 1);
    assert.equal(res.campaign.clearRecords[0].recordId, lockedClearId);

    res = await send({ op: 'campaign', action: 'acknowledge' });
    assert.equal(res.ok, true);

    // Complete a SUBSEQUENT normal delivery at a LATER worldTime -> MUST NOT overwrite finalDeliveryId / finalDeliveryResult!
    const nextSnap = (await send({ op: 'campaign_save' })).data;
    nextSnap.state.location = 'astaris';
    nextSnap.state.worldTime += 12;
    nextSnap.state.hours += 12;
    nextSnap.state.boardRound = 1;
    res = await send({ op: 'campaign_load', data: nextSnap });
    assert.equal(res.ok, true);
    const secondOffer = res.campaign.board.find(q => !q.eventId && q.from === 'astaris' && q.weight > 0);
    assert.ok(secondOffer, 'expected a subsequent normal delivery offer');
    res = await send({ op: 'campaign', action: 'accept', args: [secondOffer.id, 'character_yuno'] });
    assert.equal(res.ok, true, 'accept second delivery failed: ' + res.error);
    const arrive2 = (await send({ op: 'campaign_save' })).data;
    arrive2.state.location = secondOffer.to;
    arrive2.state.activeQuest.elapsedHours = 9;
    res = await send({ op: 'campaign_load', data: arrive2 });
    assert.equal(res.ok, true);
    res = await send({ op: 'campaign', action: 'completeQuest' });
    assert.equal(res.ok, true, 'complete second delivery failed: ' + res.error);

    // Save & reload through bridge.cjs -> finalDeliveryId & finalDeliveryResult unchanged!
    res = await saveAndReload(bridge, savePath);
    assert.equal(res.campaign.finalBattleWon, true);
    assert.equal(res.campaign.finalDeliveryCompleted, true);
    assert.equal(res.campaign.finalDeliveryId, lockedDeliveryId, 'subsequent delivery must NOT overwrite finalDeliveryId');
    assert.deepEqual(res.campaign.finalDeliveryResult, lockedDeliveryResult, 'subsequent delivery must NOT overwrite finalDeliveryResult');
    assert.equal(res.campaign.clearRecordId, lockedClearId);
    assert.ok(Object.keys(res.campaign.bonds).length >= 3);

    // Duplicate commitClearRecord at later worldTime with different fake arg -> idempotent no-op, zero duplicates or rewards!
    const goldBeforeDup = res.campaign.gold;
    const rpBeforeDup = res.campaign.partyRP;
    const completedBeforeDup = res.campaign.completed;
    res = await send({ op: 'campaign', action: 'commitClearRecord', args: [{ recordId: 'different-fake-clock-id' }] });
    assert.equal(res.ok, true);
    assert.equal(res.clearRecord.added, false, 'duplicate clear record must be idempotent');
    assert.equal(res.clearRecord.recordId, lockedClearId);
    assert.equal(res.campaign.clearRecords.length, 1);
    assert.equal(res.campaign.clearRecords[0].recordId, lockedClearId);
    assert.equal(res.campaign.gold, goldBeforeDup);
    assert.equal(res.campaign.partyRP, rpBeforeDup);
    assert.equal(res.campaign.completed, completedBeforeDup);
    assert.ok(goldBeforeDup >= goldBeforeClear && rpBeforeDup >= rpBeforeClear && completedBeforeDup > completedBeforeClear);

    console.log('PASS test_pr30_dot_e2e.cjs: full R2 bridge E2E (real North trip + buyNorthSilver + moving/remote silver & armor separation + real deposit/craft/clock/claim + crossing & re-crossing guard parity + beacon climax + finalDelivery lock + fixed clearRecordId idempotency)');
  } finally {
    bridge.close();
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

module.exports={startBridge,travelDeskParty1To};
if(require.main===module)run().catch(err => {
  console.error(err);
  process.exit(1);
});
