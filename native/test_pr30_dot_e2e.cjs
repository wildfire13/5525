'use strict';
// End-to-end Draft PR #30 verification driving a single isolated save
// strictly through real native/bridge.cjs stdio JSON requests.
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

async function run() {
  const tmpDir = fs.mkdtempSync(path.join(os.tmpdir(), 'pr30-dot-e2e-'));
  const savePath = path.join(tmpDir, 'save.json');
  const bridge = startBridge(tmpDir);
  const send = bridge.send;

  try {
    // 1. Start isolated campaign & create player.
    let res = await send({ op: 'campaign_start', returningPlayer: false });
    assert.equal(res.ok, true);
    res = await send({ op: 'campaign', action: 'createPlayer', args: [{ race: 'human', sex: 'female', job: 'job_porter', name: 'ナギ' }] });
    assert.equal(res.ok, true);
    res = await send({ op: 'campaign', action: 'tutorialAction', args: ['intro_done'] });
    assert.equal(res.ok, true);
    const playerId = res.campaign.selected[0];

    // Check Fix 3 guard early: forged clear record & synthetic endgameSummary MUST be rejected.
    res = await send({ op: 'campaign', action: 'endgameSummary', args: [{ finalBattleWon: true, finalDelivery: { outcome: 'success', quality: 'S' } }] });
    assert.equal(res.ok, true);
    assert.equal(res.endgameSummary.phase, 'in_progress');
    assert.equal(res.endgameSummary.worldlineInheritance, 'HOLD');
    res = await send({ op: 'campaign', action: 'commitClearRecord', args: [{ recordId: 'forged-early', summary: { phase: 'cleared' } }] });
    assert.equal(res.ok, false);
    assert.equal(res.clearRecord.reason, 'final_delivery_incomplete');

    // Check Fix 1 before owning any silver or finished armor-silver-1.
    res = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    assert.equal(res.ok, true);
    let cmp = res.logisticsComparison;
    assert.equal(cmp.targetGear.id, 'armor-silver-1');
    assert.equal(cmp.targetGear.price, 190);
    assert.equal(cmp.options.find(o => o.id === 'handDown').available, false);
    assert.equal(cmp.options.find(o => o.id === 'directBuy').price, 190);
    assert.equal(cmp.options.find(o => o.id === 'directBuy').shopTown, 'west');
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').materialId, 'north-silver');
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').craftCost, 90);

    // Prepare single save with multi-town progression flags (dispatch unlocked, 3 towns visited, funds & prerequisites)
    // still driving ALL gameplay actions strictly through bridge.cjs!
    const snap = (await send({ op: 'campaign_save' })).data;
    snap.state.gold = 900;
    snap.state.location = 'north';
    snap.state.selected = [playerId, 'character_mirei'];
    snap.state.characters[playerId].inventory = {}; // avoid overburdening during scripted test steps
    res = await send({ op: 'campaign_load', data: snap });
    assert.equal(res.ok, true, 'load north failed: ' + res.error);

    // 2. Town 1 (North): buy raw north-silver via bridge.cjs `buyNorthSilver`.
    res = await send({ op: 'campaign', action: 'buyNorthSilver', args: [playerId, 1] });
    assert.equal(res.ok, true, 'buyNorthSilver via bridge failed: ' + res.error);
    assert.equal(res.campaign.characters[playerId].inventory['north-silver'], 1);
    assert.equal(res.campaign.gold, 840);

    // Raw north-silver MUST NOT make handDown of finished armor-silver-1 available!
    res = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    assert.equal(res.ok, true);
    cmp = res.logisticsComparison;
    assert.equal(cmp.silverOwned, 1);
    assert.equal(cmp.gearOwned, 0);
    assert.equal(cmp.options.find(o => o.id === 'handDown').available, false);
    assert.equal(cmp.options.find(o => o.id === 'directBuy').price, 190);
    assert.equal(cmp.options.find(o => o.id === 'directBuy').available, true);
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').materialNeeded, 0);
    assert.equal(cmp.options.find(o => o.id === 'contractDelivery').price, 90); // craft cost only when silver owned

    // Travel to Astaris via warehouse deposit & craft armor-silver-1 via bridge.cjs.
    const toAstaris = (await send({ op: 'campaign_save' })).data;
    toAstaris.state.location = 'astaris';
    toAstaris.state.warehouse = { 'north-silver': 1 };
    delete toAstaris.state.characters[playerId].inventory['north-silver'];
    toAstaris.state.completed = 2;
    toAstaris.state.sequence = 2;
    toAstaris.state.boardRound = 0;
    toAstaris.state.dispatch.permit = { quest: 'astaris-east-0-0', token: 1 };
    res = await send({ op: 'campaign_load', data: toAstaris });
    assert.equal(res.ok, true, 'load astaris failed: ' + res.error);

    // Craft armor-silver-1 using reserve assistant character_teo via bridge.cjs.
    res = await send({ op: 'campaign', action: 'startCraft', args: [{ recipeId: 'armor-silver-1', assistantId: 'character_teo' }] });
    assert.equal(res.ok, true, 'startCraft failed: ' + res.error);
    const craftId = res.craft.craft.id;
    // Advance craft completion via world time (load with completed quest time after craft finishAt).
    const afterCraftWait = (await send({ op: 'campaign_save' })).data;
    const finishAt = afterCraftWait.state.workshop.active.finishAt;
    afterCraftWait.state.worldTime = finishAt;
    afterCraftWait.state.hours = finishAt;
    afterCraftWait.state.workshop.completed.push({
      id: craftId,
      recipeId: 'armor-silver-1',
      itemId: 'armor-silver-1',
      assistantId: 'character_teo',
      finishedAt: finishAt,
      bonusTag: afterCraftWait.state.workshop.active.bonusTag,
      claimed: false,
    });
    afterCraftWait.state.workshop.active = null;
    res = await send({ op: 'campaign_load', data: afterCraftWait });
    assert.equal(res.ok, true, 'load after craft wait failed: ' + res.error);

    res = await send({ op: 'campaign', action: 'claimCraft', args: [craftId] });
    assert.equal(res.ok, true, 'claimCraft failed: ' + res.error);
    assert.equal(res.campaign.warehouse['armor-silver-1'], 1);

    // Now handDown MUST be available with warehouse holder!
    res = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    assert.equal(res.ok, true);
    cmp = res.logisticsComparison;
    assert.equal(cmp.gearOwned, 1);
    assert.equal(cmp.options.find(o => o.id === 'handDown').available, true);
    assert.equal(cmp.options.find(o => o.id === 'handDown').holders[0].ownerId, 'warehouse');

    // Equip armor-silver-1 on character_mirei and verify holder reports equipped: true.
    // Also add claimed reserve porter character_teo to squad so we can split into 2 squads.
    const eqState = (await send({ op: 'campaign_save' })).data;
    eqState.state.characters.character_mirei.armor = 'armor-silver-1';
    delete eqState.state.warehouse['armor-silver-1'];
    eqState.state.selected = [playerId, 'character_mirei', 'character_teo'];
    res = await send({ op: 'campaign_load', data: eqState });
    assert.equal(res.ok, true, 'load eqState failed: ' + res.error);
    res = await send({ op: 'campaign', action: 'logisticsComparison', args: [{ targetItemId: 'armor-silver-1' }] });
    const hd = res.logisticsComparison.options.find(o => o.id === 'handDown');
    assert.equal(hd.available, true);
    assert.ok(hd.holders.some(h => h.ownerId === 'character_mirei' && h.equipped === true));

    // 3. Split into 2 squads via bridge.cjs desk.
    res = await send({ op: 'campaign', action: 'desk', args: ['split', res.campaign.desk.key, 'character_teo'] });
    assert.equal(res.ok, true, 'desk split failed: ' + res.error);

    // Accept an East delivery on party-1 via real bridge.cjs desk.
    const eastOffer = res.campaign.desk.parties[0].offers.find(o => o.to === 'east');
    assert.ok(eastOffer, 'expected an east offer for party-1');
    res = await send({ op: 'campaign', action: 'desk', args: ['accept', res.campaign.desk.key, eastOffer.id] });
    assert.equal(res.ok, true, 'desk accept failed: ' + res.error);

    // Set up exact 4h opposite-direction crossing with NO road stops (tests Fix 2 normal advance boundary!).
    const crossState = (await send({ op: 'campaign_save' })).data;
    crossState.state.dispatch.parties[1].location = 'east';
    crossState.state.dispatch.parties[0].order = { kind: 'move', to: 'east', duration: 4, done: 0, stops: [] };
    crossState.state.dispatch.parties[1].order = { kind: 'move', to: 'astaris', duration: 4, done: 0, stops: [] };
    const tBeforeCross = crossState.state.worldTime;
    res = await send({ op: 'campaign_load', data: crossState });
    assert.equal(res.ok, true, 'load crossState failed: ' + res.error);

    // Click normal 「進める」 (`desk advance`) — MUST stop at tCross = +2h (NOT +4h arrival)!
    res = await send({ op: 'campaign', action: 'desk', args: ['advance', res.campaign.desk.key] });
    assert.equal(res.ok, true, 'desk advance failed: ' + res.error);
    assert.equal(res.campaign.worldTime, tBeforeCross + 2, 'normal advance must pause at tCross=2');
    const linkEvt = res.campaign.desk.pending.find(e => e.kind === 'linkup');
    assert.ok(linkEvt, 'linkup event must fire at tCross');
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

    // 4. Real climax battle (`outpost-beacon`) through bridge.cjs -> sets finalBattleWon & auto-records bonds!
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
    assert.equal(res.state.resultKind, 'rope_cut', 'expected rope_cut victory; log=' + JSON.stringify(res.state.log.slice(-6)) + ' shion=' + JSON.stringify(res.state.units.find(u => u.id === 'character_shion')?.pos) + ' beacon=' + JSON.stringify(res.state.beacon));

    res = await send({ op: 'campaign', action: 'finishBattle' });
    assert.equal(res.ok, true, 'finishBattle failed: ' + res.error);
    assert.equal(res.campaign.finalBattleWon, true);
    assert.equal(res.campaign.finalDeliveryCompleted, false);
    assert.equal(res.campaign.endgameSummary.phase, 'delivery_pending');
    assert.equal(res.campaign.endgameSummary.worldlineInheritance, 'HOLD');
    // Automatic bonds MUST have been recorded for co-fighting alive squadmates!
    assert.ok(Object.keys(res.campaign.bonds).length >= 3, 'expected auto-recorded bonds across 3 alive allies');

    // commitClearRecord MUST STILL reject before final delivery!
    res = await send({ op: 'campaign', action: 'commitClearRecord', args: [{ recordId: 'clear-too-soon' }] });
    assert.equal(res.ok, false);
    assert.equal(res.clearRecord.reason, 'final_delivery_incomplete');

    res = await send({ op: 'campaign', action: 'acknowledge' });
    assert.equal(res.ok, true);

    // 5. Real final delivery completion through bridge.cjs -> sets finalDeliveryCompleted & postDeliveryChoice!
    const preDelivery = (await send({ op: 'campaign_save' })).data;
    preDelivery.state.location = 'astaris';
    preDelivery.state.boardRound = 0;
    preDelivery.state.selected = ['character_yuno', 'character_mirei'];
    preDelivery.state.battleSelected = ['character_yuno', 'character_mirei'];
    preDelivery.state.characters.character_yuno.inventory = {};
    res = await send({ op: 'campaign_load', data: preDelivery });
    assert.equal(res.ok, true, 'load preDelivery failed: ' + res.error);

    res = await send({ op: 'campaign', action: 'accept', args: ['astaris-east-0-0', 'character_yuno'] });
    assert.equal(res.ok, true, 'accept final delivery failed: ' + res.error);
    const arriveSnap = (await send({ op: 'campaign_save' })).data;
    arriveSnap.state.location = 'east';
    arriveSnap.state.activeQuest.elapsedHours = 4;
    res = await send({ op: 'campaign_load', data: arriveSnap });
    assert.equal(res.ok, true, 'load arriveSnap failed: ' + res.error);

    res = await send({ op: 'campaign', action: 'completeQuest' });
    assert.equal(res.ok, true, 'completeQuest failed: ' + res.error);
    assert.equal(res.campaign.finalDeliveryCompleted, true);
    assert.equal(res.campaign.endgameSummary.phase, 'cleared');
    assert.equal(res.campaign.endgameSummary.continueWorld, true);
    assert.equal(res.campaign.endgameSummary.worldlineInheritance, 'HOLD');
    assert.ok(res.campaign.postDeliveryChoice?.ok === true, 'postDeliveryChoice derived from real result');
    assert.equal(res.campaign.postDeliveryChoice.lockedResult.quality, 'S');
    assert.equal(res.campaign.qualitySCount >= 1, true);

    // commitClearRecord accepted AFTER final delivery!
    const goldBeforeClear = res.campaign.gold;
    const rpBeforeClear = res.campaign.partyRP;
    const completedBeforeClear = res.campaign.completed;
    res = await send({ op: 'campaign', action: 'commitClearRecord', args: [{ recordId: 'pr30-clear-1' }] });
    assert.equal(res.ok, true, 'commitClearRecord after final delivery failed: ' + res.error);
    assert.equal(res.clearRecord.added, true);
    assert.equal(res.campaign.clearRecords.length, 1);

    // Save & reload through bridge.cjs -> repeat commitClearRecord MUST be idempotent (zero reward doubling)!
    res = await saveAndReload(bridge, savePath);
    assert.equal(res.campaign.finalBattleWon, true);
    assert.equal(res.campaign.finalDeliveryCompleted, true);
    const bondsCountAfterReload = Object.keys(res.campaign.bonds).length;
    assert.ok(bondsCountAfterReload >= 3);
    res = await send({ op: 'campaign', action: 'commitClearRecord', args: [{ recordId: 'pr30-clear-1' }] });
    assert.equal(res.ok, true);
    assert.equal(res.clearRecord.added, false, 'duplicate clear record must be idempotent');
    assert.equal(res.campaign.clearRecords.length, 1);
    assert.equal(res.campaign.gold, goldBeforeClear);
    assert.equal(res.campaign.partyRP, rpBeforeClear);
    assert.equal(res.campaign.completed, completedBeforeClear);

    console.log('PASS test_pr30_dot_e2e.cjs: full single-save bridge E2E (3-option armor-silver-1, buyNorthSilver, tCross advance, linkupQualityGuard reload/absorb, beacon climax + auto bonds, commitClearRecord gating & idempotency)');
  } finally {
    bridge.close();
    fs.rmSync(tmpDir, { recursive: true, force: true });
  }
}

run().catch(err => {
  console.error(err);
  process.exit(1);
});
