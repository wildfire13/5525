'use strict';
const assert=require('node:assert/strict'),C=require('./campaign'),S=require('./equipment-slots');
const porter='character_yuno',guard='character_mirei',rio='character_rio';
function arrival(exp=false,debt=0){
  const s=C.create();
  assert(C.accept(s,exp?'astaris-west-0-1':'astaris-east-0-0',porter));
  s.location=exp?'west':'east';s.gold=0;s.unpaidWages=debt;
  return s;
}
function relay(hour){
  const s=C.create();s.completed=1;s.location='relay_post';s.worldTime=hour;return s;
}
function deceased(mode){
  const s=C.create(),c=s.characters[guard];c.hp=0;c.rescueUntil=0;s.worldTime=1;
  for(const slot of Object.keys(S.slots))c[S.storage(slot)]='empty-'+slot;
  c.inventory={};
  if(mode==='normal')c.inventory.potion=1;
  if(mode==='special')c.inventory['porter-bag']=1;
  if(mode==='many')c.inventory.potion=3;
  return s;
}
function shop(){
  const s=C.create();s.location='south';s.warehouse.potion=98;
  s.characters[rio].inventory={ether:1,caltrops:1};return s;
}
if(process.argv.includes('--fixtures')){
  const data={shop:shop(),bury:deceased('many'),relay:relay(6),aid:relay(5)};
  const gate=C.create();
  assert(C.select(gate,gate.selected.filter(id=>id!=='character_shion')));
  assert(C.accept(gate,'sluice-bell',porter)&&C.depart(gate,'east')&&C.travel(gate,'short',()=>0)&&C.begin(gate));
  data.gate=gate;
  data.aid.characters[guard].roadPoison=true;
  for(const debt of [0,37,205,-1])data['bill'+debt]=arrival(debt<0,Math.max(0,debt));
  for(const exp of [false,true]){
    const s=arrival(exp,205);s.gold=100;data[exp?'walletExp':'walletMoney']=s;
  }
  const legacy=arrival(false,37);assert(C.completeQuest(legacy));delete legacy.result.settlement;data.legacy=legacy;
  console.log(JSON.stringify(Object.fromEntries(Object.entries(data).map(([k,v])=>[k,JSON.parse(C.serialize(v))]))));
  return;
}
let n=0;
function test(name,run){run();console.log('PASS',++n,name);}
for(const [debt,exp] of [[0,false],[37,false],[205,false],[0,true]])test('delivery debt '+debt+' EXP '+exp,()=>{
  const s=arrival(exp,debt),gross=exp?0:180,paid=Math.min(debt,gross);
  const xp=s.characters[guard].xp;
  assert(C.completeQuest(s));
  assert.deepEqual(s.result.settlement,{gross,paid,net:gross-paid,remaining:debt-paid});
  assert.equal(s.gold,gross-paid);
  assert.equal(s.characters[guard].xp-xp,exp?150:0);
  const detail=C.view(s).result.settlementText;
  assert(s.history.some(line=>line.includes(detail)));
  const restored=C.deserialize(C.serialize(s)),before=C.serialize(restored);
  assert.equal(C.view(restored).result.settlementText,detail);
  assert(!C.completeQuest(restored));assert.equal(C.serialize(restored),before);
  restored.result.settlement.net++;assert(!C.validate(restored).ok);
});
for(const exp of [false,true])for(const late of [false,true])test('receipt split '+[exp,late],()=>{
  const s=arrival(exp,205);s.gold=100;
  s.activeQuest.elapsedHours=late?s.activeQuest.deadline+1:0;
  assert(C.completeQuest(s));
  const r=s.result,d=r.awardDetail;
  for(const k of ['gold','xp','rp']){
    assert.equal(d.base[k]+d.extra[k],r[k]);
    if(late)assert.equal(d.extra[k],0);
  }
  assert.deepEqual(d.bill,r.settlement);
  assert.deepEqual(C.deserialize(C.serialize(s)).result.awardDetail,d);
  delete r.awardDetail;
  assert(!C.view(C.deserialize(C.serialize(s))).result.awardDetail);
});
for(const exp of [false,true])test('existing wallet pays wages '+(exp?'EXP':'money'),()=>{
  const s=arrival(exp,205);s.gold=100;
  assert(C.completeQuest(s));
  const bill=exp?{gross:0,paid:100,net:-100,remaining:105}:{gross:180,paid:205,net:-25,remaining:0};
  const expected='所持金の増減 −'+(-bill.net)+' G';
  const saved=C.serialize(s);
  for(const state of [s,C.deserialize(saved)]){
    assert.deepEqual(state.result.settlement,bill);
    assert.equal(state.gold,100+bill.net);assert.equal(state.unpaidWages,bill.remaining);
    const detail=C.view(state).result.settlementText;
    assert(detail.includes(expected)&&!detail.includes('手取り'),detail);
    assert(state.history.some(line=>line.includes(detail)));
    assert(!C.completeQuest(state));assert.equal(C.serialize(state),saved);
  }
  // Existing receipts keep the literal old log on disk. Only the displayed line changes.
  const old=C.view(s).result.settlementText;
  const i=s.history.findIndex(line=>line.includes(old));
  s.history[i]=s.history[i].replace(expected,'手取り '+bill.net+' G');
  const raw=C.serialize(s),loaded=C.deserialize(raw);
  assert(C.view(loaded).history[i].includes(old));assert.equal(C.serialize(loaded),raw);
});
test('legacy unknown deduction stays absent',()=>{
  const s=arrival(false,37);assert(C.completeQuest(s));delete s.result.settlement;
  assert.equal(C.view(C.deserialize(C.serialize(s))).result.settlementText,undefined);
});
test('poison alone, KO and repeated aid have no cost',()=>{
  const s=relay(7),c=s.characters[guard];c.roadPoison=true;
  Object.assign(s.characters[rio],{hp:0,rescueUntil:8});
  const before=C.serialize(s);
  assert(!C.view(s).relayTravel.aidAvailable);assert(!C.relayAid(s));assert.equal(C.serialize(s),before);
  for(const key of ['mp','hp']){
    const t=relay(7),m=t.characters[guard],gold=t.gold,max=m[key];m[key]--;m.roadPoison=true;
    assert(C.view(t).relayTravel.aidAvailable);assert(C.relayAid(t));assert.equal(m[key],max);
    assert.equal(t.gold,gold-15);assert.equal(t.worldTime,9);assert(m.roadPoison);assert(!C.relayAid(t));
  }
});
for(const hour of [6,7])test('inspect ending '+(hour+4),()=>{
  const s=relay(hour);assert(C.inspectWaymarks(s,'walk'));
  assert(C.view(s).result.workDetail.includes(hour===6?'達成':'出発済み'));
  assert(C.acknowledge(s));assert(C.depart(s,'west'));
  const available=()=>C.board(s).some(q=>q.id==='west-relay-manifest');
  assert.equal(available(),hour===6);
  if(hour===6){
    assert(C.accept(s,C.board(s)[0].id,porter));assert(!available());
    assert(C.view(s).inspectionNotice.includes('受注中'));
  }
});
for(const [mode,count] of [['empty',0],['many',3],['special',1],['normal',1]])test('burial '+mode,()=>{
  const s=deceased(mode),before=C.serialize(s),loss=C.view(s).inventoryByCharacter[guard].burialItems;
  assert.equal(loss.reduce((sum,row)=>sum+row.count,0),count);
  if(count)assert(loss[0].name && loss.length===1);
  assert.equal(C.serialize(s),before);assert(C.bury(s,guard));assert(!C.bury(s,guard));
});
test('shop stock, funds, recipient capacity and stale purchase',()=>{
  const s=shop(),limits=()=>C.view(s).itemLimits;
  assert.equal(limits()[rio].potion.max,0);assert.equal(limits()[porter].potion.max,1);
  s.gold=39;assert.equal(limits()[porter].potion.max,0);s.gold=120;
  const token=C.inventoryToken(s);assert(!C.buyItem(s,'potion',2,porter,token));
  assert(C.buyItem(s,'potion',1,porter,token));assert(!C.buyItem(s,'potion',1,porter,token));
  assert.equal(limits()[porter].potion.max,0);
});
