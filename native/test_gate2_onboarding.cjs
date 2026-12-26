'use strict';
// Gate 2-6 Sub-C verification:
// 1) First-return practice points (PRACTICE_LIMIT=3, founder-only, non-hard, Astaris:
//    Lv1=3, Lv2=1, Lv3=0; 2nd-gen=0; escort=0; preview side-effect-free; commit once across reload)
// 2) Registration book end-to-end (accept -> deliver -> receive -> register missing role ->
//    starter loadout slot parity -> reserve placement -> guild hire -> reload -> depart & deploy;
//    plus rescue grant and zero duplicate grant when already owned/registered/used)
const assert = require('node:assert/strict');
const C = require('./campaign.js');

const reload = s => C.deserialize(C.serialize(s));
const memberView = (s, id) => C.view(s).roster.find(u => u.id === id);

function makeFounder(difficulty = 'normal', returningPlayer = false) {
  const s = C.create({ returningPlayer });
  assert(C.createPlayer(s, { race: 'human', sex: 'female', job: 'job_porter', difficulty, name: 'テスト主人公', skipTutorial: true }));
  return s;
}

function finishOpeningAtEast(s, late = false) {
  const owner = s.playerProfile.memberId;
  assert(C.accept(s, 'astaris-east-0-0', owner));
  // Isolate delivery outcome from battle RNG for exact deadline boundary checks.
  s.location = 'east';
  s.activeQuest.elapsedHours = s.activeQuest.deadline + (late ? 1 : 0);
  assert(C.completeQuest(s));
  return s;
}

function returnHome(s, withCargo = false) {
  const owner = s.playerProfile.memberId;
  assert(C.acknowledge(s));
  if (withCargo) {
    const back = C.board(s).find(q => q.id === 'east-astaris-1-1');
    assert(back, 'return cargo offer available in east');
    assert(C.accept(s, back.id, owner));
    assert(C.depart(s, 'astaris'));
    s.phase = 'arrival';
    s.journey.stage = 2;
    s.journey.phase = 'delivery';
    assert(C.arrive(s));
    s.activeQuest.elapsedHours = 4;
    assert(C.completeQuest(s));
    assert(C.acknowledge(s));
  } else {
    assert(C.depart(s, 'astaris'));
    s.phase = 'arrival';
    s.journey.stage = 2;
    s.journey.phase = 'delivery';
    assert(C.arrive(s));
    assert(C.acknowledge(s));
  }
  assert.equal(s.location, 'astaris');
  assert.equal(s.phase, 'town');
  return s;
}

// --- Part 1: First-return practice points ---
{
  const makeReturnedFounder = ({ difficulty = 'normal', returningPlayer = false, withCargo = false, xp = 0, addEscort = false } = {}) => {
    const s = makeFounder(difficulty, returningPlayer);
    const hero = s.playerProfile.memberId;
    if (addEscort) assert(C.select(s, [hero, 'character_gareth']));
    finishOpeningAtEast(s, false);
    returnHome(s, withCargo);
    if (xp > 0) {
      const c = s.characters[hero];
      const level = 1 + Math.floor(xp / 100);
      c.xp = xp;
      c.level = level;
      c.statPoints = (level - 1) * 2;
      c.skillPoints = level - 1;
    }
    return reload(s);
  };

  // Lv1 = 3, Lv2 = 1, Lv3 = 0 (both without and with return cargo)
  for (const withCargo of [false, true]) {
    const lv1 = makeReturnedFounder({ withCargo, xp: 0, addEscort: !withCargo });
    const hero = lv1.playerProfile.memberId;
    assert.equal(memberView(lv1, hero).practicePoints, 3, `Lv1 withCargo=${withCargo} -> 3`);
    if (!withCargo) {
      assert.equal(memberView(lv1, 'character_gareth').practicePoints, 0, 'non-founder escort gets 0');
    }

    const lv2 = makeReturnedFounder({ withCargo, xp: 100 });
    assert.equal(memberView(lv2, hero).practicePoints, 1, `Lv2 withCargo=${withCargo} -> 1`);

    const lv3 = makeReturnedFounder({ withCargo, xp: 200 });
    assert.equal(memberView(lv3, hero).practicePoints, 0, `Lv3 withCargo=${withCargo} -> 0`);
  }

  // Hard mode = 0
  const hard = makeReturnedFounder({ difficulty: 'hard', xp: 0 });
  assert.equal(memberView(hard, hard.playerProfile.memberId).practicePoints, 0, 'hard mode gets 0');

  // 2nd-gen returning player = 0
  const gen2 = makeReturnedFounder({ returningPlayer: true, xp: 0 });
  assert.equal(memberView(gen2, gen2.playerProfile.memberId).practicePoints, 0, '2nd-gen gets 0');

  // Preview/cancel has zero side effects
  let s = makeReturnedFounder({ xp: 0 });
  const hero = s.playerProfile.memberId;
  const beforePreview = C.serialize(s);
  const tok = C.allocationToken(s, hero);
  const preview = C.growthPreview(s, hero, { str: 2, int: 0, agi: 1 }, tok, null);
  assert(preview && preview.changes.length > 0, 'growthPreview computes delta');
  assert.equal(C.serialize(s), beforePreview, 'preview leaves save unchanged');
  assert.equal(s.openingPractice, undefined);

  // UsePractice=false must reject spending un-earned points
  assert(!C.allocateBatch(s, hero, { str: 2, int: 0, agi: 1 }, tok, false));
  assert.equal(C.serialize(s), beforePreview);

  // Commit once with usePractice=true; reload cannot double-grant
  assert(C.allocateBatch(s, hero, { str: 2, int: 0, agi: 1 }, tok, true));
  assert.equal(s.openingPractice, true);
  assert.equal(s.characters[hero].statPoints, 0);
  s = reload(s);
  assert.equal(memberView(s, hero).practicePoints, 0, 'practice points gone after commit + reload');
  assert.equal(memberView(s, hero).practiceAdvanced, true);
  assert(!C.allocateBatch(s, hero, { str: 1, int: 0, agi: 0 }, C.allocationToken(s, hero), true));

  // Verify Lv3 converges to normal cumulative budget (4 total points)
  s.characters[hero].xp = 200;
  s.characters[hero].level = 3;
  // Re-run gainXp path cleanly from Lv1->Lv3 on a fresh state with openingPractice=true
  let conv = makeReturnedFounder({ xp: 0 });
  const ch = conv.playerProfile.memberId;
  assert(C.allocateBatch(conv, ch, { str: 3, int: 0, agi: 0 }, C.allocationToken(conv, ch), true));
  conv.characters[ch].xp = 0;
  conv.characters[ch].level = 1;
  // Reaching Lv2 grants 0 extra; reaching Lv3 grants +1 (total earned = 4)
  const lv2State = makeReturnedFounder({ xp: 100 });
  const c2 = lv2State.playerProfile.memberId;
  assert.equal(lv2State.characters[c2].statPoints, 2);
  assert.equal(memberView(lv2State, c2).practicePoints, 1);
  assert(C.allocateBatch(lv2State, c2, { str: 3, int: 0, agi: 0 }, C.allocationToken(lv2State, c2), true));
  assert.equal(lv2State.characters[c2].statPoints, 0);
  const allocSum = Object.values(lv2State.characters[c2].allocations).reduce((a, b) => a + b, 0);
  assert.equal(allocSum, 3, 'Lv2 with practice advance totals 3 allocated');
  // Simulate gaining +100 XP (Lv2 -> Lv3) using normal campaign validate rule
  lv2State.characters[c2].xp = 200;
  lv2State.characters[c2].level = 3;
  lv2State.characters[c2].statPoints = 1;
  lv2State.characters[c2].skillPoints = 2;
  assert.equal(C.validate(reload(lv2State)).ok, true, 'Lv3 with openingPractice validates at cumulative 4 points');

  // Cannot use practice outside Astaris
  let away = makeFounder();
  const ah = away.playerProfile.memberId;
  finishOpeningAtEast(away, false);
  assert(C.acknowledge(away));
  assert.equal(away.location, 'east');
  assert.equal(memberView(away, ah).practicePoints, 0, 'east town offers 0 practice points');

  console.log('PASS part 1: first-return practice points boundaries');
}

// --- Part 2: Registration book end-to-end & no duplicate rescue ---
{
  const plan = { name: 'ミレイ新', race: 'human', job: 'job_scout', sex: 'female', voiceKey: 'recruit-guard-human-male' };
  const regId = 'character_rio_registered';

  let s = makeFounder();
  const hero = s.playerProfile.memberId;
  finishOpeningAtEast(s, false);
  assert.equal(s.result.registrationReward, true);
  assert.equal(s.registrationBook, true);

  // Check starter loadout preview parity via rosterMemberView.equipmentSlots (used by character_creator.gd)
  const stockView = memberView(s, 'character_rio');
  const armorIds = stockView.equipmentSlots
    .filter(e => ['leftHand', 'head', 'upperBody', 'lowerBody', 'feet'].includes(e.slot) && !e.id.startsWith('empty-') && e.occupiedBy === null)
    .map(e => e.id);
  const accIds = stockView.equipmentSlots
    .filter(e => ['accessory1', 'accessory2'].includes(e.slot) && !e.id.startsWith('empty-') && e.occupiedBy === null)
    .map(e => e.id);
  assert(armorIds.length >= 2, 'stock scout exposes non-empty armor slots');
  assert(accIds.length >= 1, 'stock scout exposes non-empty accessory slots');

  // Cannot register in town outside Astaris (east); can register directly on result screen
  assert(C.acknowledge(s));
  s = reload(s);
  assert.equal(s.registrationBook, true);
  assert.equal(s.missedBook, undefined);
  assert.equal(s.location, 'east');
  assert(!C.registerMember(s, plan), 'cannot register in east town');

  // Return home to register missing role in Astaris guild (consumes book once, sits in reserve)
  assert(C.depart(s, 'astaris'));
  s.phase = 'arrival'; s.journey.stage = 2; s.journey.phase = 'delivery';
  assert(C.arrive(s)); assert(C.acknowledge(s));
  assert.equal(s.location, 'astaris');
  assert(C.registerMember(s, plan));
  assert.equal(s.registrationBook, undefined);
  assert.equal(s.bookUsed, true);
  assert(!s.selected.includes(regId), 'registered member starts in guild reserve, not active squad');
  assert(!C.registerMember(s, { ...plan, race: 'elf', job: 'job_mage', name: '別' }), 'cannot register twice');

  // Verify actual registered member matches stock equipmentSlots preview
  const regView = memberView(s, regId);
  const regArmorIds = regView.equipmentSlots
    .filter(e => ['leftHand', 'head', 'upperBody', 'lowerBody', 'feet'].includes(e.slot) && !e.id.startsWith('empty-') && e.occupiedBy === null)
    .map(e => e.id);
  const regAccIds = regView.equipmentSlots
    .filter(e => ['accessory1', 'accessory2'].includes(e.slot) && !e.id.startsWith('empty-') && e.occupiedBy === null)
    .map(e => e.id);
  assert.deepEqual(regArmorIds, armorIds, 'registered armor slots match starter preview');
  assert.deepEqual(regAccIds, accIds, 'registered accessory slots match starter preview');
  assert.equal(regView.weaponName, stockView.weaponName, 'registered weapon matches starter preview');

  // Hire into squad -> reload -> depart & deploy
  assert(C.select(s, [hero, regId]));
  s = reload(s);
  assert(s.selected.includes(regId), 'registered member stays in squad after reload');
  assert(C.depart(s, 'east'));
  assert(C.travel(s, 'short', () => 0.25));
  assert.equal(s.phase, 'deployment');
  assert(s.battle.units.some(u => u.id === regId && u.name === plan.name), 'registered member deploys to battle');

  // Late opening triggers missedBook; subsequent on-time deadline=6,weight=3 awards rescue once;
  // repeating another qualifying contract when owned/used must NOT double-grant.
  const Context = require('./packing-context.cjs');
  const rescue = makeFounder();
  finishOpeningAtEast(rescue, true);
  assert.equal(rescue.registrationBook, undefined);
  assert.equal(rescue.missedBook, true);
  assert(C.acknowledge(rescue));
  rescue.location = 'astaris';
  const qual = C.board(rescue).find(q => q.deadline === 6 && q.weight === 3 && /^[a-z]+-[a-z]+-\d+-\d+$/.test(q.id));
  if (qual) {
    assert(C.accept(rescue, qual.id, rescue.playerProfile.memberId));
    rescue.location = qual.to;
    rescue.activeQuest.elapsedHours = 6;
    assert(C.completeQuest(rescue));
    assert.equal(rescue.registrationBook, true, 'rescue grant triggers once after missedBook');
    assert.equal(rescue.result.registrationReward, true);
    assert.equal(rescue.missedBook, undefined);
    // Already holding the book must NOT award again on another qualifying delivery
    rescue.result = {};
    Context.book(rescue, { id: qual.id, deadline: 6, weight: 3 }, false);
    assert.equal(rescue.result.registrationReward, undefined, 'no duplicate rescue reward when book owned');
  } else {
    const q = { id: 'astaris-west-1-0', deadline: 6, weight: 3 };
    rescue.result = {};
    Context.book(rescue, q, false);
    assert.equal(rescue.registrationBook, true, 'rescue grant triggers once after missedBook');
    assert.equal(rescue.result.registrationReward, true);
    assert.equal(rescue.missedBook, undefined);
    rescue.result = {};
    Context.book(rescue, q, false);
    assert.equal(rescue.result.registrationReward, undefined, 'no duplicate rescue reward when book owned');
  }
  assert(C.registerMember(rescue, plan));
  rescue.result = {};
  Context.book(rescue, { id: 'astaris-west-1-0', deadline: 6, weight: 3 }, false);
  assert.equal(rescue.registrationBook, undefined, 'no rescue grant after book used');
  assert.equal(rescue.result.registrationReward, undefined, 'no rescue reward after book used');

  // Verify `openingPractice` cannot be applied on Lv3 or twice via validate()
  const badLv3 = makeFounder();
  finishOpeningAtEast(badLv3, false);
  returnHome(badLv3, false);
  const bh = badLv3.playerProfile.memberId;
  badLv3.characters[bh].xp = 200;
  badLv3.characters[bh].level = 3;
  badLv3.characters[bh].statPoints = 4;
  badLv3.characters[bh].skillPoints = 2;
  assert.equal(C.allocateBatch(badLv3, bh, { str: 1, int: 0, agi: 0 }, C.allocationToken(badLv3, bh), true), true);
  assert.equal(badLv3.openingPractice, undefined, 'Lv3 spending earned points does not set openingPractice');

  console.log('PASS part 2: registration book E2E, starter slot parity & no duplicate rescue');
}
