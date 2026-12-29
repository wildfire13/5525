'use strict';
const assert=require('node:assert/strict'),C=require('./campaign.js'),R=require('./road-encounters.cjs'),D=C.desk;
const reload=s=>C.deserialize(C.serialize(s));
const carrier='character_yuno',other='character_teo',guard='character_mirei';
function fresh(){
  const s=C.create({returningPlayer:false,roadTrial:'60/20'});
  assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true,difficulty:'hard'}));
  Object.assign(s,{gold:900,completed:2,boardRound:2,sequence:2});
  assert(C.select(s,[carrier,guard,other]));
  return s;
}
function pin(s,party,token,match){
  for(let i=0;i<1000;i++){
    s.roadTrial.seed=String(i).padStart(36,'0');
    const draw=stage=>R.roll(s.roadTrial,party,token,'astaris','north',stage);
    if(match(draw(0),draw(1)))return;
  }
  assert.fail('missing paired seed');
}
assert(!R.occurs(0,0)&&R.occurs(.99999999,100)&&!R.occurs(.6,60));
assert.equal(R.rates(C.create(),null),null);
assert.equal(R.rates({...fresh(),tutorial:{active:true}},null),null);
assert.equal(R.rates(fresh(),{id:'sluice-bell'}),null);
assert.equal(R.rates(fresh(),{id:'astaris-east-2-0',dispatchIntro:true}),null);
for(const profile of R.profiles){
  const policy=R.create(profile);policy.seed='0'.repeat(36);
  const counts=profile.split('/').map(rate=>{
    let hits=0;
    for(let i=0;i<10000;i++)hits+=Number(R.occurs(R.roll(policy,'party-1',i,'astaris','north',0),Number(rate)));
    assert(Math.abs(hits-100*Number(rate))<200);return hits;
  });
  console.log('PASS 10000 segments',profile,counts);
}
const offer='astaris-north-2-1';
{
  let s=fresh();assert(C.accept(s,offer,carrier)&&C.depart(s,'north'));
  pin(s,'party-1',s.journey.token,(a,b)=>a>=.2&&a<.6&&b>=.2);
  const before=C.serialize(s),v=C.view(s);
  assert.equal(v.roadConditions.safe.encounterPercent,20);
  assert.equal(C.serialize(s),before);
  for(let i=0;i<2;i++){
    const test=reload(s);assert(C.travel(test,'short'));assert.equal(test.phase,'deployment');
  }
  assert(C.travel(s,'safe'));assert.equal(s.phase,'camp');
  s=reload(s);assert(C.onward(s));const final=C.forecast(s,'safe');
  assert(C.travel(s,'safe'));s=reload(s);assert.equal(s.phase,'arrival');
  assert.equal(s.journey.hours,final.minHours);
  assert(C.arrive(s)&&C.completeQuest(s));assert.equal(s.result.quality,'S');
  assert(!C.completeQuest(reload(s)));
  console.log('PASS single deployment vs no combat, both segments, timing, S, reload');
}
function run(s,cmd,...args){assert(D.run(s,cmd,D.view(s).key,...args),cmd);}
for(const [choice,battle] of [['short',true],['safe',false],['safe',true],['short',false]]){
  let s=fresh();assert(C.dispatch.splitParty(s,[other,guard]));
  const id='party-2';run(s,'focus',id);run(s,'accept',offer);
  pin(s,id,s.dispatch.parties[1].activeQuest.token,a=>choice==='safe'&&battle?a<.2:choice==='short'&&!battle?a>=.6:a>=.2&&a<.6);
  run(s,'move','north');run(s,'cancel');run(s,'move','north');run(s,'advance');
  run(s,'focus','party-1');run(s,'focus',id);
  const view=D.view(s),event=view.pending[0],q=view.parties[1].roadChoices[choice];
  const before=C.serialize(s);
  assert.equal(D.run(s,'respond',view.key,id,event.id,'fight'),false);
  assert.equal(C.serialize(s),before);
  const legacy=reload(s);delete legacy.roadTrial;
  run(legacy,'respond',id,event.id,'fight');
  assert(reload(legacy).dispatch.encounter);
  for(let i=0;i<2;i++){
    const t=reload(s);run(t,'respond',id,event.id,choice);
    assert.equal(!!t.dispatch.encounter,battle);
    if(t.dispatch.encounter){
      assert(reload(t).dispatch.encounter);const f=D.field(t);assert(C.begin(f));
      for(const u of f.battle.units.filter(u=>u.side==='enemy'))u.hp=0;
      assert(C.act(f,'action_defend',null));assert(D.finish(t));
    }
    const resumed=reload(t);run(resumed,'advance');
    assert.equal(resumed.worldTime,battle?q.arrivalIfBattle:q.arrivalAt);
    run(resumed,'respond',id,D.view(resumed).pending.find(e=>e.kind==='delivery').id);
    assert.equal(reload(resumed).dispatch.parties[1].settlement.quality,'品質S（無傷）');
  }
  console.log('PASS dispatch focus, cancellation, loading, road and settlement',choice,battle);
}
{
  const rows=[{op:'campaign_start',returningPlayer:false},{op:'campaign_save'}];
  const bridge=(commands,profile)=>require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    env:{...process.env,NATIVE5525_ROAD_TRIAL:profile},input:commands.map(JSON.stringify).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000}).trim().split('\n').map(JSON.parse);
  const [,saved]=bridge(rows,'80/40');
  assert.equal(saved.data.state.roadTrial.profile,'80/40');
  const [,loaded]=bridge([{op:'campaign_load',data:saved.data},rows[1]],'40/10');
  assert.deepEqual(loaded.data.state.roadTrial,saved.data.state.roadTrial);
  console.log('PASS bridge campaign_start, new process ignores changed trial profile on resume');
}
