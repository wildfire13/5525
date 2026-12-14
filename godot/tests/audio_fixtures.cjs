'use strict';
// Synthetic validated saves; no personal files and no writes.
const C=require('../../native/campaign.js'),B=require('../../native/campaign-battle.js');
const voices=require('../../native/assets/event-voices/manifest.json').characters;
const assert=require('node:assert/strict');
const s=C.create();
assert(C.depart(s,'north'));assert(C.travel(s,'safe',()=>0));assert(C.begin(s));
const b=s.battle,g=b.units.find(u=>u.side==='ally'&&u.job==='job_warrior'&&s.selected.includes(u.id)&&voices[u.voiceKey]?.attack),e=b.units.find(u=>u.side==='enemy');
assert(g&&B.recruitRoster.some(u=>u.id===g.id),'attack actor is a real selected current-roster recruit with an exact-ID voice');
for(const u of b.units){u.next=1000000;if(u.side==='enemy')u.hp=0;}
g.next=1;b.actor=g.id;g.pos=24;e.pos=25;e.hp=1;
assert(C.validate(s).ok,C.validate(s).error);
const start=JSON.parse(C.serialize(s));
// The fixture requires a finishing hit, not an accuracy roll.
const draw=Math.random;
try { Math.random=()=>0; assert(C.act(s,'action_attack',e.id)); }
finally { Math.random=draw; }
assert(s.battle.result);
assert(C.validate(s).ok,C.validate(s).error);
const output=JSON.stringify({start,finished:JSON.parse(C.serialize(s)),enemy:e.id,actor:g.id});
console.log(output.replace(/[^\x00-\x7F]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
