'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js'),B=require('./campaign-battle.js');
const fresh=require('./test-current-fixture.cjs');
const y='character_yuno',m='character_marina',west='astaris-west-0-1';
const reload=s=>C.deserialize(C.serialize(s));
const test=(name,fn)=>{fn();console.log('PASS',name);};
function prep(first,owner,transfer=false){
  const s=fresh(),other=owner===y?m:y;
  assert(C.select(s,[first,first===y?m:y,'character_mirei']));
  assert(C.accept(s,west,transfer?other:owner));
  if(transfer){
    const item=s.activeQuest.cargoItemId;
    assert(C.inventoryAction(s,other,item,'transfer',owner,1,null,C.inventoryToken(s)));
  }
  assert(C.depart(s,'west'));assert(C.travel(s,'safe',()=>.2));
  return reload(s);
}
for(const first of [m,y])for(const owner of [y,m])for(const transfer of [false,true]){
  test('porter order / owner / transfer '+[first,owner,transfer],()=>{
    const s=prep(first,owner,transfer),b=s.battle;
    assert.equal(s.activeQuest.cargoOwnerId,owner);
    assert.deepEqual(b.units.filter(u=>u.carriesFreight).map(u=>u.id),[owner]);
    const before=C.serialize(s);
    assert(!C.deployment_assign(s,owner,null));assert.equal(C.serialize(s),before);
    assert(C.begin(s));
    // Place each porter one move from a free exit. Use actual move preview and resolution.
    for(const id of [m,y]){
      const state=structuredClone(s),battle=state.battle;
      const actor=battle.units.find(u=>u.id===id);
      const exit=[9,19,29,39,49].find(p=>!battle.units.some(u=>u.pos===p||u.pos===p-1));
      actor.pos=exit-1;battle.actor=id;
      assert.equal(B.moveOptions(battle,actor,[exit])[exit].breakthrough,id===owner);
      assert(C.act(state,'action_move',exit));
      assert.equal(battle.resultKind==='breakthrough',id===owner);
      if(id===owner){
        const saved=reload(state);assert(C.finishBattle(saved));assert(!C.finishBattle(saved));
        assert(saved.activeQuest.crewLine.includes(actor.name));
      }
    }
  });
}
test('reserve carrier recalled, cannot be displaced, retreat clears exactly one cargo',()=>{
  const s=fresh();assert(C.select(s,[...s.selected,m]));
  assert(C.accept(s,west,m));assert(C.depart(s,'west'));assert(C.travel(s,'safe',()=>.2));
  const u=s.battle.units.find(u=>u.id===m),bench=s.selected.find(id=>!s.battleSelected.includes(id));
  assert(u.carriesFreight);assert(!C.deployment_assign(s,bench,u.pos));assert(C.begin(s));
  assert(C.retreat(s));const after=reload(s);
  assert(!after.activeQuest);assert(!JSON.stringify(after.characters).includes('quest-cargo:'));
});
for(const late of [false,true])for(const impacted of [false,true]){
  test('ordinary S total independent of deadline '+[late,impacted],()=>{
    const s=fresh();s.qualitySCount=4;assert(C.accept(s,west,y));
    // Arrival fixture isolates the settlement boundary.
    s.location='west';s.activeQuest.elapsedHours=s.activeQuest.deadline+Number(late);
    s.activeQuest.impacted=impacted;
    const arrived=reload(s);
    assert(C.completeQuest(arrived));assert(!C.completeQuest(arrived));
    const after=reload(arrived);
    assert.equal(after.result.outcome,late?'late':'success');
    assert.equal(after.result.quality,impacted?'A':'S');
    assert.equal(after.qualitySCount,impacted?4:5);
  });
}
for(const owner of ['character_mirei','character_shion']){
  test('warehouse definition and recipient '+owner,()=>{
    const s=fresh(),item='armor-silver-1';
    s.warehouse={[item]:1,potion:1};
    const v=C.view(s).warehouseView,def=v.entries.find(x=>x.id===item).definition;
    assert.deepEqual([def.def,def.defFire,def.weight],[6,2,4]);
    assert.equal(v.entries.find(x=>x.id==='potion').definition.resource,'hp');
    const q=v.owners[owner].withdrawals.find(x=>x.itemId===item);
    assert.equal(q.ownerId,owner);assert(q.ok);
    assert(C.warehouseAction(s,owner,item,'withdraw',1,q.token));
    assert(!C.warehouseAction(s,owner,item,'withdraw',1,q.token));
    const after=reload(s);
    assert.equal(after.characters[owner].inventory[item],1);
    assert.deepEqual(C.view(after).inventoryByCharacter[owner].entries.find(x=>x.id===item).definition,def);
    assert(!after.warehouse[item]);
  });
}
// Freight failure is independent of tactical defeat. Unladen scenarios keep legacy rules.
for(const [id,owner] of [[west,m],[west,y],['seal-forger',null],['sluice-bell',m],['sluice-bell',y],[null,null]]){
  test('carrier KO / retreat '+id+' owner='+owner,()=>{
    const start=fresh(),bounty=id==='seal-forger';
    assert(C.select(start,[y,m,'character_mirei']));
    if(bounty){start.completed=1;start.location='east';}
    if(id)assert(C.accept(start,id,owner??undefined));
    assert(C.depart(start,bounty?'astaris':id===west?'west':'east'));
    assert(C.travel(start,id===west?'safe':'short',()=>.2));
    assert.equal(start.activeQuest?.cargoOwnerId??null,owner);
    assert(C.begin(start));
    assert(C.retreat(structuredClone(start)));
    for(const lost of [y,m]){
      const s=structuredClone(start),b=s.battle;
      b.units.find(u=>u.id===lost).hp=0;
      b.actor=lost===y?m:y;
      assert(C.act(s,'action_defend',null));
      assert.equal(b.resultKind==='defeat',!owner&&lost===y);
      assert.equal(!!b.freightFailed,owner===lost);
      const resumed=reload(s);
      assert.equal(C.retreat(resumed),!!owner||lost===m);
      if(owner||lost===m){
        assert(!b.result);
        // Force the old settlement boundary after the surviving lead acts.
        for(const enemy of b.units.filter(u=>u.side==='enemy'))enemy.hp=0;
        b.actor=lost===y?m:y;
        assert(C.act(s,'action_defend',null));
        assert.equal(b.resultKind,bounty?'bounty_kill':'annihilation');
        const invalid=structuredClone(s);
        Object.assign(invalid.battle,{actor:null,result:'敗北',resultKind:'defeat'});
        if(lost===m)assert.throws(()=>reload(invalid),bounty?/印判屋の終了判定/:/戦闘結果の不一致/);
      }
      const ended=reload(s);assert(C.finishBattle(ended));
      if(owner&&lost!==owner){assert(ended.activeQuest);assert(!ended.result);}
      else{assert.equal(ended.result.outcome,'failed');assert(!ended.activeQuest);}
    }
  });
}
test('purchase and sale quotes agree after reload, repeated tokens rejected',()=>{
  let s=fresh();s.location='east';s.gold=1000;
  const owner='character_mirei',item='spear-wood',q=C.purchaseQuote(s,item,owner,2);
  assert(q.ok);assert(C.buyInventory(s,owner,item,q.token,2));
  assert(!C.buyInventory(s,owner,item,q.token,2));s=reload(s);assert.equal(s.gold,q.afterGold);
  const sale=C.saleQuote(s,owner,item,2);assert(sale.ok);
  assert(C.sellInventory(s,owner,item,2,sale.token));assert(!C.sellInventory(s,owner,item,2,sale.token));
  assert.equal(reload(s).gold,sale.afterGold);
});
for(const scenario of ['guard','damage','repair','second hit']){
  test('second party freight settlement '+scenario,()=>{
    let s=C.create({returningPlayer:false});
    const D=C.desk,other='party-2',teo='character_teo';
    const run=(cmd,...args)=>assert(D.run(s,cmd,D.view(s).key,...args),cmd);
    assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
    assert(C.tutorialAction(s,'intro_done'));
    run('split',teo);run('accept',west);run('focus',other);run('accept','astaris-east-0-0');
    if(scenario==='guard')s.dispatch.parties[1].activeQuest.linkupQualityGuard=true;
    run('move','east');run('advance');run('respond',other,1,'fight');
    s=reload(s);const f=D.field(s);
    for(const enemy of f.battle.units.filter(u=>u.side==="enemy"))enemy.next=9999;
    assert(C.begin(f));
    const b=f.battle,u=b.units.find(x=>x.id===teo);
    assert(u.carriesFreight);B.receive(b,u,20,false);
    if(scenario==='repair'){
      b.actor=u.id;assert(C.act(f,'action_repair_cargo',null));
    }
    if(scenario==='second hit')B.receive(b,u,20,false);
    // Fixed exit fixture, actual action, dispatch settlement and restart.
    const exit=[9,19,29,39,49].find(p=>!b.units.some(x=>x.pos===p||x.pos===p-1));
    u.pos=exit-1;b.actor=u.id;assert(C.act(f,'action_move',exit));
    s=reload(s);assert(D.finish(s));assert(!D.finish(s));s=reload(s);
    const q=s.dispatch.parties[1].activeQuest;
    assert.equal(q.freightHits,scenario==='second hit'?2:1);
    assert.equal(!!q.impacted,['damage','second hit'].includes(scenario));
    assert.equal(!!q.linkupQualityGuardUsed,scenario==='guard');
    assert.equal(q.freightRepairs||0,Number(scenario==='repair'));
    assert(!s.activeQuest.impacted);
    for(let i=0;i<6&&s.dispatch.parties[1].order;i++){
      run('advance');
      for(const e of D.view(s).pending)run('respond',e.partyId,e.id);
    }
    s=reload(s);
    const settled=s.dispatch.parties[1].settlement;
    assert.equal(settled.freightDetail.hits,q.freightHits);
    assert.equal(s.qualitySCount||0,Number(!q.impacted));
    assert.equal(s.completed,1);
    // Complete the other contract too, then independently inspect each receipt.
    // The second team's hit/repair history must never leak to the unhit first team.
    const secondReceipt=structuredClone(settled);
    run('focus','party-1');run('move','west');
    for(let i=0;i<6&&s.dispatch.parties[0].order;i++){
      run('advance');
      for(const e of D.view(s).pending)run('respond',e.partyId,e.id,'short');
    }
    s=reload(s);
    assert.equal(s.completed,2);
    const [first,second]=D.view(s).parties.map(p=>p.settlement);
    assert.equal(first.quality,'品質S（無傷）');
    assert.equal(first.freightDetail.hits,0);
    assert.equal(first.freightDetail.repairs,0);
    assert.deepEqual(second,secondReceipt);
    assert.equal(second.quality,scenario==='guard'?'品質S（連結で保護）':scenario==='repair'?'品質S（補修済み）':'品質A（運搬者被弾）');
    assert.equal(s.qualitySCount,1+Number(!q.impacted));
    assert.equal(s.partyRP,first.rp+second.rp);
  });
}
test('load previous deployment missing its marker and reject contradictory current owner',()=>{
  const s=prep(y,m);
  const old=JSON.parse(C.serialize(s));
  delete old.state.battle.cargoOwnerId;
  delete old.state.battle.units.find(u=>u.id===m).carriesFreight;
  const repaired=C.deserialize(old);
  assert.equal(B.deliveryPorter(repaired.battle).id,m);assert(C.begin(repaired));
  s.battle.units.find(u=>u.id===y).carriesFreight=true;
  assert(!C.validate(s).ok);
});
test('sluice needs the cargo owner and an open gate, rescue keeps the pickup carrier',()=>{
  const {battle:b}=prep(y,m);
  b.sluice={open:true,exit:9};
  const porter=b.units.find(u=>u.id===m),other=b.units.find(u=>u.id===y);
  porter.pos=8;other.pos=9;assert(!B.canBreakThrough(b));
  porter.pos=9;other.pos=8;assert(B.canBreakThrough(b));
  b.sluice.open=false;assert(!B.canBreakThrough(b));
  delete b.sluice;
  b.rescue={carried:true,carrierId:y};
  assert(!B.canBreakThrough(b));other.pos=0;assert(B.canBreakThrough(b));
});
test('pre-fix bench save: no substitute, putting the carrier back restores eligibility',()=>{
  const s=prep(y,m);
  // Recreate the old legal bench operation using a detached deployment fixture.
  const quest=s.activeQuest;
  s.activeQuest=null;delete s.battle.cargoOwnerId;
  assert(C.deployment_assign(s,m,null));
  s.activeQuest=quest;
  const restored=reload(s);
  assert(!C.begin(restored));
  assert.equal(B.deliveryPorter(restored.battle),undefined);
  assert(C.deployment_assign(restored,m,0));
  assert(C.begin(restored));assert.equal(B.deliveryPorter(reload(restored).battle).id,m);
});
