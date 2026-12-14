'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js'),D=C.desk;
const A='party-1',B='party-2',a='character_yuno',b='character_teo';
const fresh=()=>{
  const s=C.create({returningPlayer:false});
  assert(C.createPlayer(s,{race:'human',sex:'female',job:'job_porter',name:'ナギ'}));
  assert(C.tutorialAction(s,'intro_done'));
  return s;
};
const test=(name,fn)=>{fn();console.log('PASS',name);};
const run=(s,cmd,...args)=>assert(D.run(s,cmd,D.view(s).key,...args),cmd);
const reload=s=>C.deserialize(C.serialize(s));
const pair=()=>{const s=fresh();run(s,'split',b);return s;};
const give=(s,q)=>D.run(s,'handoff',q.key,q.from,q.to,q.item);
function unchanged(s,fn){
  const copy=structuredClone(s);
  assert.equal(fn(),false);
  assert.deepEqual(s,copy);
}
test('split hires once, merge only at home, formation keeps the player',()=>{
  const s=fresh();
  const gold=s.gold;
  unchanged(s,()=>D.run(s,'split',D.view(s).key,a));
  run(s,'split',b);
  assert.equal(s.gold,gold-2);
  run(s,'merge');run(s,'split',b);
  assert.equal(s.gold,gold-2);
  run(s,'move','east');
  unchanged(s,()=>D.run(s,'merge',D.view(s).key));
  run(s,'cancel');assert.equal(s.worldTime,0);
  assert.deepEqual(s.selected,[a]);
});
test('two current board deliveries, standard pay, concurrent events, no duplicate order or reward',()=>{
  let s=pair();
  run(s,'accept','astaris-east-0-0');
  run(s,'focus',B);
  unchanged(s,()=>D.run(s,'accept',D.view(s).key,'astaris-east-0-0'));
  run(s,'accept','astaris-west-0-1');
  assert.equal(D.handoff(s,a,b,s.activeQuest.cargoItemId),null);
  assert.equal(D.handoff(s,b,a,s.dispatch.parties[1].activeQuest.cargoItemId),null);
  run(s,'move','west');run(s,'focus',A);run(s,'move','east');
  assert.equal(s.worldTime,0);
  for(let i=0;i<2;i++){
    run(s,'advance');s=reload(s);
    const pending=D.view(s).pending;
    assert.equal(pending.length,i?4:2);
    for(const e of pending){
      const key=D.view(s).key;
      run(s,'respond',e.partyId,e.id);
      s=reload(s);
      unchanged(s,()=>D.run(s,'respond',key,e.partyId,e.id));
    }
  }
  assert.equal(s.worldTime,10);
  assert.equal(s.gold,295);assert.equal(s.completed,2);
  assert.equal(D.view(s).parties[1].settlement.xp,150);
  assert.equal(D.view(s).parties[0].settlement.gold,117);
  assert(!D.view(s).together);
  assert.equal(D.handoff(s,a,b,'bandage'),null);
});
test('rest recovers only its own team once, move follows the clock, stop and resume with focus retained',()=>{
  let s=pair();
  s.characters[a].hp=10;s.characters[b].hp=11;
  run(s,'rest');run(s,'focus',B);run(s,'move','east');run(s,'focus',A);
  const old=D.view(s).key;
  run(s,'advance');
  assert.equal(s.worldTime,2);assert.equal(s.characters[a].hp,70);assert.equal(s.characters[b].hp,11);
  unchanged(s,()=>D.run(s,'advance',old));
  run(s,'advance');s=reload(s);
  assert.equal(s.characters[a].hp,70);
  assert.equal(D.view(s).parties[1].remaining,5);
  unchanged(s,()=>D.run(s,'advance',D.view(s).key));
  unchanged(s,()=>D.run(s,'merge',D.view(s).key));
  run(s,'respond',B,2,'safe');
  assert.equal(D.view(s).focus,A);
  assert.equal(D.view(s).parties[1].remaining,9);
  run(s,'advance');assert.equal(s.worldTime,14);
});
test('handoff validates two parties, read-only preview, one unit, true Wt, reverse, no time or duplicate',()=>{
  let s=pair();
  s.characters[a].inventory.potion=3;
  const copy=C.serialize(s);
  const q=D.handoff(s,a,b,'potion');
  assert.equal(C.serialize(s),copy);
  assert.equal(q.after.total,q.before.total+1);
  assert.equal(q.after.overloaded,q.after.total>q.after.limit);
  assert.equal(D.handoff(s,a,a,'potion'),null);
  assert(give(s,q));unchanged(s,()=>give(s,q));
  s=reload(s);unchanged(s,()=>give(s,q));
  assert.equal(s.characters[a].inventory.potion,2);
  assert.equal(s.characters[b].inventory.potion,1);
  assert.equal(D.view(s).parties[1].loads[b].total,q.after.total);
  run(s,'focus',B);assert(give(s,D.handoff(s,b,a,'potion')));
  assert.equal(s.characters[a].inventory.potion,3);
  assert(!s.characters[b].inventory.potion);
  assert.equal(s.worldTime,0);
});
test('load invalidates even an unused preview, and item substitution cannot reuse a quote',()=>{
  let s=pair();s.characters[a].inventory.potion=2;
  const q=D.handoff(s,a,b,'bandage');
  unchanged(s,()=>give(s,{...q,item:'potion'}));
  s=reload(s);
  unchanged(s,()=>give(s,q));
  assert(give(s,D.handoff(s,a,b,'bandage')));
});
for(const [label,change] of [
  ['new town',s=>s.dispatch.parties[1].location='east'],
  ['moving',s=>run(s,'move','west')],
  ['rest registered',s=>run(s,'rest')],
  ['battle',s=>{s.phase='battle';s.battle={};}],
  ['owner lost item',s=>delete s.characters[a].inventory.bandage],
  ['equipped after preview',s=>s.characters[a].armor='bandage'],
  ['downed recipient',s=>s.characters[b].hp=0],
  ['membership changed',s=>run(s,'merge')]
])test('commit rejects '+label+' without partial mutation',()=>{
  const s=pair(),q=D.handoff(s,a,b,'bandage');
  change(s);assert.equal(D.handoff(s,a,b,'bandage'),null);
  unchanged(s,()=>give(s,q));
});
test('reject important, equipped, unknown and quest keys even if supplied as inventory entries',()=>{
  for(const key of ['registrationBook','quest-cargo:33','armor-cloth','unknown']){
    const s=pair();s.characters[a].inventory[key]=1;
    assert.equal(D.handoff(s,a,b,key),null);
    unchanged(s,()=>D.run(s,'handoff',D.view(s).key,a,b,key));
  }
});
test('regular bridge rejects dispatch commands and isolated two-party loads without replacing its slot',()=>{
  const bridge=require('./bridge.cjs');
  const before=bridge.handle({op:'campaign_start'});
  assert(before.ok&&!before.campaign.desk);
  const save=()=>bridge.handle({op:'campaign_save'}).data;
  const original=save();
  assert(!bridge.handle({op:'campaign',action:'desk',args:['split','x',b]}).ok);
  assert(!bridge.handle({op:'campaign_load',data:JSON.parse(C.serialize(pair()))}).ok);
  assert.deepEqual(save(),original);
});
test('base-only member reassignment preserves one porter on both sides and contracts',()=>{
  const s=fresh(),id='character_mirei';
  assert(C.select(s,[a,id]));run(s,'split',b);
  const before=s.gold;
  run(s,'assign',id);
  assert.deepEqual(reload(s).dispatch.parties[1].selected,[b,id]);
  run(s,'focus',B);
  unchanged(s,()=>D.run(s,'assign',D.view(s).key,b));
  run(s,'assign',id);
  assert.deepEqual(reload(s).selected,[a,id]);assert.equal(s.gold,before);
});
for(const n of [5,6])test('Wt limit at 14 and one over with potion count '+n,()=>{
  const s=pair();
  s.characters[b].accessory2='empty-accessory2';
  s.characters[b].inventory.potion=n;
  const q=D.handoff(s,a,b,'bandage');
  assert.equal(q.after.total,n+9);assert.equal(q.after.limit,14);
  assert.equal(q.after.overloaded,n===6);
  assert(give(s,q));
  assert.equal(D.view(reload(s)).parties[1].routes[0].duration,n===6?10:6);
});
