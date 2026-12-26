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
  // Holding ONLY raw north-silver at North MUST NOT make finished armor-silver-1 handDown available
  // AND MUST NOT be pooled into usableSilver at stationary Astaris workshop!
  const cmpRawOnly=C.logisticsComparison(s,'armor-silver-1');
  assert.equal(cmpRawOnly.silverOwned,1);
  assert.equal(cmpRawOnly.usableSilver,0);
  assert.equal(cmpRawOnly.remoteSilver,1);
  assert.equal(cmpRawOnly.remoteOrMovingSilver,1);
  assert.equal(cmpRawOnly.gearOwned,0);
  assert.equal(cmpRawOnly.options.find(o=>o.id==='handDown').available,false);
  assert.equal(cmpRawOnly.options.find(o=>o.id==='contractDelivery').materialNeeded,1);
  // While at 'north', armor-silver-1 in Astaris warehouse is a REMOTE holder (NOT 0h / リスクなし).
  s.warehouse['armor-silver-1']=1;
  const cmpRemote=C.logisticsComparison(s,'armor-silver-1');
  const hdRemote=cmpRemote.options.find(o=>o.id==='handDown');
  assert.equal(hdRemote.available,false);
  assert.equal(hdRemote.localCount,0);
  assert.equal(hdRemote.remoteCount,1);
  assert.equal(hdRemote.remoteHolders[0].ownerId,'warehouse');
  assert.equal(hdRemote.remoteHolders[0].town,'astaris');
  assert.ok(hdRemote.hours>0,'remote warehouse holder must not report 0h');
  assert.notEqual(hdRemote.risk,'なし');
  // At stationary 'astaris', warehouse armor-silver-1 is a LOCAL holder (available:true, 0h, リスクなし).
  s.location='astaris';
  const cmp1=C.logisticsComparison(s,'armor-silver-1');
  const hdLocal=cmp1.options.find(o=>o.id==='handDown');
  assert.equal(hdLocal.available,true);
  assert.equal(hdLocal.localCount,1);
  assert.equal(hdLocal.hours,0);
  assert.equal(hdLocal.risk,'なし');
  assert.equal(hdLocal.localHolders[0].ownerId,'warehouse');
  // Target member equip eligibility check: low-STR target cannot use armor-silver-1 immediately.
  const lowStrId=Object.keys(s.characters).find(id=>C.stats(s.characters[id]).str<12);
  assert.ok(lowStrId,'expected a low-STR character (<12) to test eligibility');
  const cmpInelig=C.logisticsComparison(s,{targetItemId:'armor-silver-1',targetId:lowStrId});
  const hdInelig=cmpInelig.options.find(o=>o.id==='handDown');
  assert.equal(hdInelig.targetEligible,false);
  assert.equal(hdInelig.available,false);
  // Moving squad holding armor-silver-1 & north-silver MUST be tracked in movingHolders / movingSilver (NOT usableSilver / 0h).
  {
    const mv=makeTwoSquads().s;
    mv.characters[T].inventory['armor-silver-1']=1;
    mv.characters[T].inventory['north-silver']=1;
    mv.dispatch.parties[1].order={kind:'move',to:'east',duration:4,done:1,stops:[]};
    const cmpMv=C.logisticsComparison(mv,'armor-silver-1');
    const hdMv=cmpMv.options.find(o=>o.id==='handDown');
    const cdMv=cmpMv.options.find(o=>o.id==='contractDelivery');
    assert.equal(hdMv.available,false);
    assert.equal(hdMv.localCount,0);
    assert.equal(hdMv.movingCount,1);
    assert.equal(hdMv.movingHolders[0].ownerId,T);
    assert.equal(hdMv.movingHolders[0].moving,true);
    assert.equal(hdMv.movingHolders[0].destination,'east');
    assert.ok(hdMv.hours>0,'moving holder must not report 0h');
    assert.notEqual(hdMv.risk,'なし');
    assert.equal(cmpMv.usableSilver,0);
    assert.equal(cmpMv.movingSilver,1);
    assert.equal(cmpMv.remoteOrMovingSilver,1);
    assert.equal(cdMv.materialNeeded,1);
  }
  // Raising north townCredit to 2 raises cap to 2 while leaving partyRP unchanged.
  s.location='north';
  assert(C.addTownCredit(s,'north',2));
  assert.equal(C.townCreditOf(s,'north'),2);
  assert.equal(s.partyRP,15);
  assert.equal(C.northSilverLimit(s),2);
  s.gold=200;
  assert(C.buyNorthSilver(s,P,2));
  assert.equal(s.characters[P].inventory['north-silver'],3);
  // Normal advance stops cleanly at opposite-direction 4h crossing (tCross = 2, NOT 4)!
  // Also test Fix 2 re-crossing parity after linkupQualityGuardUsed === true (no re-grant, -1h only).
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
    assert.equal(D.view(cross).linkupPreview.parties[0].qualityGuardGrantable,true);
    assert(D.run(cross,'respond',D.view(cross).key,A,ev.id,'link'));
    assert.equal(cross.dispatch.parties[0].order.duration,3);
    assert.equal(cross.activeQuest.linkupQualityGuard,true);
    assert(C.validate(C.deserialize(C.serialize(cross))).ok);

    // Simulate guard already consumed, then re-cross with a fresh meeting token:
    // preview & commit MUST agree (qualityGuardGrantable: false, no re-grant, -1h only).
    cross.activeQuest.linkupQualityGuard=false;
    cross.activeQuest.linkupQualityGuardUsed=true;
    cross.dispatch.linkups=[];
    cross.dispatch.parties[0].order={kind:'move',to:'east',duration:4,done:0,stops:[]};
    cross.dispatch.parties[1].order={kind:'move',to:'astaris',duration:4,done:0,stops:[]};
    assert(C.dispatch.advance(cross));
    const ev2=cross.dispatch.parties[0].pending.find(e=>e.kind==='linkup');
    assert(ev2,'re-crossing linkup event emitted');
    const lp2=D.view(cross).linkupPreview.parties[0];
    assert.equal(lp2.qualityGuardGrantable,false);
    assert.equal(lp2.qualityGuardUsed,true);
    assert.equal(lp2.qualityAfter,'品質S保護：消費済み（再付与なし）');
    assert.equal(lp2.slackBenefit,1);
    const deadlineBefore=lp2.deadline;
    assert(D.run(cross,'respond',D.view(cross).key,A,ev2.id,'link'));
    assert.equal(cross.dispatch.parties[0].order.duration,3,'re-crossing still applies -1h slack benefit');
    assert.equal(cross.activeQuest.linkupQualityGuard,false,'re-crossing must NOT re-grant guard');
    assert.equal(cross.activeQuest.linkupQualityGuardUsed,true);
    assert.equal(cross.dispatch.parties[0].order.linkupQualityGuard,undefined,'order guard must NOT be re-set');
    const reloaded2=C.deserialize(C.serialize(cross));
    assert.equal(reloaded2.activeQuest.linkupQualityGuard,false);
    assert.equal(reloaded2.activeQuest.linkupQualityGuardUsed,true);
    assert.equal(reloaded2.worldTime+(reloaded2.activeQuest.deadline-(reloaded2.activeQuest.elapsedHours||0)),deadlineBefore);
    assert(C.validate(reloaded2).ok);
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
