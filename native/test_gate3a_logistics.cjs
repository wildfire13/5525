'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js');
const Clock=require('./party-clock.cjs');
const D=C.desk;
const T='character_teo',Y='character_yuno',A='party-1',B='party-2';

function makeTwoSquads(){
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  assert(C.tutorialAction(s,'intro_done'));
  const P=s.selected[0];
  const run=(cmd,...args)=>assert(D.run(s,cmd,D.view(s).key,...args),cmd);
  run('split',T);
  return {s,P,run};
}

{
  // 1. Road crossing linkup: opposite direction on same edge fires ONCE, pass/link idempotent, zero side effect on view.
  const {s}=makeTwoSquads();
  // Put party-1 in astaris moving -> east (4h), party-2 in east moving -> astaris (4h).
  s.location='astaris';
  assert(C.accept(s,'astaris-east-0-0',s.selected[0]));
  s.dispatch.parties[1].location='east';
  s.dispatch.parties[0].order={kind:'move',to:'east',duration:4,done:0,stops:[]};
  s.dispatch.parties[1].order={kind:'move',to:'astaris',duration:4,done:0,stops:[]};
  const beforeView=C.serialize(s);
  assert(Clock.elapse(s,2)===undefined); // crosses at midpoint (u: 0->0.5 vs 1->0.5)
  const linkEvt=s.dispatch.parties[0].pending.find(e=>e.kind==='linkup');
  assert(linkEvt,'expected linkup event on opposite-direction crossing');
  assert.equal(linkEvt.edge,'astaris<->east');
  // Viewing linkup preview must have zero side effects.
  const snapAtEvt=C.serialize(s);
  const v=D.view(s);
  assert(v.linkupPreview);
  assert.equal(v.linkupPreview.parties.length,2);
  assert.equal(C.serialize(s),snapAtEvt);
  // Save & reload preserves linkup event cleanly.
  const reloaded=C.deserialize(C.serialize(s));
  assert.ok(reloaded.dispatch.parties[0].pending.some(e=>e.kind==='linkup'&&e.meetingId===linkEvt.meetingId));
  // Resolve with 'link': records meetingId, reduces party-1 remaining duration by 1, worldTime unchanged.
  const clockAtLink=reloaded.worldTime;
  const durBefore=reloaded.dispatch.parties[0].order.duration;
  assert(D.run(reloaded,'respond',D.view(reloaded).key,A,linkEvt.id,'link'));
  assert.equal(reloaded.worldTime,clockAtLink);
  assert.equal(reloaded.dispatch.parties[0].order.duration,durBefore-1);
  assert.ok(reloaded.dispatch.linkups.includes(linkEvt.meetingId));
  // Advance further: same meetingId MUST NOT re-fire.
  Clock.elapse(reloaded,1);
  assert.equal(reloaded.dispatch.parties[0].pending.filter(e=>e.kind==='linkup').length,0);
  // Reload after link: still valid & idempotent.
  assert(C.validate(C.deserialize(C.serialize(reloaded))).ok);
  console.log('PASS 3-2 linkup: opposite crossing fires once, zero-cost preview, link & reload idempotent');
}

{
  // 2. Non-crossing / different-edge / arrived-stationary cases DO NOT fire linkup; 'pass' gives zero effect.
  const {s}=makeTwoSquads();
  // Different edges
  s.location='astaris';
  s.dispatch.parties[1].location='astaris';
  s.dispatch.parties[0].order={kind:'move',to:'east',duration:4,done:0,stops:[]};
  s.dispatch.parties[1].order={kind:'move',to:'west',duration:4,done:0,stops:[]};
  Clock.elapse(s,2);
  assert.equal(s.dispatch.parties[0].pending.filter(e=>e.kind==='linkup').length,0);

  // One stationary (arrived), other moving along same edge
  s.dispatch.parties[0].order=null;
  s.dispatch.parties[1].location='east';
  s.dispatch.parties[1].order={kind:'move',to:'astaris',duration:4,done:0,stops:[]};
  Clock.elapse(s,2);
  assert.equal(s.dispatch.parties[0].pending.filter(e=>e.kind==='linkup').length,0);

  // Pass choice: records meetingId, zero duration change.
  const s2=makeTwoSquads().s;
  s2.location='astaris';
  s2.dispatch.parties[1].location='east';
  s2.dispatch.parties[0].order={kind:'move',to:'east',duration:4,done:0,stops:[]};
  s2.dispatch.parties[1].order={kind:'move',to:'astaris',duration:4,done:0,stops:[]};
  Clock.elapse(s2,2);
  const ev=s2.dispatch.parties[0].pending.find(e=>e.kind==='linkup');
  assert(ev);
  const d0=s2.dispatch.parties[0].order.duration;
  const d1=s2.dispatch.parties[1].order.duration;
  assert(D.run(s2,'respond',D.view(s2).key,A,ev.id,'pass'));
  assert.equal(s2.dispatch.parties[0].order.duration,d0);
  assert.equal(s2.dispatch.parties[1].order.duration,d1);
  assert.ok(s2.dispatch.linkups.includes(ev.meetingId));
  console.log('PASS 3-2 linkup: different-edge/stationary ignored, pass has zero effect');
}

{
  // 3. Role summary, sole-porter block hint, blockedReason, joinPolicy (no auto-teleport).
  const {s,P}=makeTwoSquads();
  const v=D.view(s);
  const p1=v.parties[0];
  assert.equal(p1.roleSummary.porters,1);
  assert.equal(p1.blockedReason,null);
  const sole=p1.assignDetails.find(x=>x.id===P);
  assert.equal(sole.allowed,false);
  assert.ok(sole.blocked);
  // joinPolicy never auto-teleports to another city.
  const localJoin=D.joinPolicy(s,'astaris','character_mirei');
  assert.equal(localJoin.action,'join_squad');
  assert.equal(localJoin.autoTeleport,false);
  const remoteStandby=D.joinPolicy(s,'north','character_mirei');
  assert.equal(remoteStandby.action,'standby_local');
  assert.equal(remoteStandby.targetPartyId,null);
  assert.equal(remoteStandby.autoTeleport,false);
  console.log('PASS 3-2: roleSummary, sole-porter block hint, joinPolicy no auto-teleport');
}

{
  // 4. Gate 3A (X20): townCredit separate from partyRP, base gear at credit 0, north-silver cap 1->2, 3-option comparison, season survival.
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  const P=s.selected[0];
  s.partyRP=15;
  assert.equal(C.townCreditOf(s,'north'),0);
  assert.equal(C.northSilverLimit(s),1);
  // Base shop gear unlocked at townCredit === 0
  s.location='east';
  const eastShop=C.shop(s);
  assert(eastShop.some(g=>g.id==='sword-wood'));
  // Compare 3 options with NO stock & credit 0 (side-effect free): ALL 3 evaluate the SAME finished gear.
  s.location='north';
  const beforeCmp=C.serialize(s);
  const cmp0=C.logisticsComparison(s,'armor-silver-1');
  assert.equal(C.serialize(s),beforeCmp);
  assert.equal(cmp0.targetGear.id,'armor-silver-1');
  assert.equal(cmp0.targetGear.price,190);
  assert.equal(cmp0.options.length,3);
  assert.equal(cmp0.options.find(o=>o.id==='handDown').available,false);
  assert.equal(cmp0.options.find(o=>o.id==='directBuy').price,190);
  assert.equal(cmp0.options.find(o=>o.id==='directBuy').shopTown,'west');
  assert.equal(cmp0.options.find(o=>o.id==='directBuy').available,false); // 180G < 190G
  s.gold=220;
  const cmpBow=C.logisticsComparison(s,'bow-silver-2');
  assert.equal(cmpBow.options.find(o=>o.id==='directBuy').price,215);
  assert.equal(cmpBow.options.find(o=>o.id==='directBuy').available,true);
  assert.equal(cmpBow.options.find(o=>o.id==='contractDelivery').available,true);
  // Bulk purchase >1 blocked at credit 0
  assert(!C.buyNorthSilver(s,P,2));
  assert(C.buyNorthSilver(s,P,1));
  assert.equal(s.characters[P].inventory['north-silver'],1);
  assert(C.validate(C.deserialize(C.serialize(s))).ok);
  // Holding ONLY raw north-silver MUST NOT make finished armor-silver-1 handDown available!
  const cmpRawOnly=C.logisticsComparison(s,'armor-silver-1');
  assert.equal(cmpRawOnly.silverOwned,1);
  assert.equal(cmpRawOnly.gearOwned,0);
  assert.equal(cmpRawOnly.options.find(o=>o.id==='handDown').available,false);
  // Once actual finished armor-silver-1 exists in warehouse, handDown becomes available with holders!
  s.warehouse['armor-silver-1']=1;
  const cmp1=C.logisticsComparison(s,'armor-silver-1');
  assert.equal(cmp1.options.find(o=>o.id==='handDown').available,true);
  assert.equal(cmp1.options.find(o=>o.id==='handDown').holders[0].ownerId,'warehouse');
  // Raising north townCredit to 2 raises cap to 2 while leaving partyRP unchanged.
  assert(C.addTownCredit(s,'north',2));
  assert.equal(C.townCreditOf(s,'north'),2);
  assert.equal(s.partyRP,15);
  assert.equal(C.northSilverLimit(s),2);
  s.gold=200;
  assert(C.buyNorthSilver(s,P,2));
  assert.equal(s.characters[P].inventory['north-silver'],3);
  // Normal advance stops cleanly at opposite-direction 4h crossing (tCross = 2, NOT 4)!
  {
    const cross=makeTwoSquads().s;
    cross.location='astaris';
    assert(C.accept(cross,'astaris-east-0-0',cross.selected[0]));
    cross.dispatch.parties[1].location='east';
    cross.dispatch.parties[0].order={kind:'move',to:'east',duration:4,done:0,stops:[]};
    cross.dispatch.parties[1].order={kind:'move',to:'astaris',duration:4,done:0,stops:[]};
    assert(C.dispatch.advance(cross));
    assert.equal(cross.worldTime,2,'normal advance must stop at tCross=2');
    const ev=cross.dispatch.parties[0].pending.find(e=>e.kind==='linkup');
    assert(ev,'linkup event emitted at tCross');
    assert(D.run(cross,'respond',D.view(cross).key,A,ev.id,'link'));
    assert.equal(cross.dispatch.parties[0].order.duration,3);
    assert.equal(cross.activeQuest.linkupQualityGuard,true);
    assert(C.validate(C.deserialize(C.serialize(cross))).ok);
  }
  // Accepted quest survives advancing worldTime across season boundaries (+72h).
  s.location='astaris';
  const qid=C.board(s)[0].id;
  assert(C.accept(s,qid,P));
  const tBefore=s.worldTime;
  assert.equal(typeof C.tickWorld(s,72),'number');
  assert.equal(s.worldTime,tBefore+72);
  assert.equal(s.activeQuest.id,qid);
  assert(C.validate(C.deserialize(C.serialize(s))).ok);
  console.log('PASS 3A X20: townCredit vs RP, base gear unlocked, north-silver cap 1->2, 3-option compare, contract survives +72h');
}

{
  // 5. Hook validation for Sub-A (freightRepaired boolean on battle)
  const s=C.create();
  assert(C.depart(s,'east'));
  assert(C.travel(s,'short',()=>0));
  s.battle.freightRepaired=true;
  assert(C.validate(s).ok);
  s.battle.freightRepaired='invalid';
  assert(!C.validate(s).ok);
  console.log('PASS 3B hook: campaign.validate() accepts boolean freightRepaired only');
}
