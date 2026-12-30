'use strict';
const assert=require('node:assert/strict');
const C=require('./campaign.js'),B=require('./campaign-battle.js'),master=require('./master-data.cjs').getMaster();
const clone=x=>JSON.parse(JSON.stringify(x));
const guard='character_mirei',mage='character_merina';
function start(state){assert(C.depart(state,'east'));assert(C.travel(state,'safe',()=>0));return state.battle;}

// Same porter crosses the strict Wt threshold and unloads again.
{
  const s=C.create(),id='character_yuno',c=s.characters[id];
  c.accessory2='empty-accessory2';
  for(const [weight,speed] of [[13,12],[14,12],[15,6],[14,12]]){
    c.inventory={potion:4,ether:weight-12};
    const member=C.view(s).roster.find(m=>m.id===id);
    assert.equal(member.stats.speed,12);
    assert.deepEqual(member.battleSpeed,{overburdened:weight>14,speed});
    const actor=start(clone(s)).units.find(u=>u.id===id);
    assert.equal(actor.carriedWeight,weight);
    assert.equal(actor.agi,member.battleSpeed.speed);
  }
}

// Every physical record has a reviewable provisional Wt. Virtual slots/fists stay weightless.
for(const gear of master.gear){assert.equal(typeof gear.weight,'number',gear.id);assert(gear.weight>=0,gear.id);if(['empty','fist'].includes(gear.type)||gear.virtualDefault)assert.equal(gear.weight,0,gear.id);}
assert.equal(C.items.find(x=>x.id==='potion').weight,1);assert.equal(C.items.find(x=>x.id==='ether').weight,1);
assert(master.gear.find(x=>x.id==='armor-cloth').weight>master.gear.find(x=>x.id==='dagger-wood').weight);
assert(master.gear.some(x=>x.def>0)&&master.gear.some(x=>x.defFire>0)&&master.gear.some(x=>x.defWater>0)&&master.gear.some(x=>x.defEarth>0));
{
 const s=C.create(),c=s.characters[mage],startWt=C.inventoryView(s,mage).weight.total;
 c.leftHand='staff-wood';assert.equal(C.inventoryView(s,mage).weight.total,startWt+master.gear.find(x=>x.id==='staff-wood').weight,'two separate one-hand copies each weigh');
 c.weapon='greatsword-wood';c.leftHand='empty-leftHand';const oneHandRef=C.inventoryView(s,mage).weight.total;c.leftHand='greatsword-wood';assert.equal(C.inventoryView(s,mage).weight.total,oneHandRef,'same two-hand reference weighs once');
}

// STR is the threshold: exactly equal remains normal, one extra Wt halves final SPD.
{
 const s=C.create();s.characters[mage].inventory.potion=4;
 const view=C.inventoryView(s,mage),str=C.stats(s.characters[mage]).str;
 assert.equal(view.weight.total,str);
 let b=start(s),u=b.units.find(x=>x.id===mage);assert.equal(u.overburdened,false);assert.equal(u.agi,u.baseAgi);
}
{
 const s=C.create();s.characters[mage].inventory.potion=5;
 const view=C.inventoryView(s,mage),str=C.stats(s.characters[mage]).str;
 assert.equal(view.weight.total,str+1);
 let b=start(s),u=b.units.find(x=>x.id===mage);assert.equal(u.overburdened,true);assert.equal(u.agi,u.baseAgi*.5);
}

// Transfer preview is an opt-in, read-only projection of the same item move.
{
 const s=C.create(),sender='character_yuno';
 s.characters[sender].inventory.potion=4;
 const before=C.serialize(s),q=C.inventoryQuote(s,sender,'potion','transfer',guard,3,null,true);
 assert(q.ok,q.reason);
 assert.equal(q.loadPreview.before.sender.total,22);
 assert.equal(q.loadPreview.after.sender.total,19);
 assert.deepEqual(q.loadPreview.before.receiver,{total:14,limit:16,overloaded:false,spd:10,def:9});
 assert.deepEqual(q.loadPreview.after.receiver,{total:17,limit:16,overloaded:true,spd:5,def:9});
 assert.equal(C.inventoryQuote(s,sender,'potion','transfer',guard,2,null,true).loadPreview.after.receiver.overloaded,false);
 assert(!Object.hasOwn(C.inventoryQuote(s,sender,'potion','transfer',guard,1),'loadPreview'));
 const invalid=C.inventoryQuote(s,sender,'potion','transfer',guard,5,null,true);
 assert(!invalid.ok);assert(!Object.hasOwn(invalid,'loadPreview'));
 assert.equal(C.serialize(s),before);
 assert(C.inventoryAction(s,sender,'potion','transfer',guard,3,null,q.token));
 assert.equal(C.inventoryView(s,guard).weight.total,q.loadPreview.after.receiver.total);
 assert.equal(C.inventoryView(s,sender).weight.total,q.loadPreview.after.sender.total);
 assert(!C.inventoryAction(s,sender,'potion','transfer',guard,3,null,q.token));
}
{
 const s=C.create(),sender='character_yuno',fallen='character_rio';
 s.characters[fallen].hp=0;s.characters[sender].inventory.potion=3;
 const share=C.inventoryView(s,fallen).weight.total/(s.selected.length-1);
 const q=C.inventoryQuote(s,sender,'potion','transfer',guard,2,null,true);
 assert(q.ok,q.reason);
 assert.equal(q.loadPreview.before.receiver.total,C.inventoryView(s,guard).weight.total+share);
 assert.equal(q.loadPreview.after.receiver.total,C.inventoryView(s,guard).weight.total+share+2);
}

// A KO member's own equipment and bags are shared across the full selected party,
// including the roster member outside the five combat slots. A new KO takes effect after battle.
{
 const s=C.create(),reserve='character_sera';assert(C.select(s,[...s.selected,reserve]));
 s.characters[guard].hp=0;s.characters[guard].inventory.potion=4;
 const own=C.inventoryView(s,guard).weight.total,alive=s.selected.filter(id=>s.characters[id].hp>0).length;
 const b=start(s);for(const id of s.battleSelected){const u=b.units.find(x=>x.id===id);if(u?.side==='ally'&&u.hp>0)assert.equal(u.fallenWeightShare,own/alive);}
 assert(C.begin(s));const victim=b.units.find(u=>u.side==='ally'&&u.hp>0&&u.id!==b.actor);B.receive(b,victim,10000,false);
 const survivors=b.units.filter(u=>u.side==='ally'&&u.hp>0);assert(survivors.length>0);
 const shares=survivors.map(u=>u.fallenWeightShare);assert(shares.every(value=>value===own/alive));
 assert(C.validate(s).ok,C.validate(s).error);assert.deepEqual(C.deserialize(C.serialize(s)),clone(s));
 const burden=own+C.inventoryView(s,victim.id).weight.total;
 for(const enemy of b.units.filter(u=>u.side==='enemy'))enemy.hp=0;
 b.actor=null;b.result='勝利';b.resultKind='annihilation';
 assert(C.finishBattle(s));assert(C.onward(s));const road=clone(s);assert(C.travel(s,'short',()=>0.9));
 const enemies=s.battle.units.filter(u=>u.side==='enemy');
 assert(s.worldTime>s.characters[guard].rescueUntil);
 assert.deepEqual(enemies.map(u=>u.inventory.potion),[0,0,0,1]);
 assert.deepEqual(enemies.map(u=>u.rank),['normal','normal','normal','strong']);
 for(const ally of s.battle.units.filter(u=>u.side==='ally'&&u.hp>0)){
   assert.equal(ally.fallenWeightShare,(burden+10)/(alive-1)); // Expired guard adds corpse weight.
 }
 // Exercise the enemy's potion decision after any committed road cast.
 function startAfterCast(campaign){
   assert(C.begin(campaign));
   const b=campaign.battle;
   if(b.hardThreat?.active){b.actor=b.hardThreat.caster;assert(B.stepEnemy(b));assert(!b.hardThreat.active);}
 }
 startAfterCast(s);
 const carrier=enemies.at(-1);carrier.hp=1;s.battle.actor=carrier.id;
 assert.equal(B.chooseAction(s.battle,carrier).kind, 'action_item');assert(B.stepEnemy(s.battle));
 assert.equal(carrier.inventory.potion,0);

 // Use a heavier test weapon to cross STR with the real one-potion encounter.
 const weapon=C.gear.find(g=>g.id===carrier.equipment.rightHand),original=weapon.weight;
 try{
   weapon.weight+=carrier.weightLimit-carrier.carriedWeight;
   assert(C.travel(road,'short',()=>0.9));
   const weighted=road.battle.units.find(u=>u.id===carrier.id);
   assert.equal(weighted.carriedWeight,weighted.str+1);
   assert.equal(weighted.agi,weighted.baseAgi/2);
   assert.equal(weighted.next,100/weighted.agi);
   assert.deepEqual(C.deserialize(C.serialize(road)),clone(road));
   startAfterCast(road);weighted.hp=1;road.battle.actor=weighted.id;
   const before=weighted.next;
   assert(B.stepEnemy(road.battle));
   assert.equal(weighted.carriedWeight,weighted.str);
   assert.equal(weighted.inventory.potion,0);
   assert.equal(weighted.overburdened,false);
   assert.equal(weighted.agi,weighted.baseAgi);
   assert.equal(weighted.next,before+100/weighted.baseAgi);
 }finally{weapon.weight=original;}
}

// Potions cannot revive KO members; only the Astaris inn restores them.
{
 const s=C.create(),c=s.characters[guard];c.hp=0;c.inventory.potion=1;
 assert.equal(C.inventoryQuote(s,guard,'potion','use',guard).ok,false);
 s.phase='camp';s.journey={phase:'camp',rested:false,history:[],party:[{id:guard,hp:0,max:C.stats(c).max,mp:0,maxMp:C.stats(c).maxMp},{id:s.selected[1],hp:10,max:100,mp:0,maxMp:8}]};
 assert(C.rest(s));assert.equal(c.hp,0);assert.equal(s.characters[s.selected[1]].hp,70);
}

// Fire > Earth > Water > Fire. DEF is subtracted before the 25% matchup factor.
{
 const battle=B.create({ally:["character_merina"],enemy:['guard'],deployment:true}),enemy=battle.units.find(u=>u.side==='enemy');
 enemy.element='earth';enemy.hp=100;enemy.max=100;enemy.defFire=5;
 B.receive(battle,enemy,{physical:0,fire:20,water:0,earth:0},false);assert.equal(enemy.hp,81); // round((20-5)*1.25) = 19
 enemy.element='water';enemy.hp=100;enemy.defFire=5;
 B.receive(battle,enemy,{physical:0,fire:20,water:0,earth:0},false);assert.equal(enemy.hp,89); // round((20-5)*0.75) = 11
 enemy.element='none';enemy.hp=100;enemy.defFire=5;
 B.receive(battle,enemy,{physical:0,fire:20,water:0,earth:0},false);assert.equal(enemy.hp,85);
}

// DEF can reduce damage to zero; it never creates a heal or a forced 1 point hit.
{
 const b=B.create({ally:["character_mirei"],enemy:['guard'],deployment:true}),enemy=b.units.find(u=>u.side==='enemy');enemy.hp=50;enemy.def=10;
 B.receive(b,enemy,1,false);assert.equal(enemy.hp,50);
 B.receive(b,enemy,{physical:0,fire:0,water:0,earth:0},false);assert.equal(enemy.hp,50);
}

// Enemies use a real master weapon, armor and owned consumable inventory; this adds no drop reward.
{
 const s=C.create(),b=start(s),enemy=b.units.find(u=>u.side==='enemy');
 assert(enemy.equipment.rightHand&&enemy.inventory&&enemy.attackWeapons.length===1);
 assert.equal(typeof enemy.inventory.potion,'number');
 assert(C.validate(s).ok,C.validate(s).error);assert.deepEqual(C.deserialize(C.serialize(s)),clone(s));
}

console.log('PASS Wt thresholds, KO sharing, recovery restrictions, elemental damage and enemy loadouts');
