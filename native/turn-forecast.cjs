'use strict';

// One bounded CT projection for the HUD, first allied turns and road telegraph.
// These are queue positions, including enemy and skipped slots, not input counts.
const limit=128;
module.exports=function turnForecast(state,engine){
  const turns=engine.queue(state,limit);
  const entries=state.units.filter(u=>u.side==='ally'&&u.hp>0).map(u=>{
    const entry={id:u.id,name:u.name,rank:null,status:'unavailable'};
    if(state.result||!Number.isFinite(u.next)||!(u.agi>0))return entry;
    const index=turns.findIndex(t=>t.id===u.id&&!t.skip);
    return index<0?{...entry,status:'outside'}:{...entry,rank:index+1,status:'predicted'};
  });
  const threat={};
  if(state.field||state.hardThreat?.campaign){
    const t=state.hardThreat;
    const caster=t?.active&&!state.result&&state.units.find(u=>u.id===t.caster&&u.hp>0);
    const index=caster?turns.findIndex(row=>row.queuedAttack):-1;
    threat.threatRank=index<0?null:index+1;
    threat.threatRankStatus=index>=0?'predicted':caster?'outside':'unavailable';
  }
  return {turns,allyFirstTurns:{limit,entries},threat};
};
