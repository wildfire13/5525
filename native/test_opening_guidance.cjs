'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js'),B=require('./campaign-battle.js');
const hero='character_yuno',second='character_teo';
const reload=s=>C.deserialize(C.serialize(s));
const feature=(g,id)=>g.features.find(f=>f.id===id);
function read(s,next,stage){
  const before=C.serialize(s),g=C.view(s).guidance;
  assert.equal(g.nextAction,next,JSON.stringify(g));if(stage)assert.equal(g.stage,stage);
  assert.equal(!!g.title,next!=='none');assert.equal(!!g.text,next!=='none');
  assert.deepEqual(C.view(reload(s)).guidance,g);
  assert.equal(C.serialize(s),before);assert(!Object.hasOwn(JSON.parse(before).state,'guidance'));
  for(const f of g.features){
    assert.equal(typeof f.unlocked,'boolean');assert.equal(!!f.reason,!f.unlocked);
  }
  if(g.offerId)assert(C.board(s).some(q=>q.id===g.offerId));
  return g;
}
function create(difficulty='normal',skipTutorial=false){
  const s=C.create({returningPlayer:false});assert(C.createPlayer(s,{job:'job_porter',difficulty,skipTutorial}));
  return s;
}
function bridge(rows){
  return require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:rows.map(JSON.stringify).join('\n')+'\n',encoding:'utf8',maxBuffer:32*1024*1024
  }).trim().split('\n').map(JSON.parse);
}
const act=(action,...args)=>({op:'campaign',action,args});
const load=s=>({op:'campaign_load',data:JSON.parse(C.serialize(s))});
const save={op:'campaign_save'};
{
  const rows=bridge([{op:'campaign_start',returningPlayer:false},act('createPlayer',{}),act('tutorialAction','intro_done'),
    act('accept','astaris-east-0-0',second),act('accept','astaris-east-0-0',hero),save]);
  assert.deepEqual(rows.map(x=>x.ok),[true,true,true,false,true,true]);
  assert.deepEqual(rows.slice(1,5).map(x=>x.campaign.guidance.nextAction),['intro','accept','accept','depart']);
  const [resumed,skip,depart]=bridge([{op:'campaign_load',data:rows[5].data},act('tutorialAction','skip'),act('depart','east')]);
  assert.deepEqual(resumed.campaign.guidance,rows[4].campaign.guidance);
  assert(skip.ok&&depart.ok&&depart.campaign.phase==='road');
  assert.equal(depart.campaign.guidance.stage,'skipped');
  console.log('PASS bridge rejected input, actual acceptance, new process resume, skip and depart');
}
{
  assert.equal(C.view(C.createLegacy()).guidance.stage,'legacy');
  const legacy=create();delete legacy.tutorial;
  read(reload(legacy),'none','legacy');
  const skipped=create('normal',true);read(skipped,'none','skipped');
  assert(C.select(skipped,[hero,second]));
  assert(!C.dispatchAccess(skipped).offer);
  assert(C.accept(skipped,'astaris-east-0-0',hero));
  assert(C.depart(skipped,'east'));
  read(skipped,'none','skipped');
  console.log('PASS untouched legacy, skip does not unlock or disable game actions');
}
{
  const s=create('normal',true);
  assert(feature(read(s,'none','skipped'),'reserve_training').unlocked);
  assert(C.startTraining(s,{memberId:second,stat:'str'}).ok);
  assert(reload(s).reserveTraining[second]);
  s.gold=0;
  assert(!feature(read(s,'none','skipped'),'reserve_training').unlocked);
  console.log('PASS skip keeps reserve training available; insufficient gold');
}
// Exact deadline fixtures. Only the clock and arrival are staged here.
function arrived(difficulty,late){
  const s=create(difficulty);assert(C.tutorialAction(s,'intro_done'));
  assert(C.accept(s,'astaris-east-0-0',hero));s.location='east';s.activeQuest.elapsedHours=s.activeQuest.deadline+Number(late);
  read(s,'deliver');assert(C.completeQuest(s));return s;
}
for(const late of [false,true]){
  let s=arrived('normal',late);
  const g=read(s,'acknowledge');
  assert.equal(feature(g,'registration').unlocked,!late);
  if(late)assert.match(feature(g,'registration').reason,/急ぎ便/);
  else{
    assert(C.registerMember(s,{name:'ミレイ',race:'human',job:'job_scout',sex:'female',voiceKey:'recruit-guard-human-male'}));
    s=reload(s);assert.match(feature(read(s,'acknowledge'),'registration').reason,/使用済み/);
  }
  assert(C.acknowledge(s));read(s,'complete_tutorial');
  assert(C.tutorialAction(s,'complete'));
  assert.equal(read(s,'return_load','return').offerId,'east-astaris-1-1');
  console.log('PASS registration, tutorial completion, optional return cargo; late',late);
}
for(const mode of ['normal','hard']){
  const s=arrived(mode,false);
  assert(C.acknowledge(s)&&C.tutorialAction(s,'complete'));
  assert(C.depart(s,'astaris'));
  s.phase='arrival';s.journey.stage=2;s.journey.phase='delivery';
  assert(C.arrive(s)&&C.acknowledge(s));
  const g=read(s,'select_porters','home');
  assert.equal(feature(g,'practice').unlocked,mode==='normal');
  assert(feature(g,'registration').unlocked);
  if(mode==='normal'){
    assert(C.allocateBatch(s,hero,{str:1,int:0,agi:0},C.view(s).roster.find(u=>u.id===hero).allocationToken,true));
    const h=read(s,'select_porters');
    assert(!feature(h,'practice').unlocked&&feature(h,'allocation').unlocked);
    assert(!h.text.includes('前倒し'));
  }else assert.match(feature(g,'practice').reason,/HARD/);
  console.log('PASS empty return, practice and allocation',mode);
}
// Actual campaign travel. A fixed policy resolves combat without changing state outside actions.
let seed=2;
const draw=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
Math.random=draw;
function travel(s,to){
  assert(C.depart(s,to));
  for(let i=0;i<2;i++){
    read(s,'travel');assert(C.travel(s,'short',draw));
    if(s.phase==='arrival')break;
    read(s,'deploy');assert(C.begin(s));read(s,'battle');
    for(let turn=0;turn<220&&!s.battle.result;turn++){
      const b=structuredClone(s.battle),a=B.chooseAction(b,b.units.find(u=>u.id===b.actor));
      assert(C.act(s,a.kind,a.target));
    }
    read(s,'finish_battle');assert(C.finishBattle(s)&&!s.result);
    if(!i){read(s,'onward');assert(C.rest(s));read(s,'onward');assert(C.onward(s));}
  }
  read(s,'arrive');assert(C.arrive(s));
}
let s=create();read(s,'intro','tutorial');assert(C.tutorialAction(s,'intro_done'));
assert(C.select(s,['character_mirei','character_rio','character_merina','character_shion',hero]));
for(const first of [true,false]){
  const id=read(s,first?'accept':'return_load').offerId;
  assert(C.accept(s,id,hero));read(s,'depart');travel(s,s.activeQuest.to);read(s,'deliver');
  assert(C.completeQuest(s));read(s,'acknowledge');assert(C.acknowledge(s));
  if(first)assert(C.tutorialAction(s,'complete'));
  if(C.view(s).inn.available&&C.view(s).inn.needsRecovery)assert(C.inn(s));
}
read(s,'select_porters');assert(C.select(s,[...s.selected,second]));
const intro=read(s,'accept_intro'),id=C.dispatchAccess(s).offer;
assert.equal(intro.offerId,id);assert(feature(intro,'dispatch_intro').unlocked);
assert(!feature(intro,'dispatch').unlocked);
{
  const full=reload(s);
  for(const who of [hero,second]){
    const c=full.characters[who];c.accessory1='empty-accessory1';c.accessory2='empty-accessory2';c.inventory={potion:1};
    assert.equal(C.inventoryCapacity(full,who),1);
    assert(!C.acceptIntro(full,id,who));
  }
  const blocked=read(full,'prepare_cargo');
  assert(!feature(blocked,'dispatch_intro').unlocked);
  assert.equal(blocked.offerId,null);
  delete full.characters[second].inventory.potion;
  assert.equal(read(full,'accept_intro').offerId,id);
  assert(C.acceptIntro(full,id,second));
  console.log('PASS full bags, then only second carrier can receive');
}
const [initial,accepted]=bridge([load(s),act('acceptIntro',id,hero)]);
assert.equal(initial.campaign.dispatchAccess.offer,initial.campaign.guidance.offerId);
assert(accepted.ok&&accepted.campaign.activeQuest.id===id);
assert.equal(accepted.campaign.guidance.nextAction,'depart');
assert(C.acceptIntro(s,id,hero));s=reload(s);read(s,'depart','dispatch_intro');
travel(s,s.activeQuest.to);read(s,'deliver','dispatch_intro');assert(C.completeQuest(s));
assert(feature(read(s,'none','complete'),'dispatch').unlocked);
assert(C.acknowledge(s));read(s,'none','complete');
console.log('PASS real first delivery, return load, two porters, designated intro, end on settlement',id);
