'use strict';

// Isolated authored comparison. Queue times are offsets in the existing initiative
// scheduler, not a rule for the campaign or a difficulty/hit rate default.
const DELAY = 8;
const responses = ['action_trial_delay','action_trial_interrupt'];
const isResponse = kind => responses.includes(kind);
const pending = (s,a) => s.hardThreat?.active && a.id===s.hardThreat.caster;
function create(B,poisonFog=false) {
  const s=B.create({apTrial:false,ally:['scout','guard','archer','porter'],enemy:['mage','guard'],deployment:true,enemyPotions:0});
  const positions={scout:25,guard:34,archer:13,porter:22,'enemy-mage':26,'enemy-guard':35};
  const opening=['scout','guard','enemy-mage','archer','porter','enemy-guard'];
  for(const a of s.units){
    a.pos=positions[a.id];
    a.next=opening.indexOf(a.id)*2;
  }
  s.units.find(u=>u.id==='scout').activeSkills=['skill_leg_sweep'];
  s.deploying=false;
  s.actor='scout';
  s.log=['難所試作：◆1は魔術師の確定した着弾場所。斜線は通常警戒範囲。'];
  s.hardThreat={active:true,caster:'enemy-mage',cells:[24,25,34],interrupts:1,delayUsed:false,resolved:null};
  const allies={scout:['scout-human-male-01','human','male'],
    guard:['guard-dwarf-male-01','dwarf','male'],archer:['scout-elf-female-01','elf','female'],
    porter:['porter-human-female-01','human','female']};
  for(const u of s.units)if(allies[u.id]){
    [u.portraitKey,u.race,u.sex]=allies[u.id];
  }
  if(poisonFog){
    s.hardThreat.poisonFog=true;
    // Staying allows scout + archer to finish the mage immediately after the cast.
    const caster=s.units.find(u=>u.id===s.hardThreat.caster);
    caster.hp=caster.max=46;
    s.units.find(u=>u.id==='archer').pos=14;
    s.log=['毒霧戦：◆1の着弾マスから退避するか、先に敵へ一撃入れるか。'];
  }
  return s;
}
function legal(s,a,kind,target){
  const t=s.hardThreat;
  return !!t?.active && !t.campaign && !t.poisonFog && a.side==='ally' && target===t.caster && s.units.some(u=>u.id===t.caster&&u.hp>0) &&
    (kind==='action_trial_delay' ? !t.delayUsed : t.interrupts>0);
}
function apply(s,kind,log){
  let t=s.hardThreat;
  if(kind==='action_trial_delay'){
    t.delayUsed=true;
    s.units.find(u=>u.id===t.caster).next += DELAY;
    log(s,'◆1を遅延。着弾マスは変わらない。');
  } else {
    t.interrupts--;
    t.active=false;
    t.resolved='interrupted';
    log(s,'◆1を中断。予兆と着弾マスが消えた。');
  }
}
const POISON_TURNS=3;
function poisonPreview(s,unit){
  const turns=s.hardThreat?.poisonFog ? (unit.fogPoison||0) : 0;
  if(!turns)return null;
  const damage=Math.min(unit.hp,Math.max(1,Math.min(10,Math.floor(unit.max/10))));
  return {turns,damage,hpAfter:unit.hp-damage};
}
function tickPoison(s,unit,{log,mark}){
  const forecast=poisonPreview(s,unit);
  if(!forecast)return true;
  mark();
  unit.hp=forecast.hpAfter;
  unit.fogPoison--;
  log(s,unit.name+'に毒 '+forecast.damage+' ダメージ。'+
    (unit.hp===0?'戦闘不能。選んだ行動は実行しない。':unit.fogPoison?'毒は残り'+unit.fogPoison+'行動。':'毒が切れた。'));
  return unit.hp>0;
}
const targets=(s,t)=>s.units.filter(u=>(t.campaign||u.side==='ally')&&u.hp>0&&t.cells.includes(u.pos));
function preview(s,kind,order,damageResult){
  const t=s.hardThreat, actor=s.units.find(u=>u.id===s.actor);
  const caster=s.units.find(u=>u.id===t.caster&&u.hp>0);
  if(!t.active||!caster)return {cells:[],outcome:t.resolved, caster:t.caster};
  const allowed=actor&&legal(s,actor,kind,t.caster)&&isResponse(kind)&&!s.result;
  if(allowed&&kind==='action_trial_interrupt')return {cells:[],outcome:'interrupted',caster:t.caster};
  let earlier=[];
  if(allowed){
    const passed={...caster,next:caster.next+8};
    earlier=s.units.filter(u=>u.id!==actor.id&&u.id!==caster.id&&u.hp>0&&order(caster,u)<0&&order(u,passed)<0).sort(order).map(u=>u.name);
  }
  const projected=structuredClone(s), impacts=[];
  for(const u of targets(projected,t)){
    if(!u.hp)continue;
    const {recipient,hit}=damageResult(projected,u,caster.atk);
    const hpBefore=recipient.hp;
    recipient.hp=Math.max(0,hpBefore-hit);
    if(!recipient.hp&&recipient.covers)recipient.covers=[];
    impacts.push({target:u.name,recipient:recipient.name,hpBefore,onHitHp:recipient.hp,hitPercent:100});
  }
  return {cells:t.cells,caster:t.caster,earlier, impacts,isDelayPreview:!!allowed&&kind==='action_trial_delay',canDelay:!!actor&&legal(s,actor,'action_trial_delay',t.caster),canInterrupt:!!actor&&legal(s,actor,'action_trial_interrupt',t.caster)};
}
function resolve(s,a,{log,receive,mark}){
  if(!pending(s,a))return false;
  const t=s.hardThreat;
  t.active=false;t.resolved='landed';
  mark();
  const hits=targets(s,t);
  s.recentEnemies.push({name:a.name,action:'◆1 詠唱攻撃'});
  log(s,hits.length?'◆1 発動。':'◆1 発動。着弾マスは無人。');
  for(const u of hits)if(u.hp>0)receive(s,u,a.atk);
  // The fog affects occupants, independently of who blocked the impact damage.
  if(t.campaign)for(const u of hits)if(u.hp>0){u.roadPoison=true;log(s,u.name+'は毒を受けた。');}
  if(t.poisonFog)for(const u of hits)if(u.hp>0){
    u.fogPoison=POISON_TURNS;
    log(s,u.name+'は毒を受けた（残り'+POISON_TURNS+'行動）。');
  }
  return true;
}
module.exports={create,isResponse,pending,legal,apply,preview,resolve,poisonPreview,tickPoison};

