'use strict';
const assert=require('node:assert/strict');
const {spawn}=require('node:child_process');
const readline=require('node:readline');
const path=require('node:path');
const C=require('./campaign.js');
const D=C.desk;
const T='character_teo',Y='character_yuno',A='party-1',B='party-2';

function makeTwoSquadInEast(){
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  assert(C.tutorialAction(s,'intro_done'));
  const P=s.selected[0];
  const run=(cmd,...args)=>assert(D.run(s,cmd,D.view(s).key,...args),cmd);
  run('split',T);
  // Clear all potions to isolate exact source location per condition.
  for(const c of Object.values(s.characters))delete c.inventory.potion;
  delete s.warehouse.potion;
  // Move both squads to east (イース), stationary.
  s.location='east';
  s.dispatch.parties[1].location='east';
  s.dispatch.focus=B;
  // Poisoned HP1 member in squad 2.
  s.characters[T].hp=1;
  s.characters[T].roadPoison=true;
  return {s,P};
}

{
  // Condition 1: Same-town stationary squad 1 holds potion -> handoff preserves total & clock.
  const {s,P}=makeTwoSquadInEast();
  s.characters[P].inventory.potion=2;
  const before=C.serialize(s);
  const v=D.view(s);
  assert.equal(v.supply.mode,'same_town');
  assert.equal(v.supply.partyId,B);
  assert.equal(v.supply.location,'east');
  assert.equal(v.supply.sameTown.length,1);
  assert.equal(v.supply.sameTown[0].holders[0].memberId,P);
  assert.equal(v.supply.sameTown[0].holders[0].count,2);
  assert.equal(v.supply.sameTown[0].canHandoff,true);
  // Viewing supply must be strictly side-effect free.
  assert.equal(C.serialize(s),before);
  // Perform handoff from squad 1 -> squad 2: total potion count & worldTime unchanged.
  assert(D.run(s,'focus',D.view(s).key,A));
  const clockBefore=s.worldTime;
  const totalBefore=C.inventoryTotals(s,Object.keys(s.characters)).potion;
  const q=D.handoff(s,P,T,'potion');
  assert(q);
  assert(D.run(s,'handoff',q.key,P,T,'potion'));
  assert.equal(s.worldTime,clockBefore);
  assert.equal(C.inventoryTotals(s,Object.keys(s.characters)).potion,totalBefore);
  assert.equal(s.characters[P].inventory.potion,1);
  assert.equal(s.characters[T].inventory.potion,1);
  const v2=D.supply(s,B);
  assert.equal(v2.mode,'self');
  console.log('PASS 2-3 condition 1: same-town handoff guidance & zero-cost transfer');
}

{
  // Condition 2: Other-town squad holds potion only -> no sameTown, ETA shown, unsafe inn travel flagged.
  const {s,P}=makeTwoSquadInEast();
  s.location='astaris';
  s.characters[P].inventory.potion=1;
  const before=C.serialize(s);
  const v=D.view(s);
  assert.equal(v.supply.mode,'other_town');
  assert.equal(v.supply.sameTown.length,0);
  assert.equal(v.supply.otherTown.length,1);
  assert.equal(v.supply.otherTown[0].location,'astaris');
  assert.ok(v.supply.otherTown[0].estimateHours>0);
  assert.equal(v.supply.safeToInn,false);
  assert.equal(v.supply.canRecommendInn,false);
  assert.match(v.supply.reason,/倒れる恐れ/);
  assert.equal(C.serialize(s),before);
  console.log('PASS 2-3 condition 2: other-town ETA & unsafe-to-inn guard');
}

{
  // Condition 3: Nobody holds potion -> explicit unavailable reason.
  const {s}=makeTwoSquadInEast();
  const before=C.serialize(s);
  const v=D.view(s);
  assert.equal(v.supply.mode,'none');
  assert.equal(v.supply.ownHolders.length,0);
  assert.equal(v.supply.sameTown.length,0);
  assert.equal(v.supply.otherTown.length,0);
  assert.match(v.supply.reason,/ありません/);
  assert.equal(C.serialize(s),before);
  console.log('PASS 2-3 condition 3: no-potion explicit reason');
}

{
  // Gate 2-6: Residual placeholder strings removed from player-facing text.
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'dwarf',sex:'male',job:'job_porter',name:'ボル'}));
  const dwarfId=s.selected[0];
  const swordCheck=C.eligibility(s,dwarfId,'sword-wood');
  assert.equal(swordCheck.ok,false);
  assert(!/仮分類/.test(swordCheck.reason),swordCheck.reason);
  const porterCheck=C.eligibility(s,dwarfId,'porter-whistle');
  assert.equal(porterCheck.ok,true);
  assert(!/C01保留/.test(porterCheck.reason||''),porterCheck.reason);
  const pv=C.previewGear(s,dwarfId,'porter-whistle','rightHand');
  assert(!/試作値/.test(pv.warning),pv.warning);
  s.characters[dwarfId].statPoints=1;
  assert(C.allocate(s,dwarfId,'str',1));
  assert(!s.history.some(line=>/仮成長値/.test(line)));
  console.log('PASS 2-6: placeholder strings removed from eligibility/preview/allocate');
}

{
  // Condition 4: Mandatory encounter (clock paused) via bridge.cjs -> medicineSupply exposed & separated.
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  assert(C.tutorialAction(s,'intro_done'));
  const run=(cmd,...args)=>assert(D.run(s,cmd,D.view(s).key,...args),cmd);
  run('split',T);
  s.characters[T].hp=50;
  s.characters[T].roadPoison=true;
  delete s.characters[T].inventory.potion;
  s.characters[Y].inventory.potion=2;
  run('accept','astaris-west-0-1');
  run('focus',B);
  run('accept','astaris-east-0-0');
  run('move','east');
  run('advance');
  const evt=D.view(s).next;
  run('respond',B,evt,'fight');
  // Simulate poisoned HP1 unit in the active paused-clock encounter.
  s.characters[T].hp=1;
  assert(s.dispatch.encounter);

  const root=path.join(require('node:os').tmpdir(),'5525-g2-supply-bridge-'+process.pid);
  const fs=require('node:fs');
  fs.mkdirSync(path.join(root,'gate3-profile'),{recursive:true});
  fs.mkdirSync(path.join(root,'home'),{recursive:true});
  const child=spawn(process.execPath,[path.join(__dirname,'bridge.cjs')],{
    cwd:__dirname,
    env:{...process.env,NATIVE5525_GATE3_ROOT:root,NATIVE5525_USER_DATA_DIR:path.join(root,'gate3-profile'),HOME:path.join(root,'home')},
    stdio:['pipe','pipe','pipe'],
  });
  let stderr='';const pending=[];child.stderr.on('data',d=>stderr+=d);
  readline.createInterface({input:child.stdout}).on('line',line=>{const p=pending.shift();if(p)try{p.resolve(JSON.parse(line));}catch(e){p.reject(e);}});
  child.on('exit',code=>{while(pending.length)pending.shift().reject(Error(`bridge exited ${code}: ${stderr}`));});
  const req=x=>new Promise((resolve,reject)=>{pending.push({resolve,reject});child.stdin.write(JSON.stringify(x)+'\n');});
  const timer=setTimeout(()=>{child.kill();process.exitCode=1;},20000);
  (async()=>{
    try{
      const saved=JSON.parse(C.serialize(s));
      const res=await req({op:'campaign_load',data:saved});
      assert(res.ok,res.error);
      const ms=res.campaign.medicineSupply;
      assert(ms&&ms.paused===true&&ms.mode==='interrupt');
      assert.equal(ms.ownHolders.length,0);
      assert.equal(ms.sameTown.length,0);
      assert.match(ms.reason,/時計停止中/);
      assert.equal(res.campaign.worldTime,s.worldTime);
      console.log('PASS 2-3 condition 4: paused-clock encounter supply separation via bridge');
    }finally{
      clearTimeout(timer);
      child.stdin.end();
      fs.rmSync(root,{recursive:true,force:true});
    }
  })().catch(e=>{console.error(e);process.exitCode=1;child.kill();});
}
