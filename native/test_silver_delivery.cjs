'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs'),os=require('node:os'),path=require('node:path');
const {startBridge,travelDeskParty1To}=require('./test_pr30_dot_e2e.cjs');
const C=require('./campaign.js');
async function run(){
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'silver-r3-'));
  let bridge=startBridge(dir),res;
  const send=obj=>bridge.send(obj);
  async function ok(obj){
    res=await send(obj);
    assert.equal(res.ok,true,JSON.stringify(obj.args||obj.op)+' '+res.error);
    return res.campaign;
  }
  const action=(action,...args)=>ok({op:'campaign',action,args});
  const desk=(op,...args)=>action('desk',op,res.campaign.desk.key,...args);
  async function restart(){
    const data=(await send({op:'campaign_save'})).data;
    bridge.close();
    bridge=startBridge(dir);
    return ok({op:'campaign_load',data});
  }
  try{
    await ok({op:'campaign_start',returningPlayer:false});
    await action('createPlayer',{race:'human',sex:'female',job:'job_porter',name:'ナギ'});
    const playerId=(await action('tutorialAction','intro_done')).selected[0];
    const opts={targetItemId:'armor-silver-1',assistantId:'character_rio',targetId:playerId};
    const quote=async()=>{await action('logisticsComparison',opts);return res.logisticsComparison;};
    // Fixture only for funds, roster, clean bag and already earned dispatch unlock.
    const data=(await send({op:'campaign_save'})).data;
    const s=data.state;
    Object.assign(s,{gold:900,selected:[playerId,'character_mirei','character_teo'],completed:2,sequence:2,boardRound:0});
    s.characters[playerId].inventory={};
    s.dispatch.permit={quest:'astaris-east-0-0',token:1};
    await ok({op:'campaign_load',data});
    // Independent ordinary board acceptance check on the same starting fixture.
    const row=res.campaign.board.find(q=>q.materialReward);
    assert.equal(row.id,(await quote()).contractDelivery.offerId);
    await action('accept',row.id,playerId);
    assert.equal((await restart()).activeQuest.id,row.id);
    const invalid=(await send({op:'campaign_save'})).data;
    invalid.state.activeQuest.materialReward.count=2;
    assert.equal((await send({op:'campaign_load',data:invalid})).ok,false);
    await ok({op:'campaign_load',data});
    // Start the continuous dispatch run. No fixture changes from this point on.
    await desk('split','character_teo');
    const cmp=await quote(),plan=cmp.contractDelivery;
    const id=plan.offerId;
    assert.deepEqual(cmp.targetWeight,{before:18,after:22,limit:14});
    assert.deepEqual([plan.outboundHours,plan.returnHours,plan.craftHours,plan.remainingGold],[10,10,8,896]);
    assert.ok(id&&res.campaign.desk.parties[0].offers.some(o=>o.id===id));
    const start=res.campaign.worldTime;
    await desk('accept',id);
    const token=res.campaign.activeQuest.token;
    const cargo=res.campaign.activeQuest.cargoItemId;
    assert.equal(res.campaign.characters[playerId].inventory[cargo],1);
    assert.equal(res.campaign.characters[playerId].inventory['north-silver'],undefined);
    assert.equal((await send({op:'campaign',action:'startCraft',args:[opts]})).ok,false);
    await restart();
    res=await travelDeskParty1To(send,'north');
    const event=res.campaign.desk.pending.find(e=>e.kind==='delivery');
    assert.ok(event);
    assert.equal(res.campaign.worldTime-start,plan.outboundHours);
    const args=['respond',res.campaign.desk.key,'party-1',event.id];
    await action('desk',...args);
    const north=await restart();
    const receipt=north.desk.parties[0].settlement.materialReceipt;
    assert.equal(receipt.offerId,id);
    assert.equal(receipt.questToken,token);
    assert.equal(north.characters[playerId].inventory[cargo],undefined);
    assert.equal(north.gold,900+plan.reward);
    assert.equal(north.townCredit.north,plan.creditDelta);
    assert.deepEqual(north.silverLots,[receipt]);
    assert.equal(north.characters[playerId].inventory['north-silver'],1);
    assert.equal((await send({op:'campaign',action:'desk',args})).ok,false);
    const remote=(await quote()).options[2];
    assert.equal(remote.materialPrice,0);
    assert.equal(remote.returnHours,plan.returnHours);
    res=await travelDeskParty1To(send,'astaris',async mid=>{
      const moving=(await quote()).options[2];
      assert.equal(moving.materialPrice,0);
      assert.equal(moving.hours+mid.campaign.worldTime,start+plan.hours);
    });
    await desk('merge');
    await action('warehouseAction',playerId,'north-silver','deposit',1,res.campaign.warehouseView.token);
    const stored=await restart();
    assert.equal(stored.silverLots[0].ownerId,'warehouse');
    assert.equal((await quote()).craftPreview.sourceOfferId,id);
    await action('startCraft',opts);
    const craft=res.craft.craft;
    assert.equal(craft.sourceOfferId,id);
    assert.equal(craft.sourceQuestToken,token);
    await desk('split','character_teo');
    for(let i=0;i<5&&res.campaign.worldTime<craft.finishAt;i++){
      await desk('rest');
      await desk('advance');
      for(const e of res.campaign.desk.pending.filter(e=>e.kind==='rest'))await desk('respond',e.partyId,e.id);
    }
    await restart();
    await action('claimCraft',craft.id);
    assert.equal(res.claim.sourceOfferId,id);
    const end=await restart();
    assert.equal(end.silverLots.length,0);
    assert.equal(end.warehouse['north-silver'],undefined);
    assert.equal(end.worldTime-start,plan.hours);
    assert.equal(end.gold,plan.remainingGold);
    assert.equal(end.warehouse[opts.targetItemId],1);
    assert.equal((await send({op:'campaign',action:'claimCraft',args:[craft.id]})).ok,false);
    console.log('PASS silver delivery');
  }finally{bridge.close();fs.rmSync(dir,{recursive:true,force:true});}
}
// Fixture checks before the separate bridge campaign.
// Independent boundary fixtures; these do not count as bridge travel.
function boundaries(){
  const P='character_yuno',T='character_teo',B='party-2',D=C.dispatch;
  const opts={targetItemId:'armor-silver-1',targetId:P,assistantId:'character_erne'};
  const base=()=>{const s=C.create();s.completed=1;assert(C.select(s,[P]));return s;};
  const quote=s=>C.logisticsComparison(s,opts);
  for(const gold of [0,89,90,149,150,189,190]){
    const s=base();s.gold=gold;
    const west=C.create();
    west.location='west';west.gold=gold;
    const rio='character_rio',args={...opts,targetId:rio};
    const q=C.logisticsComparison(west,args);
    assert.equal(q.targetCanReceive,true);
    assert.equal(q.targetEligible,false);
    assert.equal(q.options[1].available,gold>=190);
    const purchase=C.purchaseQuote(west,opts.targetItemId,rio);
    assert.equal(C.buyInventory(west,rio,opts.targetItemId,purchase.token),gold>=190);
    if(gold===190){
      assert.equal(west.gold,0);
      const w=C.logisticsComparison(west,args);
      assert.equal(w.targetWeight.before,q.targetWeight.after);
      assert.equal(w.options[0].targetWeight.after,q.targetWeight.after);
    }
    const before=C.serialize(s);
    const cmp=quote(s);
    assert.equal(C.serialize(s),before);
    assert.equal(cmp.options[1].available,gold>=190);
    assert.equal(cmp.selfPurchase.price,150);
    assert.equal(cmp.selfPurchase.available,gold>=150);
    assert.equal(cmp.selfPurchase.creditDelta,0);
    assert.equal(cmp.selfPurchase.deadline,null);
    assert.equal(cmp.selfPurchase.craftHours,6);
    assert.equal(cmp.selfPurchase.remainingGold,Math.max(0,gold-152));
    if(gold===150)assert.equal(cmp.selfPurchase.projectedUnpaid,2);
    s.warehouse['north-silver']=1;
    const owned=quote(s).options[2];
    assert.equal(owned.price,90);
    assert.equal(owned.available,gold>=90);
    assert.equal(owned.canCraftNow,gold>=90);
    assert.equal(C.startCraft(s,opts).ok,gold>=90);
  }
  const s=base();
  s.warehouse[opts.targetItemId]=1;
  assert(quote(s).options[0].available);
  assert.equal(C.logisticsComparison(s).targetEligible,null);
  assert.equal(C.logisticsComparison(s,{...opts,targetId:'character_rio'}).options[0].canHandOver,true);
  const weak=C.logisticsComparison(s,{...opts,targetId:'character_kyle'});
  assert(weak.targetCanReceive&&!weak.targetEligible);
  assert.match(weak.targetEligibilityReason,/STR/);
  assert.equal(weak.targetWeight.after-weak.targetWeight.before,4);
  assert.equal(C.logisticsComparison(s,{...opts,targetId:'missing'}).targetCanReceive,false);
  assert.equal(C.logisticsComparison(s,{...opts,assistantId:P}).selfPurchase.available,false);
  for(const delay of [0,2]){
    const t=base();
    const id=quote(t).contractDelivery.offerId;
    assert(C.accept(t,id,P));
    assert(!C.accept(t,id,P));
    if(delay){assert(D.register(t,'party-1',{kind:'rest',duration:delay}));assert(D.advance(t));
      for(const e of D.view(t).pending)assert(D.resolve(t,e.partyId,e.id));}
    const plan=quote(t).contractDelivery;
    assert.equal(plan.late,delay>0);
    assert(D.register(t,'party-1',{kind:'move',to:'north',duration:plan.outboundHours,stops:[]}));
    assert(D.advance(t));
    for(const e of D.view(t).pending)assert(D.resolve(t,e.partyId,e.id));
    assert.deepEqual([t.result.gold,t.result.rp,t.result.hours,t.result.materialReceipt.creditDelta],
      [plan.reward,plan.rp,plan.elapsed,plan.creditDelta]);
    assert.deepEqual([plan.reward,plan.rp,plan.creditDelta],delay?[58,60,0]:[90,100,1]);
    assert.equal(t.characters[P].inventory['north-silver'],1);
    assert(!C.completeQuest(t));
  }
  for(const impacted of [true,false]){
    const t=base();t.boardRound=2;
    assert(C.accept(t,'astaris-south-2-0',P));
    Object.assign(t.activeQuest,{elapsedHours:8,impacted});
    t.location='south';
    assert(C.completeQuest(t));
    assert.equal(t.result.outcome,'late');
    assert.equal(C.postDeliveryChoice(t).lockedResult.quality,impacted?'A':'S');
  }
  const pair=base();
  assert(C.select(pair,[P,T]));
  assert(D.splitParty(pair,[T]));
  const id=quote(pair).contractDelivery.offerId;
  assert(C.accept(pair,'astaris-west-0-1',P));
  assert(D.assignDelivery(pair,B,id,T));
  assert(C.depart(pair,'west'));
  assert(D.register(pair,B,{kind:'move',to:'north',duration:1,stops:[]}));
  assert(D.advance(pair));
  for(const e of D.view(pair).pending)assert(D.resolve(pair,e.partyId,e.id));
  const paid=C.deserialize(C.serialize(pair));
  assert(C.travel(paid,'safe',()=>0));
  assert(C.retreat(paid));
  const saved=C.deserialize(C.serialize(paid));
  assert.equal(saved.silverLots[0].offerId,id);
  assert.equal(saved.characters[T].inventory['north-silver'],1);
  assert.equal(saved.townCredit.north,1);
  console.log('PASS seven budgets, target, assistant, late, South quality, B receipt across A retreat');
}
boundaries();
run().catch(err=>{console.error(err);process.exitCode=1;});
