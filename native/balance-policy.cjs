'use strict';
const {createHash}=require('node:crypto');
const Encounters=require('./road-encounters.cjs');

// Provisional production defaults. Existing comparison slots keep their exact
// combination, including an intentionally absent trial on either axis.
const defaults=Object.freeze({road:'60/20',growth:40});
function eligible(s){
  return !s.roadTrial&&!s.growthTrial&&!s.roadChoiceTrial&&
    !(process.env.NODE_ENV==='test'&&process.env.NATIVE5525_TEST_LEGACY_BALANCE==='1');
}
function install(s,road){
  s.balanceRevision=1;
  s.roadTrial=road;
  s.growthTrial=defaults.growth;
}
function start(s){
  if(eligible(s))install(s,Encounters.create(defaults.road));
}
function stableJSON(value){
  if(!value||typeof value!=='object')return JSON.stringify(value);
  if(Array.isArray(value))return '['+value.map(stableJSON).join(',')+']';
  return '{'+Object.keys(value).sort().map(k=>JSON.stringify(k)+':'+stableJSON(value[k])).join(',')+'}';
}
function migrate(s,original){
  if(!eligible(s))return;
  // Same old file, even with reordered object keys or before the first save.
  // Derive from the validated input, not from regenerated runtime metadata.
  const hex=createHash('sha256').update('5525/roads/v1/').update(stableJSON(original)).digest('hex');
  const seed=[hex.slice(0,8),hex.slice(8,12),hex.slice(12,16),hex.slice(16,20),hex.slice(20,32)].join('-');
  for(const state of [s,s.rollback]){
    if(!state)continue;
    install(state,{profile:defaults.road,seed});
    // Mark only existing commitments. A new order/contract never inherits
    // this flag, even when retreat reuses an old numeric sequence.
    if(state.activeQuest)state.activeQuest.legacyBalance=true;
    if(state.journey?.questless)state.journey.legacyBalance=true;
    for(const p of state.dispatch?.parties||[]){
      if(p.activeQuest)p.activeQuest.legacyBalance=true;
      if(p.order?.kind==='move')p.order.legacyBalance=true;
    }
  }
}
module.exports={defaults,start,migrate};
