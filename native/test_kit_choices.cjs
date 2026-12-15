'use strict';
const assert=require('node:assert/strict'),C=require('./campaign'),B=require('./campaign-battle');
for(const sex of ['female','male']){
  for(const [q,n] of [['astaris-east-0-0',15],['astaris-west-0-1',17]]){
    const s=C.create({returningPlayer:false});assert(C.createPlayer(s,{sex,job:'job_porter',race:'dwarf'}));
    const id=s.playerProfile.memberId;
    assert.equal(C.inventoryView(s,id).weight.total,12);assert(C.accept(s,q,id));
    assert.equal(C.inventoryView(s,id).weight.total,n);
    assert.equal(C.routeCosts(C.deserialize(C.serialize(s))).overloaded,n>15);
    console.log('PASS',sex,q,n);
  }
}
const s=C.create(),mage='character_merina',guard='character_mirei',scout='character_rio';
s.location='east';
for(const [item,who,no] of [['rune-edge',mage,guard],['pilgrim-staff',guard,scout],['wind-wrap',scout,guard]]){
  assert(C.eligibility(s,who,item).ok);assert(!C.eligibility(s,no,item).ok);
  const c={...s.characters[who],[item==='wind-wrap'?'lowerBody':'weapon']:item};
  if(item==='wind-wrap')assert(C.stats(c).effects.includes('skill_evasion'));
  if(item==='pilgrim-staff')assert(C.stats(c).activeSkills.includes('skill_heal'));
  console.log('PASS',item);
}
const t=C.trial(s,mage,'rune-edge','rightHand'),b=t.battle,a=b.units.find(u=>u.id===mage),e=b.units.find(u=>u.side==='enemy');
e.def=100;e.defWater=0;const water=B.attackPreview(b,a,e);
assert(water.hpLoss>0);e.defWater=100;assert.equal(B.attackPreview(b,a,e).hpLoss,0);
console.log('PASS normal sword attack respects elemental defense');
// A controlled HP boundary through Godot's actual preview and hover endpoints.
{
  const s=C.create();assert(C.depart(s,'east')&&C.travel(s,'short',()=>.2)&&C.begin(s));
  const enemy=s.battle.units.find(u=>u.id==='enemy-mage');enemy.pos=6;
  const requests=[];
  for(const hp of [enemy.hp,1]){
    enemy.hp=hp;
    requests.push({op:'campaign_load',data:JSON.parse(C.serialize(s))},
      {op:'preview',kind:'action_skill',target:enemy.id},{op:'hover_preview',kind:'action_skill',uid:enemy.id});
  }
  const output=require('node:child_process').execFileSync(process.execPath,[require.resolve('./bridge.cjs')],{
    input:requests.map(r=>JSON.stringify(r)).join('\n')+'\n',encoding:'utf8',maxBuffer:16000000});
  const rows=output.trim().split('\n').map(r=>JSON.parse(r));
  assert(rows.every(r=>r.ok));
  const rank=rows[3].queue.findIndex(row=>row.id===enemy.id)+1;
  for(const [i,key] of [[1,'preview'],[2,'hover']]){
    assert.equal(rows[i][key].damagePreview[0].removedTurnIfKilled,undefined);
    assert.equal(rows[i+3][key].damagePreview[0].removedTurnIfKilled,rank);
  }
  console.log('PASS conditional MP kill rank',rank);
}
