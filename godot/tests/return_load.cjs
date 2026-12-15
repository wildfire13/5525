'use strict';
// Compare Godot's normal single-party view with the native weightLoads projection.
const C = require('../../native/campaign.js');
const assert = require('node:assert/strict');
let s = C.create();
const cases = {};
function capture(name) {
  assert(C.validate(s).ok, C.validate(s).error);
  cases[name] = {save: JSON.parse(C.serialize(s)), loads: C.dispatch.view(s).parties[0].loads};
}
for (const [name, id] of [['one','character_shion'], ['two','character_merina']]) {
  Object.assign(s.characters[id], {hp:0, rescueUntil:name==='one'?12:9});
  capture(name);
}
assert(C.inn(s));
capture('restored');
assert(C.depart(s,'east'));
assert(C.travel(s,'safe',()=>0));
assert(C.begin(s));
for (const u of s.battle.units) {
  if (u.side==='enemy' || u.id==='character_shion') u.hp=0;
}
Object.assign(s.battle,{actor:null,resultKind:'annihilation',result:'勝利！ ミラーマッチを制した。'});
capture('victory');
s = C.create();
assert(C.accept(s,'astaris-east-0-0','character_yuno'));
Object.assign(s,{location:'east',worldTime:6,hours:6});
Object.assign(s.characters.character_shion,{hp:0,rescueUntil:16});
assert(C.completeQuest(s));
assert.equal(s.result.xp,0);
capture('delivery');
process.stdout.write(JSON.stringify(cases).replace(/[^\x00-\x7f]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
