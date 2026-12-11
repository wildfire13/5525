'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js');
const plan={name:'ミレイ',race:'human',job:'job_scout',sex:'female',voiceKey:'recruit-guard-human-male'};
const id='character_rio_registered';
const reload=s=>C.deserialize(C.serialize(s));
const start=()=>{const s=C.create({returningPlayer:false});assert(C.createPlayer(s,{job:'job_porter',skipTutorial:true}));return s;};
function finishOpening(late=false){
  const s=start(), owner=s.playerProfile.memberId;
  assert(C.accept(s,'astaris-east-0-0',owner));
  // Isolate the real completion transaction from travel randomness.
  s.location='east';
  s.activeQuest.elapsedHours=s.activeQuest.deadline+(late?1:0);
  assert(C.completeQuest(s));
  return s;
}
if(process.argv[2]==='--receipt-fixture'){
  const save=C.serialize(finishOpening());
  if(process.argv[3])require('node:fs').writeFileSync(process.argv[3],save,{encoding:'utf8',flag:'wx'});
  else console.log(save);
  process.exit(0);
}
const noBook=start();
assert(!C.registerMember(noBook,plan));
const late=finishOpening(true);
assert(!late.registrationBook);
let s=finishOpening();
assert.equal(s.result.registrationReward,true);
assert.equal(s.registrationBook,true);
assert(!C.completeQuest(s));
s=reload(s);
assert.equal(s.registrationBook,true);
const before=C.serialize(s);
for(const opts of [{...plan,voiceKey:'bad'},{...plan,name:''},{...plan,name:'too long '.repeat(4)}]){
  assert(!C.registerMember(s,opts));
  assert.equal(C.serialize(s),before);
}
assert(C.registerMember(s,plan));
assert.equal(s.registrationBook,undefined);
assert.equal(s.selected.length,1);
assert(!C.registerMember(s,plan));
s=reload(s);
const saved=C.view(s).roster.find(u=>u.id===id);
assert(saved.registered);
assert.equal(saved.name,plan.name);
assert.equal(saved.voiceKey,plan.voiceKey);
assert.equal(saved.job,plan.job);
assert.equal(s.characters[id].weapon,s.characters.character_rio.weapon);
assert(C.acknowledge(s));
assert(!C.select(s,[...s.selected,id]));
// Guild step begins back at headquarters; travel has separate integration tests.
const edited={id,name:'アデル',voiceKey:plan.voiceKey};
assert(!C.editRegisteredMember(s,edited));
s.location='astaris';
const gold=s.gold;
assert(!C.editRegisteredMember(s,{...edited,id:s.playerProfile.memberId}));
assert(!C.editRegisteredMember(s,{...edited,name:''}));
assert(C.editRegisteredMember(s,edited));
assert.equal(s.gold,gold);
s=reload(s);
assert.equal(s.registeredMember.name,edited.name);
assert(C.editRegisteredMember(s,{...edited,name:plan.name}));
assert(C.select(s,[...s.selected,id]));
s=reload(s);
assert(s.selected.includes(id));
const removal=reload(s);
const unchanged=C.serialize(removal);
assert(!C.deleteRegisteredMember(removal,s.playerProfile.memberId));
assert.equal(C.serialize(removal),unchanged);
assert.deepEqual(C.view(removal).registeredMember.lostEquipment,['ステルスマント']);
const weapon=removal.characters[id].weapon;
const previous=removal.warehouse[weapon]||0;
assert(C.deleteRegisteredMember(removal,id));
assert.equal(removal.warehouse[weapon],previous+1);
assert(!removal.warehouse['stealth-cloak']);
assert(!reload(removal).characters[id]);
assert(!C.deleteRegisteredMember(removal,id));
assert(C.depart(s,'east'));
assert(C.travel(s,'short',()=>0.25));
assert.equal(s.phase,'deployment');
const unit=s.battle.units.find(u=>u.id===id);
assert.equal(unit.name,plan.name);
assert.equal(unit.voiceKey,plan.voiceKey);
assert(C.begin(s));
s=reload(s);
assert(s.battle.units.some(u=>u.id===id&&u.name===plan.name&&u.voiceKey===plan.voiceKey));
console.log('PASS: canonical reward, late/no-book/invalid/duplicate-name, consume once, reload, guild join, first battle & voice mapping');
