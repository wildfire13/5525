'use strict';

// Ownership quantities remain independent of distinct-type capacity and weight.
// Save-format size/numeric guards remain the campaign validator's concern.
const own=(object,key)=>Object.hasOwn(object,key);
const quantity=value=>Number.isSafeInteger(value)&&value>0;
function count(bag,id){return bag&&own(bag,id)?bag[id]:0;}
function add(bag,id,amount){
  if(!quantity(amount)||!Number.isSafeInteger(count(bag,id)+amount))return null;
  return {...bag,[id]:count(bag,id)+amount};
}
function remove(bag,id,amount){
  if(!quantity(amount)||count(bag,id)<amount)return null;
  const next={...bag},remaining=count(bag,id)-amount;
  if(remaining)next[id]=remaining;else delete next[id];
  return next;
}
function transfer(from,to,id,amount){
  const source=remove(from,id,amount),target=source&&add(to,id,amount);
  return source&&target?{source,target}:null;
}
// null is the serializable unlimited-capacity value; never persist Infinity.
function capacity(contributions){
  if(!contributions.every(value=>value===null||Number.isSafeInteger(value)))throw new TypeError('Invalid capacity contribution');
  if(contributions.some(value=>value===null))return null;
  const total=contributions.reduce((sum,value)=>sum+value,0);
  if(!Number.isSafeInteger(total))throw new RangeError('Capacity exceeds safe integer range');
  return Math.max(0,total);
}
function occupancy(bag,limit){
  if(limit!==null&&(!Number.isSafeInteger(limit)||limit<0))throw new TypeError('Invalid capacity');
  const ids=Object.keys(bag).filter(id=>quantity(bag[id]));
  return {used:ids.length,limit,overflow:limit===null?[]:ids.slice(limit)};
}
function canReceive(bag,id,amount,limit){
  const next=add(bag,id,amount);
  return !!next&&occupancy(next,limit).overflow.length===0;
}
// Unknown weights are not silently treated as zero. Report the known subtotal
// separately so UI can distinguish an incomplete master from actual weight 0.
function weight(bag,lookup){
  let known=0;const unknown=[];
  for(const [id,amount] of Object.entries(bag)){
    if(!quantity(amount))continue;
    const value=lookup(id)?.weight;
    if(value===undefined||value===null){unknown.push(id);continue;}
    if(typeof value!=='number'||!Number.isFinite(value)||value<0)throw new TypeError('Invalid item weight');
    known+=value*amount;
    if(!Number.isFinite(known)||known>Number.MAX_SAFE_INTEGER)throw new RangeError('Weight exceeds safe numeric range');
  }
  return {known,total:unknown.length?null:known,unknown};
}
const items = [
  {id:'potion',name:'ポーション',price:40,amount:55,resource:'hp',battleKind:'action_item',weight:1},
  {id:'ether',name:'エーテル',price:30,amount:3,resource:'mp',battleKind:'action_ether',battleRole:'job_porter',weight:1},
  {id:'stun-grenade',name:'スタングレネード',price:35,battleKind:'action_stun_grenade',effect:'stun',weight:1},
  {id:'snare-cord',name:'足絡みの縄',price:25,battleKind:'action_snare_cord',effect:'delay',weight:1},
  {id:'caltrops',name:'マキビシ',price:35,battleKind:'action_caltrops',effect:'slow',weight:1},
  {id:'smoke-bomb',name:'目潰しの煙玉',price:35,battleKind:'action_smoke_bomb',effect:'blind',weight:1},
  {id:'hawk-elixir',name:'鷹目の秘薬',price:35,battleKind:'action_hawk_elixir',effect:'hawk',weight:1},
];

function equipmentWeight(eq,lookup){
  const seenTwoHand=new Set();let equipped=0;
  for(const [slot,itemId] of Object.entries(eq)){
    const g=lookup(itemId);if(!g||g.type==='empty'||g.type==='fist'||g.virtualDefault)continue;
    if(['rightHand','leftHand'].includes(slot)&&g.hands===2){if(seenTwoHand.has(itemId))continue;seenTwoHand.add(itemId);}
    equipped+=g.weight??1;
  }
  return equipped;
}
module.exports={items,equipmentWeight,quantity,count,add,remove,transfer,capacity,occupancy,canReceive,weight};
