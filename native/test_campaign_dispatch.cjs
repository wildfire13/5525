'use strict';
const assert=require('node:assert/strict'),C=require('./campaign'),B=require('./campaign-battle');
const {inbox}=require('./dispatch-guidance.cjs');
const a='character_yuno',b='character_teo',restore=s=>C.deserialize(C.serialize(s));
const test=(name,fn)=>{fn();console.log('PASS',name);};
let seed=2;
const draw=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
Math.random=draw;
function travel(s,to){
  assert(C.depart(s,to));
  for(let stage=0;stage<2;stage++){
    assert(C.travel(s,'short',draw));
    if(s.phase==='arrival')break;
    assert(C.begin(s));
    for(let turn=0;turn<220&&!s.battle.result;turn++){
      const battle=structuredClone(s.battle);
      const {kind,target}=B.chooseAction(battle,battle.units.find(u=>u.id===battle.actor));
      assert(C.act(s,kind,target));
    }
    assert(C.finishBattle(s)&&!s.result);
    if(!stage){assert(C.rest(s));assert(C.onward(s));}
  }
  assert(C.arrive(s));
}
function home(){
  let s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{skipTutorial:true}));
  assert(C.select(s,['character_mirei','character_rio','character_merina','character_shion',a]));
  for(const id of ['astaris-east-0-0','east-astaris-1-1']){
    assert(C.accept(s,id,a));travel(s,s.activeQuest.to);
    assert(C.completeQuest(s));assert(C.acknowledge(s));
    if(C.view(s).inn.available&&C.view(s).inn.needsRecovery)assert(C.inn(s));
    assert(!C.dispatchAccess(s).offer);
  }
  assert(C.select(s,[...s.selected,b]));
  return restore(s);
}
function seedSlot(s){
  const root=process.env.CAMPAIGN_456_QA_ROOT;
  const path=require('node:path');
  assert(root&&path.isAbsolute(root)&&path.resolve(process.env.NATIVE5525_USER_DATA_DIR||'')===path.resolve(path.join(root,'gate0-profile')));
  require('node:fs').writeFileSync(path.join(root,'gate0-profile','autosave.json'),C.serialize(s),{flag:'wx'});
}
test('two porters alone cannot open or accept',()=>{
  const s=C.create();assert(C.select(s,[...s.selected,b]));
  assert(!C.acceptIntro(s,'astaris-east-0-0',a));assert(!C.dispatchAccess(s).offer);
});
let s=home();
if(process.argv.includes('--seed'))seedSlot(s);
test('old home slot requires two living porters and the designated posting',()=>{
  const copy=restore(s);
  assert(C.select(copy,copy.selected.filter(id=>id!==b)));
  assert(!C.dispatchAccess(copy).offer);
  assert(!C.acceptIntro(s,C.board(s)[1].id,a));
  assert(!C.dispatchAccess(s).open);
  const stale=restore(s);
  const id=C.dispatchAccess(stale).offer;
  assert(C.select(stale,stale.selected.filter(x=>x!==b)));
  assert(!C.acceptIntro(stale,id,a));
  assert(C.select(stale,[...stale.selected,b]));
  assert(C.acceptIntro(stale,id,b));assert(C.depart(stale,stale.activeQuest.to));
  assert(C.travel(stale,'short',()=>0.3));assert(C.retreat(stale));assert(!C.dispatchAccess(restore(stale)).open);
});
test('real outbound delivery, no automatic split or repeat after reload',()=>{
  const id=C.dispatchAccess(s).offer,q=C.board(s).find(x=>x.id===id);
  assert(q&&C.acceptIntro(s,id,a));s=restore(s);
  assert(!C.dispatchAccess(s).open&&s.activeQuest.dispatchIntro);
  assert(!C.acceptIntro(s,id,a));travel(s,q.to);
  assert(!C.dispatchAccess(s).open);
  assert(C.completeQuest(s));s=restore(s);
  assert.equal(s.result.gold,Math.floor(q.reward*(s.result.outcome==='late'?0.65:1)));
  assert(C.dispatchAccess(s).open);
  assert(!C.completeQuest(s));assert(C.acknowledge(s));
  if(C.view(s).inn.available&&C.view(s).inn.needsRecovery)assert(C.inn(s));
  travel(s,'astaris');assert(C.acknowledge(s));s=restore(s);
  assert.equal(s.dispatch.parties.length,1);
  if(process.argv.includes('--opened'))seedSlot(s);
  // #470 isolates simultaneous arrivals. Keep the real poisoned return as a control.
  const clean=restore(s);
  assert.equal(clean.characters[a].roadPoison,true);
  delete clean.characters[a].roadPoison;
  if(process.argv.includes('--resume'))seedSlot(clean);
  for(const initial of [s,clean]){
    const state=restore(initial),poisoned=initial===s;
    const view=()=>C.desk.view(state);
    const run=(action,...args)=>assert(C.desk.run(state,action,view().key,...args),action);
    run('split',b);
    run('accept','astaris-east-4-0',a);run('move','east');
    run('focus','party-2');run('accept','astaris-west-4-1',b);run('move','west');
    run('advance');
    run('respond','party-1',1,'short');run('respond','party-2',2,'short');
    run('advance');
    assert.equal(state.worldTime,58);
    assert.equal(view().pending.length,poisoned?2:4);
    assert.deepEqual(view().inbox.map(e=>e.partyId),poisoned?['party-2']:['party-1','party-2']);
    assert.equal(state.characters[a].hp,poisoned?0:initial.characters[a].hp);
    if(poisoned){
      const result=state.dispatch.parties[0].settlement;
      assert(result.freightFailed && result.outcome==='failed');
      assert.equal(result.gold,0);
      assert.equal(state.characters[a].rescueUntil,82);
    }
  }
  assert(!C.dispatchAccess(s).offer);
  assert(C.desk.run(s,'split',C.desk.view(s).key,b));s=restore(s);
  assert.equal(s.dispatch.parties.length,2);
  assert(C.desk.run(s,'merge',C.desk.view(s).key));
  assert(C.dispatchAccess(restore(s)).open);
});
test('only matching party, timestamp and nonempty trip collapse; already read stays read',()=>{
  const e={kind:'arrival',partyId:'party-1',tripId:'party-1/3',at:10};
  const d={...e,kind:'delivery'};
  for(const extra of [{partyId:'party-2'},{tripId:'party-1/4'},{at:9},{kind:'rest'},{tripId:null}]){
    const x={...e,...extra};assert.deepEqual(inbox([x,d]),[x,d]);
  }
  assert.deepEqual(inbox([d]),[d]);assert.deepEqual(inbox([e]),[e]);
  assert.deepEqual(inbox([e,d]),[{...d,includesArrival:true}]);
});
