'use strict';
const assert=require('node:assert/strict');
const B=require('./campaign-battle.js');
const T=require('./trials/hard-threat.cjs');
const unit=(state,id)=>state.units.find(u=>u.id===id);
const act=(s,k,t=null)=>assert(B.act(s,k,t,()=>0.4));
const realRandom=Math.random;
function run(opening){
  const s=T.create(B,true), beforeScout=unit(s,'scout').hp, beforeMage=unit(s,'enemy-mage').hp;
  if(opening==='press')act(s,'action_attack','enemy-mage');
  else act(s,'action_move',15);
  act(s,'action_move',33);
  const scout=unit(s,'scout'), mage=unit(s,'enemy-mage');
  const first={scout:scout.hp,mage:mage.hp,poison:scout.fogPoison||0};
  assert.equal(s.hardThreat.resolved,'landed');
  assert.equal(unit(s,'guard').fogPoison,undefined);
  if(opening==='press'){
    assert.equal(first.mage,beforeMage-23);
    assert.equal(first.scout,beforeScout-14);
    assert.equal(first.poison,3);
    assert.deepEqual(B.poisonFogPreview(s,scout),{turns:3,damage:10,hpAfter:81});
  }else{
    assert.equal(first.mage,beforeMage);
    assert.equal(first.scout,beforeScout);
    assert.equal(first.poison,0);
  }
  assert.equal(s.actor,'archer');
  act(s,'action_attack',mage.id);
  const afterArcher=mage.hp;
  assert.equal(afterArcher,opening==='press'?0:21);
  for(let i=0;i<100&&!s.result;i++){
    const a=unit(s,s.actor);
    const chosen=a.job==='job_porter'?{kind:'action_defend',target:null}:B.chooseAction(s,a);
    const valid=B.legal(s,chosen.kind,chosen.target);
    act(s,valid?chosen.kind:'action_defend',valid?chosen.target:null);
  }
  assert(s.resultKind==='annihilation'||s.resultKind==='breakthrough');
  assert(s.log.some(x=>x.includes('毒 10 ダメージ'))===(opening==='press'));
  return {opening,first,afterArcher,end:{result:s.resultKind,actions:s.actions,hp:s.units.filter(u=>u.side==='ally').map(u=>[u.id,u.hp])}};
}
try{
  Math.random=()=>0.4;
  const rows=[run('retreat'),run('press')];
  const fatal=T.create(B,true), scout=unit(fatal,'scout'),mage=unit(fatal,'enemy-mage');
  scout.hp=5;scout.fogPoison=2;
  assert(!B.act(fatal,'action_move',49));assert.equal(scout.hp,5);assert.equal(scout.fogPoison,2);
  act(fatal,'action_attack',mage.id);assert.equal(scout.hp,0);assert.equal(mage.hp,mage.max);
  assert(fatal.log.some(x=>x.includes('選んだ行動は実行しない')));
  const ordinary=T.create(B);act(ordinary,'action_defend');act(ordinary,'action_defend');
  assert(ordinary.units.every(u=>!u.fogPoison));
  console.log('PASS_POISON_FIELD',JSON.stringify(rows));
}finally{Math.random=realRandom;}