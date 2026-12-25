'use strict';
// Read-only projections. The actual transfer/warehouse transaction owns the token.
function project({state,owner,id,target,count,slot,offer,deposit,replacementItem=null},{I,S,move,stats,loads,forecast}){
  const draft=structuredClone(state);
  const sender=draft.characters[owner];
  if(slot)sender[S.storage(slot)]='empty-'+slot;
  if(deposit){
    if(!slot)sender.inventory=I.remove(sender.inventory,id,count);
  }else if(slot){
    const receiver=draft.characters[target];
    receiver.inventory=I.add(receiver.inventory,id,1);
    if(!receiver.inventory)return null;
  }else if(!move(draft,owner,id,target,count))return null;
  function snapshot(s){
    const weights=loads(s);
    const unknown=s.selected.some(uid=>s.characters[uid].hp<=0&&weights[uid].own.total===null);
    function member(uid){
      const c=s.characters[uid],load=weights[uid],st=stats(c),alive=c.hp>0;
      const total=load.own.total===null||(alive&&unknown)?null:load.total;
      const overloaded=total===null?null:alive&&total>st.str;
      return {total,limit:st.str,overloaded,spd:total===null||!alive?null:st.speed*(overloaded?.5:1),def:st.def};
    }
    return {sender:member(owner),receiver:deposit?null:member(target),...forecast(s,offer)};
  }
  const result={before:snapshot(state),after:snapshot(draft)};
  if(replacementItem&&replacementItem.targetId&&replacementItem.slot&&(replacementItem.itemId||replacementItem.id)){
    const recipient=state.characters?.[replacementItem.targetId];
    const itemId=replacementItem.itemId||replacementItem.id;
    if(recipient){
      const beforeStats=stats(recipient);
      const afterStats=stats(recipient,{slot:replacementItem.slot,id:itemId,...(replacementItem.hands?{hands:replacementItem.hands}:{})});
      result.handDown={
        targetId:replacementItem.targetId,
        slot:replacementItem.slot,
        itemId,
        before:{atk:beforeStats.atk,def:beforeStats.def,speed:beforeStats.speed,str:beforeStats.str},
        after:{atk:afterStats.atk,def:afterStats.def,speed:afterStats.speed,str:afterStats.str},
      };
    }
  }
  return result;
}
function firstHome(s){
  return s.firstBandageDelivered&&s.playerProfile?.firstLife&&s.location==='astaris'&&s.difficulty!=='hard'&&
    !s.northRescueCompleted&&s.completed>=1&&
    (s.practiceVisit==='home'||(s.practiceVisit===undefined&&s.completed<=2&&s.boardRound===2));
}
function visit(s,destination){
  if(!s.firstBandageDelivered)return;
  if(s.practiceVisit==='home'||firstHome(s))s.practiceVisit='left';
  else if(destination==='astaris'&&(s.practiceVisit==='away'||(s.practiceVisit===undefined&&s.boardRound===1)))s.practiceVisit='home';
}
function book(s,q,late){
  if(q.id==='astaris-east-0-0'&&s.firstBandageDelivered)s.practiceVisit='away';
  if(s.registrationBook||s.registeredMember||s.bookUsed)return;
  const opening=q.id==='astaris-east-0-0';
  if(opening&&late)s.missedBook=true;
  const second=s.missedBook&&q.deadline===6&&q.weight===3&&/^[a-z]+-[a-z]+-\d+-\d+$/.test(q.id);
  if(!late&&(opening||second)){
    delete s.missedBook;
    s.registrationBook=true;
    s.result.registrationReward=true;
  }
}
function contributionOf(u){
  const dmg=Number.isFinite(u.damageDealt)?u.damageDealt:0;
  const heal=Number.isFinite(u.healingDone)?u.healingDone:0;
  const guard=Number.isFinite(u.guardCount)?u.guardCount:0;
  const rescue=u.rescued?1:0;
  const freight=u.carriesFreight?1:0;
  const score=dmg+heal*1.2+guard*20+rescue*40+freight*15;
  let reason='攻撃・回復・護衛の総合貢献が最高';
  if(rescue)reason='負傷者の救助に貢献';
  else if(heal*1.2>=dmg&&heal*1.2>=guard*20&&heal>0)reason='回復・支援で隊を支えた';
  else if(guard*20>=dmg&&guard>0)reason='護衛・防御で荷を守った';
  else if(dmg>0)reason='攻撃で突破口を開いた';
  else if(freight)reason='荷を運び抜いた';
  return {score,reason};
}
function highlights(b){
  if(!b?.result)return null;
  const allies=b.units.filter(u=>u.side==='ally');
  const alive=allies.filter(u=>u.hp>0);
  if(b.failure||allies.some(u=>u.job==='job_porter'&&u.hp<=0)||!alive.length)return null;
  const porter=b.resultKind==='breakthrough'&&alive.find(u=>u.job==='job_porter'&&u.pos%10===9);
  if(porter)return {id:porter.id,reason:'荷を守り敵陣を突破'};
  const scored=alive.map(u=>({u,...contributionOf(u)}));
  const hasContribution=scored.some(x=>x.score>0);
  if(hasContribution){
    scored.sort((a,b)=>b.score-a.score||b.u.hp*a.u.max-a.u.hp*b.u.max||a.u.id.localeCompare(b.u.id));
    return {id:scored[0].u.id,reason:scored[0].reason,score:scored[0].score};
  }
  const best=alive.sort((a,b)=>b.hp*a.max-a.hp*b.max||a.id.localeCompare(b.id))[0];
  return best?{id:best.id,reason:'残りHPの割合が味方で最高'}:null;
}
module.exports={project,firstHome,visit,book,highlights};
