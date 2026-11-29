'use strict';
const assert = require('node:assert/strict');
const C = require('./campaign');
const B = require('./campaign-battle');
const id = 'outpost-recon';
const resume = s => C.deserialize(C.serialize(s));

function start() {
  const s = C.create();
  assert(!C.board(s).some(q => q.id === id));
  s.bridgeDefenseCompleted = true;
  s.location = 'south';
  assert(C.depart(s, 'bridge_outpost'));
  assert(C.accept(s, id));
  assert(!s.activeQuest.cargoItemId);
  return resume(s);
}

function win(s) {
  assert(C.begin(s), C.validate(s).error);
  const b = s.battle;
  for (let n = 0; !b.result && n < 240; n++) {
    const a = b.units.find(u => u.id === b.actor);
    let {kind, target} = B.chooseAction(b, a);
    if (a.job === 'job_porter') {
      const forward = [...B.paths(b, a, B.moveReach(a)).keys()].filter(p => p%10 > a.pos%10 && B.legal(b, 'action_move', p)).sort((p,q) => q%10-p%10);
      kind = forward.length ? 'action_move' : 'action_defend';target = forward[0] ?? null;
    }
    assert(C.act(s,kind,target));
  }
  assert(b.result && !b.failure);
  assert(C.finishBattle(s));
}

for (const first of ['safe','short']) for (const second of [null,'safe','short']) {
  let s = start();
  const before = s.worldTime, cash = s.gold, rp = s.partyRP || 0;
  const timing = C.view(s).travelTiming;
  assert(C.travel(s, first, () => .25));
  if (first === 'short') {
    const probe=resume(s);
    assert(C.begin(probe));
    const b=probe.battle,medic=b.units.find(u=>u.id===b.reconMedicId),front=b.units.find(u=>u.id==='enemy-scout');
    assert.equal(B.activeSkill(medic),'skill_heal');assert.equal(medic.mp,B.skillCost(medic));
    front.pos=25;medic.pos=26;medic.hp=medic.max-50;front.hp=front.max-29;
    const healing=()=>B.chooseAction(b,medic).kind==='action_skill';
    assert(!healing(),'does not heal self or a lightly wounded scout');
    front.hp--;assert(healing());assert.equal(B.chooseAction(b,medic).target,front.id);
    front.pos=29;assert(!healing(),'cannot treat a distant scout');
    front.pos=25;medic.mp=0;assert(!healing(),'no second heal');
    assert.equal(s.battle.standardBearerId,undefined);
    assert.equal(s.battle.units.filter(u=>u.side==='enemy').length,2);
    win(s);
  }
  s = resume(s);
  assert.equal(s.phase,'camp');
  assert(!C.rest(s));
  if (second) {
    assert(C.onward(s));assert(C.travel(s, second, () => .25));
    assert.equal(s.battle.units.filter(u=>u.side==='enemy').length,second === 'safe' ? 1 : 3);
    if(second==='short'){
      const battle=resume(s).battle;
      const bearer=battle.units.find(u=>u.id===battle.standardBearerId);
      const guard=battle.units.find(u=>u.id==='enemy-guard');
      assert.equal(bearer.name,'旗持ち（仮）');
      assert.deepEqual(battle.units.filter(u=>B.standardDefense(battle,u)>0).map(u=>u.id),[guard.id]);
      const hit=power=>{
        const before=guard.hp;
        B.receive(battle,guard,power,false);
        return before-guard.hp;
      };
      const raw=guard.def+20;
      assert.equal(hit({physical:raw}),16);
      const magic=hit({fire:12});
      guard.pos++; // A diagonal cell is outside the standard.
      assert.equal(hit({physical:raw}),20);
      assert.equal(hit({fire:12}),magic);
      guard.pos--;
      assert.equal(hit(raw),16);
      bearer.hp=0;
      assert.equal(hit(raw),20);
    }else assert.equal(s.battle.standardBearerId,undefined);
    win(s);s=resume(s);assert(!C.onward(s));
  }
  assert.equal(s.outpostReconFull,undefined);
  assert.equal(s.gold,cash);
  assert.equal(s.partyRP || 0,rp);
  const reports = second ? 2 : 1, returnHours = C.view(s).returnHours;
  assert.equal(returnHours,timing[first]+(second ? timing[second] : 0));
  assert(C.turnBack(s));
  assert.equal(s.worldTime-before,2*returnHours+Number(first==='short')+Number(!!second));
  assert.equal(s.result.gold,90*reports);assert.equal(s.result.rp,60*reports);
  const oldReceipt=resume(s);
  delete oldReceipt.outpostReconFull;
  oldReceipt.history=[];
  assert.equal(resume(oldReceipt).outpostReconFull===true,reports===2);
  s=resume(s);assert(!C.turnBack(s));assert(C.acknowledge(s));assert(!C.accept(s,id));
  assert.equal(C.shop(s).some(g=>g.id==='outpost-recon-boots'),reports===2);
  if(first==='safe' && second==='safe'){
    const old=resume(s);
    delete old.outpostReconFull;
    assert.equal(resume(old).outpostReconFull,true);
    old.history=[];
    assert.equal(resume(old).outpostReconFull,undefined);
    s.history=[];
    assert.equal(resume(s).outpostReconFull,true);
  }
  assert(C.depart(s,'south'));assert(C.depart(s,'bridge_outpost'));
}
const retry = start();
assert(C.travel(retry,'safe'));assert(C.onward(retry));assert(C.travel(retry,'short',()=>.25));
const elapsed = retry.worldTime;
assert(C.retreat(retry));assert.equal(retry.worldTime,elapsed);assert.equal(retry.result.gold,0);
assert(C.acknowledge(retry));assert(C.accept(retry,id));assert.equal(retry.journey.stage,0);
const solo = C.create({returningPlayer:false});
assert(C.createPlayer(solo, {job:'job_porter', race:'human', sex:'female', name:'ユノ'}));
solo.bridgeDefenseCompleted = true;
solo.location = 'south';
assert(C.depart(solo,'bridge_outpost'));
assert(C.accept(solo,id));
assert(C.travel(solo,'safe'));
assert(C.onward(solo));
assert(C.travel(solo,'short',()=>.25));
assert(C.deploy(solo,solo.playerProfile.memberId,24));
assert(C.begin(solo));
while (!solo.battle.result) assert(C.act(solo,'action_defend',null));
assert(C.finishBattle(solo));
assert(solo.result.playerDeath);
assert(!C.acknowledge(solo));
console.log('Recon: both first routes, both deeper patrols, return hours, settlement, resume and retry passed.');

// A mage can interrupt the medic from beyond the wooden staff's attack reach.
{
  const s=C.create(), staff='mana-unravel-staff', mage='character_merina';
  s.bridgeDefenseCompleted=true;s.location='bridge_outpost';
  assert(!C.eligibility(s,'character_mirei',staff).ok);
  const before=s.gold;assert(C.buyGear(s,mage,staff,'rightHand'));assert.equal(s.gold,before-90);
  assert(C.accept(s,id));assert(C.travel(s,'short',()=>.25));assert(C.deployment_assign(s,mage,14));
  assert(C.begin(s));const b=s.battle, a=b.units.find(u=>u.id===mage), medic=b.units.find(u=>u.id===b.reconMedicId);
  while(b.actor!==mage)assert(C.act(s,'action_defend'));
  const cast='action_skill',target=medic.id;
  assert.equal(B.range(a,medic),3);assert(!B.legal(b,'action_attack',target));assert(B.legal(b,cast,target));
  assert(!B.legal(b,cast,mage));assert(!B.legalFor(b,{...a,mp:1},cast,target));
  assert(!B.inRange(a,medic.side,medic.pos+1,cast,b));
  const state=JSON.stringify(b);const preview=B.effectPreview(b,a,cast,target);
  assert.deepEqual(B.damagePreview(b,a,cast,target),[]);
  const delta=preview.find(e=>e.id===target);
  assert.deepEqual([delta.mpBefore,delta.mpAfter,delta.stopsHeal],[1,0,true]);
  assert.equal(JSON.stringify(b),state);
  const mp=a.mp,hp=medic.hp;assert(C.act(s,cast,target));
  assert.deepEqual([a.mp,medic.hp,medic.mp],[mp-2,hp,0]);
  assert(!B.legalFor(b,a,cast,target));assert.equal(resume(s).battle.units.find(u=>u.id===target).mp,0);
}
console.log('Outpost staff: job, purchase, reach, MP threshold, pure preview and saved interruption passed.');
