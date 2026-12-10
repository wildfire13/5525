'use strict';

const HARD = require('./hard-threat.cjs');
// Only these three matched scenarios exist. Policy is the only difference
// within a pair; seed, party, enemy positions, and all other rules are shared.
const CASES=[{weather:'clear',seed:1001},{weather:'fog',seed:2213},{weather:'clear',seed:3326}];
const POLICIES=['flat','situational'];
function create(B,{accuracyPolicy,accuracyCase}={}){
  const policy=POLICIES.includes(accuracyPolicy)?accuracyPolicy:'flat';
  const index=Number.isInteger(accuracyCase)&&CASES[accuracyCase]?accuracyCase:0;
  const s=HARD.create(B);
  const {weather,seed}=CASES[index];
  s.accuracyTrial={policy,index,weather,seed,last:[]};
  return s;
}
function chance(s,actor,kind,skill) {
  const t=s.accuracyTrial;
  if(!t||actor.side!=='ally'||!(kind==='action_attack'||kind==='action_skill'&&skill==='skill_leg_sweep'))return null;
  if(t.policy==='flat')return 80;
  if(skill==='skill_leg_sweep'&&kind==='action_skill')return 75;
  return t.weather==='fog'?80:95;
}
function roll(s,actor,kind,target){
  const key=[s.accuracyTrial.seed,s.actions,actor.id,kind,target].join(':');
  let hash=0x811c9dc5;
  for(let i=0;i<key.length;i++)hash=Math.imul(hash^key.charCodeAt(i),0x01000193);
  hash^=hash>>>16;hash=Math.imul(hash,0x7feb352d);
  hash^=hash>>>15;hash=Math.imul(hash,0x846ca68b);
  hash^=hash>>>16;
  return (hash>>>0)/0x100000000;
}
function attempt(s,actor,kind,target,percent,{assumeHit=false}={}){
  if(assumeHit)return true; // Detached forecast: explain the effect on a hit, not the unseen roll.
  const drawn=roll(s,actor,kind,target),hit=drawn<percent/100;
  s.accuracyTrial.last.push({actor:actor.id,kind,target,percent,roll:drawn,hit});
  return hit;
}
module.exports={create,chance,roll,attempt};
