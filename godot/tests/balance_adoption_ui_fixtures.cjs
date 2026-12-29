'use strict';
const assert=require('node:assert/strict'),C=require('../../native/campaign.js');
const y='character_yuno',m='character_mirei',t='character_teo';
const pack=s=>JSON.parse(C.serialize(s));
function fresh(){const s=C.create();assert(C.select(s,[y,m,t]));s.gold=900;return s;}
const s=fresh();assert(s.balanceRevision===1);
const q=C.board(s).find(o=>o.rewardType==='money'&&!o.eventId);assert(C.accept(s,q.id,y));
const accepted=pack(s);
s.location=q.to;s.activeQuest.elapsedHours=q.deadline;
Object.assign(s.characters[m],{hp:0,rescueUntil:s.worldTime+10});
assert(C.completeQuest(s));assert(s.result.xpRecipients.includes(y)&&!s.result.xpRecipients.includes(m));
const result=pack(s);
process.env.NODE_ENV='test';process.env.NATIVE5525_TEST_LEGACY_BALANCE='1';
const old=fresh();const oq=C.board(old).find(o=>o.rewardType==='money'&&!o.eventId);assert(C.accept(old,oq.id,y));
module.exports={accepted,result,old:pack(old)};

