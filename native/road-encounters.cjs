'use strict';
const {createHash,randomUUID}=require('node:crypto');
// Comparison profiles are pinned when the slot is created. Old slots never
// inherit a new policy just because the launching environment changed.
const profiles=['80/40','60/20','40/10'];
function create(profile){
  if(!profiles.includes(profile))throw new Error('未知の街道試験条件');
  return {profile,seed:randomUUID()};
}
function valid(policy){
  return policy===undefined||!!policy&&profiles.includes(policy.profile)&&typeof policy.seed==='string'&&/^[a-f0-9-]{36}$/.test(policy.seed);
}
function rates(s,q,leg=s.journey){
  if(q?.legacyBalance||leg?.legacyBalance)return null;
  if(!s.roadTrial||s.dispatch?.rescue||s.tutorial?.active||q&&(q.dispatchIntro||q.scenario||q.eventId||
    !/^\w+-\w+-\d+-\d+$/.test(q.id)||q.id==='astaris-west-0-1'))return null;
  const [short,safe]=s.roadTrial.profile.split('/').map(Number);
  return {short,safe};
}
// Both routes compare against the same roll. Neither the clock nor a new
// decision key, a different focus or a save/reload can redraw it.
function roll(policy,party,token,from,to,stage){
  const key=JSON.stringify([policy.seed,party,token,from,to,stage]);
  return createHash('sha256').update(key).digest().readUInt32BE(0)/2**32;
}
const occurs=(draw,percent)=>draw*100<percent;
module.exports={create,valid,rates,roll,occurs,profiles};
