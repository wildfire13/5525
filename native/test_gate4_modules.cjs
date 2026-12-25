'use strict';
// Thorough unit tests for Gate 4A / 4C standalone pure modules:
// - native/workshop.cjs
// - native/cycle-story.cjs
const assert = require('node:assert/strict');
const W = require('./workshop.cjs');
const CS = require('./cycle-story.cjs');

const snapshot = s => JSON.stringify(s);

function baseState() {
  return {
    worldTime: 10,
    gold: 250,
    partyRP: 120,
    completed: 0,
    activeQuest: null,
    selected: ['hero', 'escort'],
    warehouse: { 'north-silver': 2, bandage: 1 },
    townCredit: { astaris: 1, north: 0 },
    playerProfile: { created: true, returningPlayer: false, firstLife: true, memberId: 'hero' },
    buriedRecruitIds: ['fallen_old'],
    characters: {
      hero: { id: 'hero', name: 'ユノ', job: 'job_porter', hp: 100, max: 100, armor: 'armor-cloth', stats: { str: 14, int: 10, agi: 12, speed: 12, def: 2 } },
      escort: { id: 'escort', name: 'ガレス', job: 'job_warrior', hp: 140, max: 140, armor: 'armor-cloth', stats: { str: 16, int: 8, agi: 10, speed: 10, def: 2 } },
      smith_str: { id: 'smith_str', name: '剛腕控え', job: 'job_warrior', hp: 130, max: 130, armor: 'armor-cloth', stats: { str: 16, int: 8, agi: 10, speed: 10, def: 2 } },
      smith_int: { id: 'smith_int', name: '知性控え', job: 'job_mage', hp: 90, max: 90, armor: 'armor-cloth', stats: { str: 8, int: 15, agi: 11, speed: 11, def: 1 } },
      smith_both: { id: 'smith_both', name: '万能控え', job: 'job_mage', hp: 100, max: 100, armor: 'armor-cloth', stats: { str: 15, int: 14, agi: 12, speed: 12, def: 2 } },
      scout_b: { id: 'scout_b', name: 'リオ', job: 'job_scout', hp: 100, max: 100, armor: 'armor-cloth', stats: { str: 10, int: 9, agi: 16, speed: 16, def: 2 } },
      scout_c: { id: 'scout_c', name: 'ミア', job: 'job_scout', hp: 95, max: 95, armor: 'armor-cloth', stats: { str: 10, int: 10, agi: 15, speed: 15, def: 2 } },
      fallen_old: { id: 'fallen_old', name: '故人', job: 'job_warrior', hp: 0, max: 120, buried: true, stats: { str: 15, int: 8, agi: 10 } },
    },
    dispatch: {
      parties: [
        { id: 'party-1', selected: ['hero', 'escort'], location: 'astaris', phase: 'town', order: null },
        { id: 'party-2', selected: ['scout_b'], location: 'astaris', phase: 'town', order: null },
      ],
    },
  };
}

// =========================================================
// Part A: native/workshop.cjs
// =========================================================
{
  const s = baseState();
  const before = snapshot(s);

  // 1. Pure preview: zero side effects & STR vs INT contribution difference
  const pStr = W.previewCraft(s, { recipeId: 'armor-silver-1', assistantId: 'smith_str', targetId: 'escort' });
  const pInt = W.previewCraft(s, { recipeId: 'armor-silver-1', assistantId: 'smith_int', targetId: 'escort' });
  const pBoth = W.previewCraft(s, { recipeId: 'armor-silver-1', assistantId: 'smith_both', targetId: 'escort' });
  assert.equal(snapshot(s), before, 'previewCraft must have zero side effects');
  assert.equal(pStr.canStart, true);
  assert.equal(pStr.duration, 6, 'STR >= 14 reduces duration 8 -> 6');
  assert.equal(pStr.cost, 90);
  assert.equal(pInt.duration, 8);
  assert.equal(pInt.cost, 75, 'INT >= 12 reduces cost 90 -> 75');
  assert.equal(pBoth.bonusTag, '均衡仕上げ');
  assert.equal(pStr.materials[0].creditOpportunityCost, 2, 'shows opportunity cost of credit delivery');
  assert(pStr.comparison && pStr.comparison.deltas.def > 0, 'armor-silver-1 beats armor-cloth DEF');

  // 2. Active-squad member cannot assist; single-slot enforced (V017-51 HOLD)
  const badSquad = W.startCraft(s, { recipeId: 'armor-silver-1', assistantId: 'escort' });
  assert.equal(badSquad.ok, false);
  assert.equal(snapshot(s), before);

  const started = W.startCraft(s, { recipeId: 'armor-silver-1', assistantId: 'smith_str' });
  assert.equal(started.ok, true);
  assert.equal(started.state.gold, 160);
  assert.equal(started.state.warehouse['north-silver'], 1);
  assert.equal(W.isMemberBusy(started.state, 'smith_str').kind, 'workshop');
  const doubleStart = W.startCraft(started.state, { recipeId: 'armor-silver-1', assistantId: 'smith_int' });
  assert.equal(doubleStart.ok, false, 'simultaneous craft blocked (V017-51 HOLD)');

  // 3. Tick completion is idempotent; claim moves to warehouse ONCE & NEVER auto-assigns assistant
  const earlyTick = W.resolveWorkshopTick(started.state, 15);
  assert.equal(earlyTick.completedIds.length, 0);
  const doneTick = W.resolveWorkshopTick(started.state, 16);
  assert.deepEqual(doneTick.completedIds, ['craft-1']);
  assert.equal(W.isMemberBusy(doneTick.state, 'smith_str').busy, false, 'assistant freed on completion');
  const reTick = W.resolveWorkshopTick(doneTick.state, 20);
  assert.equal(reTick.completedIds.length, 0, 'completion tick is idempotent');

  const claimed = W.claimCraft(doneTick.state, 'craft-1');
  assert.equal(claimed.ok, true);
  assert.equal(claimed.autoAssigned, false, 'must NOT auto-assign assistant to a squad');
  assert.equal(claimed.state.warehouse['armor-silver-1'], 1);
  assert(!claimed.state.selected.includes('smith_str'));
  assert(claimed.returnCandidates.some(c => c.kind === 'reserve'));
  const reClaim = W.claimCraft(claimed.state, 'craft-1');
  assert.equal(reClaim.ok, false, 'double claim rejected');
  assert.equal(reClaim.state.warehouse['armor-silver-1'], 1);

  // 4. Founding aspiration: once-only, pre-first-voyage, founder-only, others reachable later
  const asp = W.chooseAspiration(s, 'trust');
  assert.equal(asp.ok, true);
  assert.equal(asp.state.townCredit.astaris, 2);
  assert(asp.reachableLater.includes('steady') && asp.reachableLater.includes('speed'));
  assert.equal(W.chooseAspiration(asp.state, 'steady').ok, false, 'no double aspiration');
  assert.equal(W.chooseAspiration({ ...s, completed: 1 }, 'steady').ok, false, 'blocked after departure');
  assert.equal(W.chooseAspiration({ ...s, playerProfile: { returningPlayer: true } }, 'steady').ok, false, 'founder only');

  // 5. Reserve training: stored outside earnedPoints, cancel refunds once, busy blocks craft
  const preTrain = W.previewTraining(s, { memberId: 'smith_int', stat: 'int', restRemainingHours: 8 });
  assert.equal(preTrain.canStart, true);
  assert.equal(preTrain.fitsInRest, true);
  assert.equal(snapshot(s), before);

  const tr = W.startTraining(s, { memberId: 'smith_int', stat: 'int' });
  assert.equal(tr.ok, true);
  assert.equal(W.isMemberBusy(tr.state, 'smith_int').kind, 'training');
  assert.equal(W.startCraft(tr.state, { recipeId: 'armor-silver-1', assistantId: 'smith_int' }).ok, false, 'training member cannot craft');

  const trCancel = W.cancelTraining(tr.state, 'smith_int');
  assert.equal(trCancel.ok, true);
  assert.equal(trCancel.refunded, 40);
  assert.equal(trCancel.state.gold, s.gold);
  assert.equal(W.cancelTraining(trCancel.state, 'smith_int').ok, false, 'double cancel rejected');

  const tr2 = W.startTraining(s, { memberId: 'smith_int', stat: 'int' });
  const trDone = W.resolveTrainingTick(tr2.state, 16);
  assert.equal(trDone.completed.length, 1);
  assert.equal(trDone.state.characters.smith_int.trained.int, 1, 'bonus stored in trained (outside allocations)');
  assert.equal(trDone.state.characters.smith_int.allocations, undefined);
  assert.equal(W.resolveTrainingTick(trDone.state, 20).completed.length, 0, 'idempotent training resolution');

  // 6. Stock-based town credit recovery: separate from partyRP
  const stock = W.deliverStock(s, { town: 'north', itemId: 'north-silver', count: 1 });
  assert.equal(stock.ok, true);
  assert.equal(stock.creditGain, 2);
  assert.equal(stock.newCredit, 2);
  assert.equal(stock.partyRPUnchanged, true, 'partyRP strictly unchanged');
  assert.equal(stock.enoughForRecipe, true, '1 north-silver remains for armor-silver-1');
  assert.equal(W.deliverStock(s, { town: 'north', itemId: 'north-silver', count: 5 }).ok, false);

  // 7. Validator check
  assert.equal(W.validateWorkshopState(doneTick.state).ok, true);
  assert.equal(W.validateWorkshopState(tr2.state).ok, true);
  assert.equal(W.validateWorkshopState({ townCredit: { astaris: -1 } }).ok, false);

  console.log('PASS part A: workshop.cjs (craft, STR/INT, hold, non-auto-assign, aspiration, training, stock credit)');
}

// =========================================================
// Part B: native/cycle-story.cjs
// =========================================================
{
  const s = baseState();
  const before = snapshot(s);

  // 1. Offer branch: strictly same-squad only
  const bPass = CS.evaluateOfferBranch(s, { squadMemberIds: ['hero', 'escort'], requirement: { stat: 'str', min: 15 } });
  const bFailOtherSquad = CS.evaluateOfferBranch(s, { squadMemberIds: ['hero', 'escort'], requirement: { stat: 'agi', min: 15, job: 'job_scout' } });
  assert.equal(bPass.matched, true);
  assert.equal(bPass.matchedMemberId, 'escort');
  assert.equal(bFailOtherSquad.matched, false, 'scout in party-2 must NOT satisfy party-1 check');

  // 2. Road 2-choice + fog clue (never soft-locks)
  const fogWithScout = CS.roadChoiceEvent({ weather: 'fog', squadMemberIds: ['scout_b'], characters: s.characters });
  const fogNoScout = CS.roadChoiceEvent({ weather: 'fog', squadMemberIds: ['hero', 'escort'], characters: s.characters });
  assert.equal(fogWithScout.fogClue.active, true);
  assert.equal(fogNoScout.fogClue.active, false);
  assert.equal(fogNoScout.canSoftLock, false);
  assert.equal(fogNoScout.choices.length, 2);

  // 3. Named follow-up quest (blocks fallen/buried source)
  assert.equal(CS.namedFollowUpQuest({ sourceMemberId: 'scout_b', sourceName: 'リオ', sourceEventId: 'e1', completedEventIds: ['e1'], characters: s.characters }).namedPersonName, 'リオ');
  assert.equal(CS.namedFollowUpQuest({ sourceMemberId: 'fallen_old', sourceName: '故人', sourceEventId: 'e1', completedEventIds: ['e1'], characters: s.characters, buriedIds: s.buriedRecruitIds }), null);

  // 4. Bonds (deduped, zero fight penalty)
  const r1 = CS.recordBondEvent(s, { idA: 'escort', idB: 'hero', eventId: 'battle-1', label: '初陣を共に抜けた' });
  assert.equal(r1.added, true);
  assert.equal(r1.key, 'escort|hero');
  const r2 = CS.recordBondEvent(r1.state, { idA: 'hero', idB: 'escort', eventId: 'battle-1', label: '重複' });
  assert.equal(r2.added, false, 'same eventId deduped regardless of id order');
  assert.deepEqual(CS.bondSummaryForSquad(r2.state, ['hero', 'escort']).map(x => x.latestEvent.eventId), ['battle-1']);
  assert.equal(snapshot(s), before, 'bond ops are pure');

  // 5. Target job & same-job proposal
  const link = CS.targetJobLink(s.characters.hero, 'job_knight', { job_knight: { str: 16, int: 10 } });
  assert.equal(link.achieved, false);
  assert.equal(link.unmet[0].stat, 'str');
  assert(CS.sameJobProposal({ memberA: s.characters.scout_b, memberB: s.characters.scout_c }));
  assert.equal(CS.sameJobProposal({ memberA: s.characters.escort, memberB: s.characters.fallen_old, buriedIds: s.buriedRecruitIds }), null);

  // 6. Cross-squad inn optional dialogue (!paused && stationary && sameTown)
  assert.equal(CS.innTalkPair({ paused: false, parties: s.dispatch.parties, characters: s.characters }).available, true);
  assert.equal(CS.innTalkPair({ paused: true, parties: s.dispatch.parties, characters: s.characters }).available, false);
  const movingParties = [s.dispatch.parties[0], { ...s.dispatch.parties[1], order: { kind: 'move' } }];
  assert.equal(CS.innTalkPair({ paused: false, parties: movingParties, characters: s.characters }).available, false);

  // 7. Post-delivery return vs detour keeps confirmed result immutable
  const post = CS.postDeliveryChoice({ result: { outcome: 'success', quality: 'S', gold: 180, rp: 100 }, returnHours: 6, detourOffer: 'east-astaris-1-1', detourExtraHours: 2 });
  assert.equal(post.lockedResult.quality, 'S');
  assert.equal(Object.isFrozen(post.lockedResult), true);
  assert.equal(post.options.length, 2);

  // 8. Dialogue consistency & 4C endgame summary (V017-69 HOLD)
  const badCast = CS.checkDialogueConsistency({ speakers: [{ id: 'fallen_old', flashback: false }], characters: s.characters, buriedIds: s.buriedRecruitIds });
  assert.equal(badCast.ok, false);
  const okCast = CS.checkDialogueConsistency({ speakers: [{ id: 'fallen_old', flashback: true }, { id: 'hero', flashback: false }], characters: s.characters, buriedIds: s.buriedRecruitIds });
  assert.equal(okCast.ok, true);

  const pendingEnd = CS.buildEndgameSummary(s, { finalBattleWon: true, finalDelivery: null });
  assert.equal(pendingEnd.phase, 'delivery_pending', 'final blow and final delivery stay separate');
  const cleared = CS.buildEndgameSummary({ ...s, completed: 12, qualitySCount: 4 }, { finalBattleWon: true, finalDelivery: { outcome: 'late', quality: 'S', hours: 9, deadline: 8 }, facilitiesUnlocked: ['guild', 'inn'], rescuedCount: 2 });
  assert.equal(cleared.phase, 'cleared');
  assert.equal(cleared.continueWorld, true);
  assert.equal(cleared.worldlineInheritance, 'HOLD', 'V017-69 stays HOLD');
  assert(cleared.cast.flashbacks.some(f => f.id === 'fallen_old'));
  assert(!cleared.cast.alive.some(a => a.id === 'fallen_old'));

  const rec1 = CS.commitClearRecord({ ...s, completed: 12 }, { recordId: 'clear-1', summary: cleared });
  assert.equal(rec1.added, true);
  assert.equal(rec1.state.gold, s.gold, 'clear record adds no duplicate gold');
  assert.equal(rec1.state.partyRP, s.partyRP, 'clear record adds no duplicate RP');
  const rec2 = CS.commitClearRecord(rec1.state, { recordId: 'clear-1', summary: cleared });
  assert.equal(rec2.added, false, 'idempotent clear record');

  console.log('PASS part B: cycle-story.cjs (offer branch, road choice, bonds, job link, inn talk, detour, dialogue check, 4C endgame)');
}
