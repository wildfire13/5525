'use strict';
// Ordinary 10h/5Wt freight. Pay part of the standard 150G in kind.
// The crate is not silver. Only a completed delivery issues the material.
const itemId='north-silver', targetItemId='armor-silver-1';
function offer(round,price){
  return {id:'astaris-north-silver-'+round,from:'astaris',to:'north',
    name:'素材便・北の銀を工房へ',client:'ノースの銀細工師',cargo:'精錬用の道具箱',
    reward:150-price,weight:5,deadline:10,xp:100,rewardRevision:1,rewardType:'money',
    materialReward:{itemId,count:1},creditTown:'north',onTimeCredit:1,targetItemId,
    text:'ノースへ道具箱を届け、運賃と北の銀1個を受け取る。定時は北の信用＋1（上限あり）。遅配でも銀は受け取れる。銀をアスタリスへ持ち帰り、倉庫に預けて銀製の軽鎧＋1を製作。'};
}
function isSilver(q){return /^astaris-north-silver-\d+$/.test(q?.id);}
function valid(q,price){
  const def=offer(q.id.split('-').pop(),price);
  return Object.keys(def).filter(k=>!['name','client','cargo','text'].includes(k)).every(k=>k==='materialReward'
    ?q[k]?.itemId===itemId&&q[k].count===1:q[k]===def[k]);
}
// Only actual contract units carry provenance. Move these first when mixing
// stacks with purchased silver. No secondary stock balance or spending API.
function reconcile(before,after){
  if(!before.silverLots?.length)return;
  const count=(s,id)=>(id==='warehouse'?s.warehouse:s.characters[id]?.inventory)?.[itemId]||0;
  const owners=['warehouse',...Object.keys(after.characters)];
  const delta=new Map(owners.map(id=>[id,count(after,id)-count(before,id)]));
  const removed=[];
  for(const lot of after.silverLots){
    const id=lot.ownerId;
    if(delta.get(id)<0){
      delta.set(id,delta.get(id)+1);
      removed.push(lot);
    }
  }
  for(const lot of removed){
    const dest=owners.find(id=>delta.get(id)>0);
    if(dest)delta.set(dest,delta.get(dest)-1);
    lot.ownerId=dest;
  }
  after.silverLots=after.silverLots.filter(l=>l.ownerId);
}
module.exports={offer,isSilver,valid,reconcile,targetItemId,itemId};
