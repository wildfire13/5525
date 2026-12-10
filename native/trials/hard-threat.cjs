'use strict';

// Isolated authored comparison. Queue times are offsets in the existing initiative
// scheduler, not a rule for the campaign or a difficulty/hit rate default.
const DELAY = 8;
const responses = ['action_trial_delay','action_trial_interrupt'];
const isResponse = kind => responses.includes(kind);
const pending = (s,a) => s.hardThreat?.active && a.id===s.hardThreat.caster;
function create(B) {
  const s=B.create({ally:['scout','guard','archer','porter'],enemy:['mage','guard'],deployment:true,enemyPotions:0});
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
  return s;
}
function legal(s,a,kind,target){
  const t=s.hardThreat;
  return !!t?.active && a.side==='ally' && target===t.caster && s.units.some(u=>u.id===t.caster&&u.hp>0) &&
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
const targets=(s,t)=>s.units.filter(u=>u.side==='ally'&&u.hp>0&&t.cells.includes(u.pos));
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
  return {cells:t.cells,caster:t.caster,earlier, impacts,canDelay:!!actor&&legal(s,actor,'action_trial_delay',t.caster),canInterrupt:!!actor&&legal(s,actor,'action_trial_interrupt',t.caster)};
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
  return true;
}
module.exports={create,isResponse,pending,legal,apply,preview,resolve};

