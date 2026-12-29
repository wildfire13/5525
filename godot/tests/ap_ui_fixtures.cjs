'use strict';
const C=require('../../native/campaign.js'),assert=require('node:assert/strict');
function make(ap,attack=false){
  if(ap)process.env.NATIVE5525_AP_TRIAL=String(ap);
  else delete process.env.NATIVE5525_AP_TRIAL;
  const s=C.create();
  assert(C.depart(s,'east'));assert(C.travel(s,'safe',()=>0));
  const b=s.battle,a=b.units.find(u=>u.id==='character_shion');
  assert(a);
  for(const u of b.units)u.next=1000;
  a.next=1;b.units.find(u=>u.id==="character_mirei").next=3;
  const occupy=(u,pos)=>{const other=b.units.find(v=>v!==u&&v.pos===pos);if(other)other.pos=u.pos;u.pos=pos};
  occupy(a,attack?15:14);occupy(b.units.find(u=>u.side==='enemy'),25);
  assert(C.begin(s));assert.equal(b.actor,a.id);
  assert.equal(b.apVersion??0,ap);
  assert(C.validate(s).ok,C.validate(s).error);
  return JSON.parse(C.serialize(s));
}
console.log(JSON.stringify({ap:make(1),repeat:make(2),repeatAttack:make(2,true),old:make(0)}).replace(/[^\x00-\x7f]/g,c=>'\\u'+c.charCodeAt(0).toString(16).padStart(4,'0')));
