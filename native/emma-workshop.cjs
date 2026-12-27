'use strict';
const Silver=require('./silver-delivery.cjs');
const id='astaris-west-emma';
const person='仕立屋エマ';
const job={id,from:'astaris',to:'west',name:'エマの織機に、最後のひと歯',client:person,
  cargo:'織機の替え歯',weight:5,deadline:10,reward:150,xp:100,rewardRevision:1,rewardType:'money'};
const westOrder=key=>/^astaris-west-\d+-[01]$/.test(key);
const isSource=key=>Silver.isSilver({id:key})||westOrder(key);
function offer(s){
  const w=s.emmaReceipts;
  if(!w||w.completion||s.location!=='astaris'||s.activeQuest||
    s.dispatch?.parties.some(p=>p.activeQuest?.id===id))return null;
  const lead=westOrder(w.source.offerId)?'この前の荷を受け取ったエマから、木の歯が一本届いた。':
    '道具箱を届けた銀細工師から、ウエスの仕立屋の伝言が届いた。';
  return {...job,text:lead+'「織機の歯が欠けて、縞が一本ずれるの。見本に合わせて削った替え歯を届けて。今度こそ荷包みの布を織り上げたい」'};
}
function validJob(s,q){
  return !!s.emmaReceipts&&!s.emmaReceipts.completion&&!!q.cargoItemId&&
    Object.keys(job).every(k=>q[k]===job[k])&&!q.eventId&&!q.dispatchIntro;
}
function validReceipts(s){
  const w=s.emmaReceipts;
  if(w===undefined)return true;
  const valid=r=>r&&typeof r.offerId==='string'&&['success','late'].includes(r.outcome)&&
    Number.isSafeInteger(r.at)&&r.at>=0&&r.at<=s.worldTime&&
    (Number.isSafeInteger(r.questToken)&&r.questToken>0||
      typeof r.questToken==='string'&&/^party-2:[1-9]\d*$/.test(r.questToken));
  return !!w&&valid(w.source)&&isSource(w.source.offerId)&&(w.completion===null||
    valid(w.completion)&&w.completion.offerId===id&&w.completion.at>=w.source.at);
}
function view(s){
  const w=s.emmaReceipts;
  if(!w)return null;
  const second=s.dispatch?.parties.slice(1).find(p=>p.activeQuest?.id===id);
  const q=w.completion?null:s.activeQuest?.id===id?s.activeQuest:second?.activeQuest;
  const stage=w.completion?'restored':q?'accepted':'available';
  const text={
    available: 'エマの織機が止まっている。アスタリスの掲示板で替え歯の便を探そう。護衛の装備は手持ちでもいい。',
    accepted: 'ウエスのエマに替え歯を届けよう。銀製の軽鎧は護衛用。納品には使わない。',
    restored: w.completion?.outcome==='late'?'ようやく織機が動き出した。「待った分、最初の一枚は私が包むよ」':'「ほら、もう縞がずれない！」エマが織りたての布で帰り荷を包んでいる。'
  }[stage];
  return {...structuredClone(w),stage,title:stage==='restored'?'織機の音が戻った':job.name,text,person,
    town:job.to,offerId:id,partyId:q?(second?.id??'party-1'):null,targetItemId:Silver.targetItemId,
    deadline:job.deadline,remainingHours:q?job.deadline-(q.elapsedHours||0):null};
}
// Called only after Cargo.consume and regular settlement. No extra payment or stock.
function settle(s,q){
  const r={offerId:q.id,questToken:q.token,outcome:s.result.outcome,at:s.worldTime};
  if(!s.emmaReceipts&&isSource(q.id))s.emmaReceipts={source:r,completion:null};
  else if(q.id===id)s.emmaReceipts={source:s.emmaReceipts.source,completion:r};
  else return;
  s.result.emmaWorkshop=view(s);
}
module.exports={id,offer,validJob,validReceipts,view,settle};
