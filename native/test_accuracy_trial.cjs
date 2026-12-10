'use strict';
const assert=require('node:assert/strict');
const {spawnSync}=require('node:child_process');
const requests=[];
const view={op:'view'}, target='enemy-mage';
const unit=(s,id)=>s.units.find(u=>u.id===id);
const cases=[
  {kind:'action_attack',choice:target,rates:[80,95],hits:[false,true]},
  {kind:'action_attack',choice:target,rates:[80,80],hits:[true,true]},
  {kind:'action_skill',choice:'scout',rates:[80,75],hits:[true,false]}
];
for(const [accuracyCase,c] of cases.entries()){
  for(const accuracyPolicy of ['flat','situational']){
    const preview={op:'preview',kind:c.kind,target:c.choice};
    requests.push({op:'reset',scenario:'accuracy-trial',accuracyCase,accuracyPolicy},preview,preview,{op:'hover_preview',kind:c.kind,uid:target},view,{op:'act',kind:c.kind,target:c.choice});
  }
}
requests.push({op:'reset',scenario:'hard-threat'},{op:'hover_preview',kind:'action_attack',uid:target});
const r=spawnSync(process.execPath,[require.resolve('./bridge.cjs')],{input:requests.map(x=>JSON.stringify(x)).join('\n')+'\n',cwd:__dirname,encoding:'utf8'});
assert.equal(r.status,0,r.stderr);
const rows=r.stdout.trim().split('\n').map(JSON.parse);
for(const [i,c] of cases.entries()){
  let earlier;
  for(let j=0;j<2;j++){
    const [first,peek,peekAgain,hover,afterPeek,result]=rows.slice(i*12+j*6,i*12+j*6+6);
    assert([first,peek,peekAgain,hover,afterPeek,result].every(x=>x.ok));
    assert.deepEqual(peek,peekAgain);
    assert.deepEqual(first.state,afterPeek.state);
    const {state}=result;
    const tested=state.accuracyTrial.last.find(x=>x.target===target);
    assert.equal(tested.percent,c.rates[j]);
    assert.equal(peek.preview.trialAccuracy,c.rates[j]);
    assert.equal(hover.hover.accuracy,c.rates[j]);
    assert.equal(tested.hit,c.hits[j]);
    assert.equal(tested.hit,tested.roll<tested.percent/100);
    assert.equal(state.actions,first.state.actions+1);
    assert.notEqual(state.actor,first.state.actor);
    if(c.kind==='action_attack'){
      const predicted=peek.preview.damagePreview.find(x=>x.targetId===target);
      assert(predicted.hpLoss>0);
      assert.equal(unit(first.state,predicted.recipientId).hp-unit(state,predicted.recipientId).hp,tested.hit?predicted.hpLoss:0);
    } else {
      const before=unit(first.state,'scout'),after=unit(state,'scout');
      assert.equal(after.mp,before.mp-1);
      assert.equal(!!unit(state,target).skipNextTurn,tested.hit);
      assert(state.hardThreat.active,'foot sweep delays rather than cancels a cast');
      assert.equal(peek.preview.effectPreview.find(t=>t.id===target).skipChance,c.rates[j]/100);
    }
    if(j){
      const settings=stripped=>{const c=structuredClone(stripped); delete c.accuracyTrial.policy;return c;};
      assert.deepEqual(settings(first.state),settings(earlier.state));
      assert.equal(tested.roll,earlier.roll);
    } else earlier={state:first.state,roll:tested.roll};
    console.log('PASS pair='+String(i+1)+' policy='+first.state.accuracyTrial.policy+' rate='+tested.percent+' roll='+tested.roll.toFixed(6)+' hit='+tested.hit);
  }
}
assert(!rows.at(-2).state.accuracyTrial);
assert.equal(rows.at(-1).hover.accuracy,100);
console.log('PASS_ACCURACY_TRIAL_NATIVE');
