'use strict';
// Gate 4A / 4C integration verification for native/east-contracts.cjs + cycle-story + workshop contracts.
const assert = require('node:assert/strict');
const East = require('./east-contracts.cjs');
const W = require('./workshop.cjs');
const CS = require('./cycle-story.cjs');

// 1. east-contracts.offerBranch: strictly same-squad only
{
  const s = {
    selected: ['hero', 'escort'],
    buriedRecruitIds: [],
    characters: {
      hero: { id: 'hero', job: 'job_porter', hp: 100 },
      escort: { id: 'escort', job: 'job_warrior', hp: 140 },
      other_str: { id: 'other_str', job: 'job_warrior', hp: 140 },
    },
  };
  const statsOf = c => (c.id === 'escort' ? { str: 16, speed: 10 } : c.id === 'other_str' ? { str: 18, speed: 10 } : { str: 12, speed: 12 });
  const bridgePass = East.offerBranch(s, { id: 'astaris-east-0-2' }, statsOf);
  assert.equal(bridgePass.matched, true);
  assert.equal(bridgePass.matchedMemberId, 'escort');
  assert.equal(bridgePass.branchTag, 'brace-ready');

  const rushFail = East.offerBranch(s, { id: 'astaris-east-0-0' }, statsOf);
  assert.equal(rushFail.matched, false);
  assert.equal(rushFail.sameSquadOnly, true);

  // Removing escort: other_str in another squad must NOT satisfy party-1 check
  const noEscort = { ...s, selected: ['hero'] };
  assert.equal(East.offerBranch(noEscort, { id: 'astaris-east-0-2' }, statsOf).matched, false);
}

// 2. east-contracts.namedFollowUp: active only when completed & person alive/unburied
{
  assert.equal(East.namedFollowUp({ characters: {} }), null, 'no sequel before eastContract');
  const alive = East.namedFollowUp({
    eastContract: 'rush',
    lastEscortId: 'gareth',
    characters: { gareth: { id: 'gareth', name: 'ガレス', job: 'job_warrior', hp: 100 } },
    buriedRecruitIds: [],
  });
  assert(alive && alive.namedPersonName === 'ガレス' && alive.briefingShownBeforeAccept === true);

  const buried = East.namedFollowUp({
    eastContract: 'rush',
    lastEscortId: 'gareth',
    characters: { gareth: { id: 'gareth', name: 'ガレス', job: 'job_warrior', hp: 0, buried: true } },
    buriedRecruitIds: ['gareth'],
  });
  assert.equal(buried, null, 'fallen/buried escort must not issue active sequel quest');

  const npc = East.namedFollowUp({ eastContract: 'bridge', characters: {}, buriedRecruitIds: [] });
  assert(npc && npc.namedPersonName === 'リタ' && npc.destination === 'east');
}

// 3. Cross-module read-only fallback contract check (missing keys never throw)
{
  assert.equal(W.validateWorkshopState({}).ok, true);
  assert.equal(CS.innTalkPair({ paused: false, parties: [] }).available, false);
  assert.equal(East.offerBranch({ selected: [], characters: {} }, null, () => ({})), null);
  console.log('PASS test_gate4_integration.cjs: east-contracts offerBranch/namedFollowUp & safe fallbacks');
}
