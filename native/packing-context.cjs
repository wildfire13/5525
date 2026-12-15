'use strict';
// Read-only projections. The actual transfer/warehouse transaction owns the token.
function project({state,owner,id,target,count,slot,offer,deposit},{I,S,move,stats,loads,forecast}){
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
  return {before:snapshot(state),after:snapshot(draft)};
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
function highlights(b){
  if(!b?.result)return null;
  const allies=b.units.filter(u=>u.side==='ally');

  const alive=allies.filter(u=>u.hp>0);
  const porter=b.resultKind==='breakthrough'&&alive.find(u=>u.job==='job_porter'&&u.pos%10===9);
  const best=porter||alive.sort((a,b)=>b.hp*a.max-a.hp*b.max||a.id.localeCompare(b.id))[0];
  return best&&!b.failure&&!allies.some(u=>u.job==='job_porter'&&u.hp<=0)?{id:best.id,reason:porter?'荷を守り敵陣を突破':'残りHPの割合が味方で最高'}:null;
}
module.exports={project,firstHome,visit,book,highlights};
