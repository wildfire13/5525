'use strict';
const assert = require('node:assert/strict');
const C = require('../campaign.js');
const B = require('../campaign-battle.js');
const D = require('../squad-dispatch.cjs');

const east = ['character_mirei','character_shion','character_yuno'];
const west = ['character_rio','character_merina','character_teo'];
const eastQuest = 'astaris-east-0-0';
const westQuest = 'astaris-west-0-1';

function prepare(seed, simultaneous = false, eastPotions = 1) {
  const c = C.deserialize(seed);
  assert.equal(c.worldTime,0); assert.equal(c.location,'astaris');
  assert.equal(C.inventoryTotals(c).potion,0);
  assert(C.select(c,[...east,...west]));
  // Two issued trial supplies at headquarters. Only transfers using the game's inventory rules follow.
  c.characters.character_teo.inventory.potion = 2;
  if (eastPotions) {
    const args=['character_teo','potion','transfer','character_mirei',eastPotions,null];
    const quote=C.inventoryQuote(c,...args);
    assert(quote.ok,quote.reason); assert(C.inventoryAction(c,...args,quote.token));
  }
  return D.create(c, [
    {members:east,carrier:'character_yuno',quest:eastQuest,departAt:0},
    {members:west,carrier:'character_teo',quest:westQuest,departAt:simultaneous?0:1}
  ]);
}

// One legal move in the ordinary native battle. The porter tries to cross the board.
function battleAction(c) {
  const b=c.battle, actor=b.units.find(u=>u.id===b.actor);
  if(actor.job==='job_porter'){
    const forward=[...B.paths(b,actor,B.moveReach(actor)).keys()]
      .filter(p=>p%10>actor.pos%10 && B.legal(b,'action_move',p)).sort((a,z)=>z%10-a%10);
    if(forward.length) return ['action_move',forward[0]];
  }
  const {kind,target}=B.chooseAction(b,actor);
  return [kind,target??null];
}
function win(c) {
  const porter=c.selected.find(id=>B.recruitRoster.some(r=>r.id===id && r.job==='job_porter'));
  assert(C.deploy(c,porter,43));
  assert(C.begin(c));
  for(let i=0;!c.battle.result && i<400;i++) assert(C.act(c,...battleAction(c)));
  assert(c.battle.result && !c.battle.failure,'戦闘を突破できませんでした');
  assert(C.finishBattle(c)); assert.notEqual(c.phase,'result','護送に失敗しました');
}
function simultaneous(seed) {
  const trial=prepare(seed,true);
  for(const squad of trial.squads){
    const c=squad.campaign;
    assert(C.accept(c,squad.quest,squad.carrier)); assert(C.depart(c,c.activeQuest.to));
    squad.acceptedAt=0;
    const checkpoint=structuredClone(c);
    assert(C.travel(checkpoint,'short',()=>0.25)); win(checkpoint); assert(C.onward(checkpoint));
    if(squad.quest===eastQuest){
      assert(C.travel(checkpoint,'short',()=>0.25)); win(checkpoint);
      assert.equal(checkpoint.phase,'arrival');
    } else assert(C.view(checkpoint).crateCrisis);
    // Only this synthetic save compresses the lead-in. Regular dispatch always uses actual travel and combat time.
    checkpoint.worldTime=2; checkpoint.hours=2; checkpoint.journey.hours=2;
    squad.next={kind:'motion',at:2,campaign:checkpoint};
  }
  return D.deserialize(D.serialize(trial));
}
function prepareEastMeeting(seed, simultaneous = false, eastPotions = 1) {
  const c = C.deserialize(seed);
  assert.equal(c.worldTime,0); assert.equal(c.location,'astaris');
  assert.equal(C.inventoryTotals(c).potion,0);
  assert(C.select(c,[...east,...west]));
  c.characters.character_teo.inventory.potion = 2;
  if (eastPotions) {
    const args=['character_teo','potion','transfer','character_mirei',eastPotions,null];
    const quote=C.inventoryQuote(c,...args);
    assert(quote.ok,quote.reason); assert(C.inventoryAction(c,...args,quote.token));
  }
  return D.create(c, [
    {members:east,carrier:'character_yuno',quest:eastQuest,departAt:0},
    {members:west,carrier:'character_teo',quest:'standalone-kiln',departAt:simultaneous?0:1}
  ]);
}
module.exports={prepare,prepareEastMeeting,simultaneous,battleAction,eastQuest,westQuest};
