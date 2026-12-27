'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs'),path=require('node:path'),os=require('node:os');
const C=require('./campaign'),Emma=require('./emma-workshop.cjs');
const {startBridge,travelDeskParty1To}=require('./test_pr30_dot_e2e.cjs');
const armor='armor-silver-1',silver='north-silver',M='character_mirei',T='character_teo',A='party-1',B='party-2';
const opts={targetItemId:armor,targetId:M,assistantId:'character_rio'};
const load=s=>C.deserialize(C.serialize(s));
async function route(mode){
  const dir=fs.mkdtempSync(path.join(os.tmpdir(),'emma-b-'));
  let bridge=startBridge(dir),c,r;
  const send=req=>bridge.send(req);
  async function ok(req){
    r=await send(req);
    assert(r.ok,JSON.stringify(req.args||req.op)+' '+r.error);
    return c=r.campaign;
  }
  const act=(action,...args)=>ok({op:'campaign',action,args});
  const desk=(op,...args)=>act('desk',op,c.desk.key,...args);
  async function resume(){
    const data=(await send({op:'campaign_save'})).data;
    bridge.close();bridge=startBridge(dir);
    await ok({op:'campaign_load',data});
  }
  async function move(to){
    c=(await travelDeskParty1To(send,to)).campaign;
  }
  async function confirm(party=A){
    const e=c.desk.pending.find(e=>e.kind==='delivery'&&e.partyId===party);
    assert(e);
    const args=['respond',c.desk.key,party,e.id];
    await act('desk',...args);
    assert.equal((await send({op:'campaign',action:'desk',args})).ok,false);
  }
  async function workshop(id,owner=M){
    const row=c.desk.workshopActions.find(a=>a.id===id&&a.ownerId===owner);
    assert(row,JSON.stringify([id,owner,c.desk.workshopActions]));
    const key=c.desk.key,at=c.worldTime;
    await desk('workshop',id,owner);
    assert.equal(c.worldTime,at);
    assert.equal((await send({op:'campaign',action:'desk',args:['workshop',key,id,owner]})).ok,false);
  }
  try{
    await ok({op:'campaign_start',returningPlayer:false});
    await act('createPlayer',{race:'human',sex:'female',job:'job_porter',name:'ナギ'});
    const P=(await act('tutorialAction','intro_done')).selected[0];
    // Fixture: unlocked normal desk, funds, roster and optional existing stock.
    const data=(await send({op:'campaign_save'})).data,s=data.state;
    Object.assign(s,{gold:900,selected:[P,M,T],completed:2,sequence:2,boardRound:0});
    s.characters[P].inventory={};
    s.dispatch.permit={quest:'astaris-east-0-0',token:1};
    if(mode==='stock')s.warehouse={[armor]:1};
    await ok({op:'campaign_load',data});
    assert.equal(c.emmaWorkshop,null);
    await desk('split',T);
    const at=c.worldTime;
    await desk('move','west');assert.deepEqual(c.desk.workshopActions,[]);
    await desk('cancel');assert.equal(c.worldTime,at);
    await act('logisticsComparison',opts);
    const quote=r.logisticsComparison;
    assert.equal(quote.options[0].available,mode==='stock');
    assert.equal(quote.contractDelivery.deadlineMargin,0);
    const craft=mode==='craft',dest=craft?'north':'west';
    const source=craft?quote.contractDelivery.offerId:'astaris-west-0-1';
    await desk('accept',source);await move(dest);
    assert.equal(c.emmaWorkshop,null);
    await confirm();await resume();
    assert.equal(c.emmaWorkshop.source.offerId,source);
    assert.equal(c.emmaWorkshop.stage,'available');
    if(mode==='buy'){
      const gold=c.gold;
      await workshop('buyArmor');
      assert.equal(gold-c.gold,quote.options[1].price);
    }
    await move('astaris');
    if(craft){
      assert.equal(c.townCredit.north,quote.contractDelivery.creditDelta);
      await workshop('depositSilver',P);
      await act('workshopPreview',{...opts,assistantId:T});assert(!r.workshopPreview.canStart);
      await act('startCraft',opts);const job=r.craft.craft;
      assert.equal(job.sourceOfferId,source);
      await desk('focus',B);await desk('move','west');
      await desk('advance');
      assert(c.workshop.active);
      await resume();
      for(let i=0;i<8&&c.desk.parties[1].order;i++){
        const road=c.desk.pending.find(e=>e.kind==='road');
        if(road)await desk('respond',B,road.id,'short');
        else await desk('advance');
      }
      for(const e of c.desk.pending.filter(e=>e.kind==='arrival'))await desk('respond',B,e.id);
      await desk('focus',A);
      while(c.worldTime<job.finishAt){
        await desk('rest');await desk('advance');
        await desk('respond',A,c.desk.pending.find(e=>e.kind==='rest').id);
      }
      await act('claimCraft',job.id);
      assert.equal(c.gold,quote.contractDelivery.remainingGold);
      assert.equal(job.finishAt-at,quote.contractDelivery.hours);
      assert(c.worldTime>=job.finishAt);
    }
    if(mode!=='buy'){await workshop('withdrawArmor');await workshop('equipArmor');}
    await resume();assert.equal(c.characters[M].armor,armor);
    assert.equal(c.desk.parties[0].loads[M].total,quote.targetWeight.after);
    assert(!c.desk.workshopActions.some(row=>row.ownerId===M&&row.id==='buyArmor'));
    assert.equal(c.desk.parties.length,2);
    await act('logisticsComparison',opts);
    assert.equal(r.logisticsComparison.emmaWorkshop.offerId,Emma.id);
    const offer=c.desk.parties[0].offers.find(o=>o.id===Emma.id);
    assert(offer.name.includes('エマ'));
    await desk('accept',Emma.id);await resume();
    assert.equal(c.emmaWorkshop.partyId,A);
    assert.equal(c.emmaWorkshop.remainingHours,offer.deadline);
    assert(!c.desk.parties[1].offers.some(o=>o.id===Emma.id));
    if(craft){
      await desk('move','west');await desk('focus',B);await desk('move','astaris');
      await desk('focus',A);
      let links=0;
      for(let i=0;i<20;i++){
        const e=c.desk.pending[0];
        if(!e){
          if(c.desk.parties.every(p=>!p.order))break;
          await desk('advance');
        }else if(e.kind==='linkup'){
          links++;await resume();
          const key=c.desk.key,t=c.worldTime;
          await desk('respond',e.partyId,e.id,'link');
          assert.equal(c.worldTime,t);
          assert.equal(c.activeQuest.linkupQualityGuard,true);
          assert.equal((await send({op:'campaign',action:'desk',args:['respond',key,e.partyId,e.id,'link']})).ok,false);
          await resume();assert.equal(c.dispatch.linkups.length,1);
        }else if(e.kind==='delivery')await confirm();
        else await desk('respond',e.partyId,e.id,'short');
      }
      assert.equal(links,1);
    }else{await move('west');await confirm();}
    await resume();
    assert.equal(c.emmaWorkshop.stage,'restored');
    assert.equal(c.emmaWorkshop.completion.offerId,Emma.id);
    assert.deepEqual(c.desk.parties[0].settlement.emmaWorkshop,c.emmaWorkshop);
    assert.equal(c.characters[M].armor,armor);
    assert(c.desk.parties[0].offers.some(o=>o.to==='astaris'&&o.name.includes('エマ')));
    await move('astaris');
    assert(!c.desk.parties[0].offers.some(o=>o.id===Emma.id));
    console.log('PASS',mode,c.worldTime,c.gold,c.partyRP,c.emmaWorkshop.completion);
  }finally{bridge.close();fs.rmSync(dir,{recursive:true,force:true});}
}

// Fixtures for exact clock and roster boundaries. No UI timing inferred here.
function boundaries(){
  const P='character_yuno',D=C.dispatch;
  const base=()=>{
    const s=require('./test-current-fixture.cjs')();
    s.completed=1;s.gold=900;
    assert(C.select(s,[P,M,T]));
    assert(D.splitParty(s,[T]));
    return s;
  };
  for(const credit of [0,2]){
    const s=base();
    if(credit)assert(C.addTownCredit(s,'north',credit));
    const before=C.serialize(s),cmp=C.logisticsComparison(s,opts);
    assert.equal(cmp.northSilverCap,credit?2:1);
    assert.equal(cmp.contractDelivery.creditDelta,1);
    assert.equal(cmp.options[1].price,190);
    assert(!cmp.options[0].available);
    assert.equal(C.serialize(s),before);
    assert(D.assignDelivery(s,B,cmp.contractDelivery.offerId,T));
    assert(C.logisticsComparison(s,opts).contractDelivery.escortMissing);
    assert.match(C.logisticsComparison(s,opts).contractDelivery.risk,/護衛不足/);
    assert(D.register(s,B,{kind:'move',to:'north',duration:10,stops:[]}));
    assert(D.advance(s));
    const e=D.view(s).pending.find(e=>e.kind==='delivery');
    assert(D.resolve(s,B,e.id));
    const paid=load(s);
    assert.equal(paid.townCredit.north,credit+1);
    assert.equal(paid.partyRP,100);
    assert.equal(C.view(paid).emmaWorkshop.source.questToken,paid.dispatch.parties[1].settlement.token);
    assert(C.board(paid).find(o=>o.id===Emma.id));
  }
  for(const hours of [10,11]){
    const s=base();
    assert(C.accept(s,'astaris-west-0-1',P));
    assert.equal(C.view(s).emmaWorkshop,null);
    s.location='west';assert(C.completeQuest(s));assert(C.acknowledge(s));
    assert(D.assignDelivery(s,B,Emma.id,T));
    assert(!C.accept(s,Emma.id,P));
    assert.equal(C.view(s).emmaWorkshop.partyId,B);
    const bad=structuredClone(s);
    bad.dispatch.parties[1].activeQuest.reward++;
    assert.throws(()=>C.serialize(bad),/工房/);
    assert(D.register(s,B,{kind:'move',to:'west',duration:hours,stops:[]}));
    assert(D.advance(s));
    const due=load(s);
    assert.equal(C.view(due).emmaWorkshop.remainingHours,10-hours);
    const e=D.view(due).pending.find(e=>e.kind==='delivery');
    const gold=due.gold,rp=due.partyRP;
    assert(D.resolve(due,B,e.id));
    assert(!D.resolve(due,B,e.id));
    const paid=load(due);
    const event=C.view(paid).emmaWorkshop;
    assert.equal(event.completion.outcome,hours===10?'success':'late');
    assert.equal(paid.gold-gold,hours===10?150:97);
    assert.equal(paid.partyRP-rp,hours===10?100:60);
    assert.equal(event.stage,'restored');
    assert.deepEqual(paid.dispatch.parties[1].settlement.emmaWorkshop,event);
  }
  const s=base();
  s.characters[T].inventory[armor]=1;
  assert(D.focus(s,B));
  const h=C.desk.handoff(s,T,M,armor);
  assert(h);
  assert(C.desk.run(s,'handoff',h.key,T,M,armor));
  assert(!C.desk.run(s,'handoff',h.key,T,M,armor));
  assert(D.focus(s,A));
  const key=C.desk.view(s).key;
  assert(C.desk.run(s,'workshop',key,'equipArmor',M));
  assert.equal(load(s).characters[M].armor,armor);
  assert.equal(s.worldTime,0);
  assert.equal(s.characters[T].inventory[armor],undefined);
  console.log('PASS credit 0/2, secondary actor, exact/late, repeated settlement, handoff & equip');
}
boundaries();
(async()=>{for(const mode of ['craft','buy','stock'])await route(mode);})().catch(e=>{console.error(e);process.exitCode=1;});
