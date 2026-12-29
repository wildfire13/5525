"use strict";
// Current battle engine shared by campaign and standalone modes.
// Optional equippedSkill changes the active command, never the character job.
const AP=require('./battle-ap.cjs');
const Field=require('./road-field.cjs');
const Presentation = require('./battle-presentation.cjs');
const Battle = (() => {
  const {items}=require('./character-inventory.js');
  const {definitions:equipmentSkills}=require('./equipment-skills.js');
  const IDs=require('./semantic-ids.cjs');
  const appearances=require('./enemy-appearance.cjs');
  const hasEffect=(a,id)=>(a.effects||[]).includes(id);
  // Equipped contributions remain distinct. Legacy standalone fixtures have
  // no source metadata and retain one contribution per enabled effect.
  const effectCount=(a,id)=>Array.isArray(a.skillSources)?a.skillSources.filter(x=>x.id===id).length:(hasEffect(a,id)?1:0);
  const percentageIncrease=(a,id,percent)=>effectCount(a,id)*percent;
  const evasionChance=a=>Math.min(1,percentageIncrease(a,'skill_evasion',10)/100);

  const orders={
    action_order_assault:{name:'総員突撃',effect:'assaultOrder'},
    action_order_guard:{name:'鉄壁荷守り',effect:'guardOrder'},
    action_order_march:{name:'疾風行軍',effect:'marchOrder'}
  };
  const tacticalItem=kind=>items.find(item=>item.effect&&item.battleKind===kind);
  const turnCost=a=>100/(a.agi*(a.slowTurns?0.65:1));
  const moveReach=(a,s=null)=>Math.max(1,(hasEffect(a,'skill_first_stride')&&!a.firstMoveUsed?3:2)+(hasEffect(a,'skill_swift')?1:0)+(a.marchOrder?1:0)-(s?.weatherMovePenalty===true&&s.weather==='storm'?1:0));
  const skillCost=a=>['skill_snipe','skill_ambush'].includes(activeSkill(a))&&skillLevel(a)>=3?2:(equipmentSkills[activeSkill(a)]?.cost??1);
  const snipeExtension=a=>[1,1.5,2][Math.min(3,skillLevel(a,'skill_snipe'))-1];
  function itemCount(s,a,id) {
    if(a.side==='ally'&&s.itemInventories)return s.itemInventories[a.id]?.[id]||0;
    if(a.side==='enemy'&&a.inventory)return a.inventory[id]||0;
    return id==='ether'?(s.ethers||0):(s.potions[a.side]||0);
  }
  function setCarriedWeight(unit,wt){
    unit.carriedWeight=wt;
    unit.overburdened=wt+(unit.fallenWeightShare||0)>unit.weightLimit;
    unit.agi=unit.baseAgi*(unit.overburdened?0.5:1);
  }
  function consumeItem(s,a,id) {
    if(a.side==='ally'&&s.itemInventories)s.itemInventories[a.id][id]--;
    else if(a.side==='enemy'&&a.inventory){
      a.inventory[id]--;
      if(a.carriedWeight!==undefined){
        const item=items.find(entry=>entry.id===id);
        setCarriedWeight(a,a.carriedWeight-item.weight);
      }
      return;
    }
    if(id==='ether')s.ethers--;else if(id==='potion')s.potions[a.side]--;
  }
  function emit(s,a,id,details={}) {
    s.skillEventSequence=(s.skillEventSequence||0)+1;
    (s.skillEvents||(s.skillEvents=[])).push({sequence:s.skillEventSequence,type:'skill.activated',actorId:a.id,skillId:id,classification:equipmentSkills[id].classification,...details});
    if(s.skillEvents.length>100)s.skillEvents.splice(0,s.skillEvents.length-100);
  }
  function freeCell(s,p){return Number.isInteger(p)&&p>=0&&p<50&&!Field.wall(s,p)&&!alive(s).some(u=>u.pos===p);}
  // Conditional on a successful hit. An edge or an occupied cell still
  // deals collision damage, but only a terrain wall breaks a cast in place.
  function pushImpact(s,a,b,hp=b.hp){
    const p=b.pos+(b.pos-a.pos);
    const adjacent=range(a,b)===1&&p>=0&&p<50&&range(b,{pos:p})===1;
    const pos=adjacent&&freeCell(s,p)?p:null;
    const wall=adjacent&&Field.wall(s,p);
    const loss=pos===null&&s.field?Math.min(hp,8):0;
    const interruptsCast=!!(s.field&&s.hardThreat?.active&&s.hardThreat.caster===b.id&&
      (pos!==null||wall&&hp>loss));
    return {pos,wall,loss,interruptsCast};
  }
  function pushCell(s,a,b){return pushImpact(s,a,b).pos;}
  function retreatCell(s,a){const p=a.pos+(a.side==='ally'?-1:1);return y(p)===y(a.pos)&&freeCell(s,p)&&canEnter(a,p)?p:null;}
  function crossCells(p){return [p,...[p-1,p+1,p-10,p+10].filter(q=>q>=0&&q<50&&range({pos:p},{pos:q})===1)];}
  function skillTargets(s,a,kind='action_skill') {
    if(kind==='action_return')return Array.from({length:50},(_,p)=>p).filter(p=>legalFor(s,a,kind,p));
    const id=activeSkill(a),d=equipmentSkills[id];
    if(d?.target==='pair'||d?.target==='upToTwo'){
      const candidates=alive(s).filter(b=>b.id!==a.id&&inRange(a,b.side,b.pos,'action_skill',s));
      const targets=d.target==='upToTwo'?candidates.map(b=>[b.id]):[];
      for(let i=0;i<candidates.length;i++)for(let j=i+1;j<candidates.length;j++)targets.push([candidates[i].id,candidates[j].id]);
      return targets.filter(t=>legalFor(s,a,'action_skill',t));
    }
    const targets=id==='skill_stamp'||d?.target==='cell'?Array.from({length:50},(_,p)=>p):s.units.map(u=>u.id);
    return targets.filter(t=>legalFor(s,a,'action_skill',t));
  }
  // Weapon ATK excludes template ATK and growth; growth is added once after filtering.
  function reachFilteredPower(a,target,kind='action_attack') {
    if(a.job==='job_porter')return {base:0,weapons:[],bonus:0};
    if(!a.attackWeapons)return {base:a.atk,weapons:[],bonus:0,components:{physical:a.atk,fire:a.atkFire||0,water:a.atkWater||0,earth:a.atkEarth||0}};
    const skill=kind==='action_skill'?activeSkill(a):null;
    const weapons=a.attackWeapons.filter(w=>skill==='skill_spear_throw'?w.slot===selectedSkillOption(a)?.slot&&range(a,target)===4:range(a,target)<=w.reach+(skill==='skill_snipe'?snipeExtension(a):0)||(skill==='skill_stamp'&&(w.skill==='skill_stamp'||(a.skillSources||[]).some(source=>source.id==='skill_stamp'&&source.slot===w.slot&&source.itemId===w.itemId))));
    const bonus=weapons.length?(a.attackBonus||0):0;
    const components={physical:weapons.reduce((n,w)=>n+w.atk,0)+bonus,fire:weapons.reduce((n,w)=>n+(w.atkFire||0),0),water:weapons.reduce((n,w)=>n+(w.atkWater||0),0),earth:weapons.reduce((n,w)=>n+(w.atkEarth||0),0)};
    if(kind==='action_attack'){
      // Convert the sword alone. A second hand still strikes against physical defense.
      const magic=weapons.filter(w=>w.itemId==='rune-edge').reduce((n,w)=>n+w.atk,0);
      components.physical-=magic;
      components.water+=magic;
    }
    // Focus stays a separate physical bonus; only the sword itself changes element.
    if(kind==='action_attack'||kind==='action_skill'&&['skill_snipe','skill_ambush','skill_knockback','skill_pincer','skill_retreat_slash','skill_spear_throw'].includes(skill)){
      if(weapons.length)components.physical+=4*Field.chain(a,target);
    }
    return {base:Object.values(components).reduce((n,v)=>n+v,0),weapons,bonus,components};
  }
  function power(s,a,base=a.atk,emitEvent=true){
    let p=formation(s,a.side)?boosted(s,a.side)?1.75:1.5:1;
    if(a.assaultOrder)p*=1.25;
    if(hasEffect(a,'skill_lone_wolf')&&!alive(s).some(u=>u.side===a.side&&u.id!==a.id&&range(a,u)===1)){
      p*=1+percentageIncrease(a,'skill_lone_wolf',25)/100;if(emitEvent)emit(s,a,'skill_lone_wolf');
    }
    return typeof base==='number'?base*p:Object.fromEntries(Object.entries(base).map(([key,value])=>[key,value*p]));
  }
  // Display history is independent of PlayLog diagnostic retention. Leave the
  // counter absent until the first eviction to preserve short-battle parity.
  const MAX_LOG_LINES = 1000;
  function trimLog(s) {
    const dropped=Math.max(0,s.log.length-MAX_LOG_LINES);
    if(dropped){s.log.splice(0,dropped);s.logDropped=(s.logDropped||0)+dropped;}
  }
  function log(s,message) {s.log.push(message);trimLog(s);}
  // 全員の位置は共通10×5座標。所属(side)と滞在陣地は独立。
  const x = p => p % 10, y = p => Math.floor(p / 10);
  function operatesSluiceLever(unit, gate) {
    return unit.side === 'ally' && unit.job !== 'job_porter' && unit.hp > 0 && unit.pos === gate.lever;
  }
  const alive = s => s.units.filter(u => u.hp > 0);
  const range = (a,b) => Math.abs(x(a.pos)-x(b.pos))+Math.abs(y(a.pos)-y(b.pos));
  const boardOf = p => x(p)<5 ? "ally" : "enemy";
  const cell = (board,p) => Math.floor(p/5)*10 + p%5 + (board==='enemy'?5:0);
  const screen = (_,p) => ({x:x(p)%5,y:y(p)});
  const slots = {ally:[24,13,33],enemy:[25,16,36]};
  function formationSlots(s,side) {
    if(side===undefined)return {ally:formationSlots(s,'ally'),enemy:formationSlots(s,'enemy')};
    const porter=alive(s).find(u=>u.side===side&&u.job==='job_porter');
    if(!porter)return [];
    const px=x(porter.pos),py=y(porter.pos),offsets=side==='ally'?[[2,0],[1,-1],[1,1]]:[[-2,0],[-1,-1],[-1,1]];
    return offsets.map(([dx,dy])=>{const bx=px+dx,by=py+dy;return bx>=0&&bx<10&&by>=0&&by<5?by*10+bx:-1;});
  }
  // The Porter anchors the formation but cannot fill one of its three guard
  // positions. In a two-Porter party, only non-Porters can complete the line.
  const formation = (s,side="ally") => {const cells=formationSlots(s,side);return cells.length===3&&cells.every(p=>p>=0&&p<50&&alive(s).some(u=>u.side===side&&u.job!=='job_porter'&&u.pos===p));};
  function formationStatus(s,side='ally'){
    const guards=alive(s).filter(u=>u.side===side&&u.job!=='job_porter').length;
    const missingGuards=Math.max(0,3-guards),formed=formation(s,side);
    const code=formed?'formed':!formationSlots(s,side).length?'no_porter':missingGuards?'shortage':'position';
    const reason={formed:'護送陣成立',no_porter:'ポーター不在',shortage:`護衛があと${missingGuards}人必要です`,position:'護衛3人を所定の位置に配置してください'}[code];
    const candidates=[];
    if(s.deploying&&side==='ally'&&code==='position'){
      const slots=formationSlots(s,side);
      const guards=alive(s).filter(u=>u.side===side&&u.job!=='job_porter'&&!slots.includes(u.pos));
      for(const pos of slots.filter(pos=>freeCell(s,pos))){
        const ids=guards.filter(u=>deploy({...s,units:s.units.map(v=>({...v}))},u.id,pos)).map(u=>u.id);
        if(ids.length)candidates.push({pos,ids});
      }
    }
    return {formed,code,missingGuards,reason,candidates};
  }
  // 仮接続：槌装備でスタンプを試せる。完成版の習得・使用条件は未決定。
  function activeSkills(a){
    if(a.activeSkills)return a.activeSkills;
    if(a.job==='job_porter')return ['skill_formation_boost'];
    if(a.equippedSkill)return [a.equippedSkill];
    if(a.bridgeHook)return ['skill_grapple'];
    if(a.weapon==='hammer')return ['skill_stamp'];
    if(a.side==='enemy' && a.weapon==='bow')return ['skill_snipe'];
    return [IDs.defaultSkill[a.job]].filter(Boolean);
  }
  // A grant has an identity independent of the shared effect definition.
  // The slot ordinal also distinguishes repeated grants within one item.
  function grantOptions(a,ids) {
    const occurrences=new Map(),options=[];
    for(const source of a.skillSources||[]){
      const owner=JSON.stringify([source.slot||'',source.itemId||'']);
      const ordinal=(occurrences.get(owner)||0)+1;occurrences.set(owner,ordinal);
      if(!ids.includes(source.id))continue;
      const grantSlot=source.grantSlot??ordinal;
      const key=JSON.stringify([source.slot||'',source.itemId||'',grantSlot]);
      options.push({key,id:source.id,level:source.level??1,slot:source.slot||'',itemId:source.itemId||'',grantSlot,cooldown:a.skillCooldowns?.[key]||0});
    }
    for(const id of ids)if(!options.some(o=>o.id===id)){
      const key='legacy:'+id;options.push({key,id,level:1,slot:'',itemId:'',grantSlot:1,cooldown:a.skillCooldowns?.[key]||0});
    }
    return options.sort((left,right)=>ids.indexOf(left.id)-ids.indexOf(right.id));
  }
  const activeSkillOptions=a=>grantOptions(a,activeSkills(a));
  const returnSkillOptions=a=>grantOptions(a,hasEffect(a,'skill_return_home')?['skill_return_home']:[]).map(option=>({...option,used:a.returnUsedGrants?!!a.returnUsedGrants[option.key]:!!a.returnUsed}));
  function returnSkillOption(a){const options=returnSkillOptions(a);return options.find(o=>o.key===a.selectedReturnSkillKey)||options[0]||null;}
  function selectReturnSkill(s,key){
    const a=s.units.find(u=>u.id===s.actor);
    if(s.deploying||s.result||!a||a.hp<=0||a.pendingStamp)return false;
    const options=returnSkillOptions(a),option=options.find(o=>o.key===key)||(key==='skill_return_home'?options[0]:null);
    if(!option)return false;a.selectedReturnSkillKey=option.key;return true;
  }
  function selectedSkillOption(a) {
    const options=activeSkillOptions(a);
    return options.find(o=>o.key===a.selectedSkillKey&&o.id===a.selectedSkill)||options.find(o=>o.id===a.selectedSkill)||options[0]||null;
  }
  const activeSkill = a => selectedSkillOption(a)?.id||null;
  function selectSkill(s,id){
    const a=s.units.find(u=>u.id===s.actor);
    if(s.deploying||s.result||!a||a.hp<=0||a.pendingStamp)return false;
    const options=activeSkillOptions(a),option=options.find(o=>o.key===id)||options.find(o=>o.id===id);
    if(!option)return false;
    a.selectedSkill=option.id;a.selectedSkillKey=option.key;return true;
  }
  const skillName = a => equipmentSkills[activeSkill(a)]?.name||({skill_cover:"かばう",skill_snipe:"スナイプ",skill_heal:"ヒール",skill_ambush:"奇襲",skill_formation_boost:"陣形強化",skill_stamp:"スタンプ"})[activeSkill(a)]||'';
  function skillLevel(a,id=activeSkill(a)) {
    const selected=selectedSkillOption(a);
    return selected?.id===id?selected.level:activeSkillOptions(a).find(o=>o.id===id)?.level||1;
  }
  function itemSkillOption(a) {
    const selected=selectedSkillOption(a);
    const options=grantOptions(a,(a.skillSources||[]).some(source=>source.id==='skill_item_use')?['skill_item_use']:[]);
    return options.sort((left,right)=>right.level-left.level)[0]||null;
  }
  function actionSkillOption(a,kind) {
    return kind==='action_skill'?selectedSkillOption(a):['action_item','action_ether'].includes(kind)?itemSkillOption(a):null;
  }
  function startSkillCooldown(s,a,kind) {
    if(s.skillCooldownVersion!==1||['action_item','action_ether'].includes(kind)||kind==='action_skill'&&activeSkill(a)==='skill_spear_throw')return;
    const option=actionSkillOption(a,kind);
    if(option)(a.skillCooldowns||(a.skillCooldowns={}))[option.key]=2;
  }
  function finishOpportunity(a) {
    for(const key of ['blindTurns','slowTurns','hawkTurns']){
      if(a[key]>1)a[key]--;else delete a[key];
    }
    for(const key of ['assaultOrder','guardOrder','marchOrder'])delete a[key];
    if(!a.skillCooldowns)return;
    for(const key of Object.keys(a.skillCooldowns)){
      if(a.skillCooldowns[key]>1)a.skillCooldowns[key]--;
      else delete a.skillCooldowns[key];
    }
    if(!Object.keys(a.skillCooldowns).length)delete a.skillCooldowns;
  }
  function itemUseLevel(a) {
    // Campaign equipment requires a fist in at least one hand. Old standalone
    // battles without equipment metadata retain their original rules.
    if(a.side==='ally'&&a.equipment&&!['rightHand','leftHand'].some(slot=>(a.skillSources||[]).some(source=>source.id==='skill_item_use'&&source.slot===slot&&(source.itemId===`empty-${slot}`||/^fist(?:-[12])?$/.test(source.itemId||'')))))return 0;
    return a.side!=='ally'||a.skillSources===undefined?3:itemSkillOption(a)?.level||0;
  }
  function itemInRange(a,b) {
    const level=itemUseLevel(a);
    return b.side===a.side&&(level>=3||level===2&&range(a,b)<=1||level===1&&a.id===b.id);
  }
  function grappleCell(a,b) {
    const facing=a.bridgeHook?-1:1;
    return b.hp>0&&y(b.pos)===y(a.pos)&&x(b.pos)-x(a.pos)===2*facing?b.pos-facing:null;
  }
  function sweepCells(a) {
    return Array.from({length:50},(_,p)=>p).filter(p=>p!==a.pos&&Math.abs(x(p)-x(a.pos))<=1&&Math.abs(y(p)-y(a.pos))<=1);
  }
  const sweepChance=a=>[.5,.75,1][Math.min(3,skillLevel(a,'skill_leg_sweep'))-1];
  const sweepTargets=(s,a)=>alive(s).filter(u=>u.side!==a.side&&sweepCells(a).includes(u.pos));
  function vaultCell(s,a,p) {
    return canEnter(a,p)&&range(a,{pos:p})===2&&(x(a.pos)===x(p)||y(a.pos)===y(p))&&freeCell(s,p);
  }
  function skillInfo(a) {
    if(activeSkill(a)==='skill_snipe')return {name:'スナイプ',level:skillLevel(a),cost:skillCost(a),target:'unit',reach:attackReach(a,'action_skill'),description:`各武器の射程をこの一撃だけ+${snipeExtension(a)}。届く武器のATKを合算。MP${skillCost(a)}。`};
    if(activeSkill(a)==='skill_stamp')return {name:'スタンプ',level:1,cost:1,target:'cell',description:'右隣と、その上下の計3マスを指定。次の本人の行動で指定マスへ発動。対象を追尾せず、構え開始時にMP1を消費し、中断しても戻らない。使用後は次の本人の行動1回再使用不可。'};
    if(activeSkill(a)!=='skill_ambush'){const d=equipmentSkills[activeSkill(a)];return d?{...d,level:skillLevel(a)}:null;}
    const level=skillLevel(a);
    return {name:'奇襲',level,cost:skillCost(a),target:'unit',description:'奇襲Lv'+level+': '+(level===1?'前方のみ（味方は右、敵は左）':level===2?'同じ横列の左右':'上下左右の直線')+'。遮るキャラなしで手前に着地し、距離1の通常攻撃相当。MP'+skillCost(a)+'。'};
  }
  function attackReach(a,kind='action_attack') {
    const skill=kind==='action_skill'?activeSkill(a):null;
    // Support skills have their own specified reach, independent of hand order.
    if(skill==='skill_cover')return 1;
    if(skill==='skill_heal')return 2;
    if(skill==='skill_spear_throw')return 4;
    if((kind==='action_attack'||skill==='skill_snipe')&&a.attackWeapons)return Math.max(0,...a.attackWeapons.map(w=>w.reach+(skill==='skill_snipe'?snipeExtension(a):0)));
    if(skill&&equipmentSkills[skill])return equipmentSkills[skill].reach;
    return a.reach+(skill==='skill_snipe'?snipeExtension(a):0);
  }
  function stampCells(a,center,s=null) {
    if(!Number.isInteger(center)||center<0||center>=50)return [];
    const free=s?.freeStampCells===true;
    if(free){
      if(range(a,{pos:center})!==1)return [];
    }else{
      if(x(a.pos)>=9||center!==a.pos+1)return [];
    }
    const dx=x(center)-x(a.pos),dy=y(center)-y(a.pos);
    return [-1,0,1].map(offset=>({x:x(center)+(dy?offset:0),y:y(center)+(dx?offset:0)}))
      .filter(p=>p.x>=0&&p.x<10&&p.y>=0&&p.y<5).map(p=>p.y*10+p.x);
  }
  const boosted=(s,side='ally')=>formation(s,side)&&alive(s).some(u=>u.side===side&&u.boost);
  const templates = [
    {id:"guard",job:"job_warrior",name:"ガロ",role:"盾役",icon:"盾",pos:24,max:180,atk:26,agi:10,reach:1,mp:6,image:"knight.png"},
    {id:"archer",job:"job_archer",name:"リノ",role:"弓手",icon:"弓",pos:13,max:100,atk:25,agi:14,reach:3,mp:4,image:"archer.png"},
    {id:"mage",job:"job_mage",name:"ミオ",role:"魔法使い",icon:"癒",pos:33,max:100,atk:14,agi:11,reach:2,mp:8,image:"healer.png"},
    {id:"scout",job:"job_scout",name:"ニカ",role:"スカウト",icon:"斥",pos:4,max:105,atk:23,agi:13,reach:1,mp:5,image:"scout.png"},
    {id:"porter",job:"job_porter",name:"トワ",role:"ポーター",icon:"運",pos:22,max:110,atk:0,agi:12,reach:0,mp:6,image:"porter.png"},
    {id:"warrior",job:"job_warrior",name:"槌戦士（仮）",role:"槌戦士",icon:"槌",weapon:"hammer",pos:24,max:180,atk:26,agi:10,reach:1,mp:6,image:"warrior.png"}
  ];
  const legacyRoster=templates.flatMap((t,i)=>t.id==='warrior'?[t]:[t,{...t,id:t.id+'-2',name:['バルト','セナ','ユイ','ルカ','ハル'][i]}]);
  const recruitRoster=require('./recruit-roster.js')(templates);
  // A successor can share the first porter's appearance and still travel alongside them.
  const successors=recruitRoster.map(t=>({...t,id:t.id+'_successor'}));
  const roster=[...legacyRoster,...recruitRoster];
  const registeredTemplates=recruitRoster.map(t=>({...t,id:t.id+'_registered'}));
  const memberTemplate=id=>roster.find(t=>t.id===id)||successors.find(t=>t.id===id)||registeredTemplates.find(t=>t.id===id);
  const defaultIds=['guard','archer','mage','scout'];
  function swapTarget(s,a,p){
    if(a.job!=='job_porter'||!canEnter(a,p)||p===a.pos)return null;
    const b=alive(s).find(u=>u.side===a.side&&u.id!==a.id&&u.pos===p);
    if(!b||!canEnter(b,a.pos))return null;
    return paths({...s,units:s.units.filter(u=>u.id!==b.id)},a,moveReach(a)).has(p)?b:null;
  }
  const canEnter = (_a,p) => Number.isInteger(p)&&p>=0&&p<50;
  function paths(s,a,max=49,avoid=null) {
    const occupied=new Set(alive(s).filter(u=>u.id!==a.id).map(u=>u.pos));
    const found=new Map([[a.pos,[]]]), queue=[a.pos];
    for(let i=0;i<queue.length;i++) {
      const p=queue[i], route=found.get(p);
      if(route.length>=max)continue;
      for(const q of [x(p)>0?p-1:-1,x(p)<9?p+1:-1,y(p)>0?p-10:-1,y(p)<4?p+10:-1]) {
        if(q===avoid||Field.wall(s,q)||!canEnter(a,q)||occupied.has(q)||found.has(q))continue;
        found.set(q,[...route,q]);queue.push(q);
      }
    }
    return found;
  }
  function ambush(s,a,b) {
    if(!b||activeSkill(a)!=='skill_ambush'||a.side===b.side||b.hp<=0)return null;
    const level=skillLevel(a),horizontal=y(a.pos)===y(b.pos),vertical=x(a.pos)===x(b.pos);
    if(!level||!horizontal&&!(level>=3&&vertical))return null;
    const direction=horizontal?Math.sign(x(b.pos)-x(a.pos)):Math.sign(y(b.pos)-y(a.pos));
    if(!direction||level===1&&direction!==(a.side==='ally'?1:-1))return null;
    const step=direction*(horizontal?1:10),destination=b.pos-step, route=[];
    if(!canEnter(a,destination))return null;
    for(let p=a.pos+step;p!==b.pos;p+=step){
      if(Field.wall(s,p)||alive(s).some(u=>u.id!==a.id&&u.pos===p))return null;
      route.push(p);
    }
    return {destination,path:route};
  }
  function inRange(a,side,pos,kind,s) {
    if(kind==='action_return')return hasEffect(a,'skill_return_home')&&!(s?.skillCooldownVersion===1?returnSkillOption(a)?.used:a.returnUsed)&&pos!==a.pos&&boardOf(pos)===a.side&&(!s||freeCell(s,pos));
    if(kind==='action_skill'&&activeSkill(a)==='skill_stamp')return stampCells(a,pos,s).length>0;
    if(kind==='action_skill'&&activeSkill(a)==='skill_spear_throw')return side!==a.side&&range(a,{pos})===4;
    if(kind==='action_skill'&&activeSkill(a)==='skill_grapple')return grappleCell(a,{side,pos,hp:1})!==null;
    if(kind==='action_skill'&&activeSkill(a)==='skill_brace')return !!s&&side!==a.side&&pushCell(s,a,{pos})!==null;
    if(kind==='action_skill'&&activeSkill(a)==='skill_unravel_mana')return side!==a.side&&range(a,{pos})<=attackReach(a,kind);
    if(kind==='action_skill'&&activeSkill(a)==='skill_item_use')return false;
    if(kind==='action_skill'&&activeSkill(a)==='skill_leg_sweep')return sweepCells(a).includes(pos);
    if(kind==='action_skill'&&activeSkill(a)==='skill_pole_vault')return !!s&&vaultCell(s,a,pos);
    if(a.job==='job_porter')return kind==='action_skill'&&side===a.side&&pos===a.pos;
    if(kind==='action_skill'&&activeSkill(a)==='skill_ambush')return !!(s&&ambush(s,a,{side,pos,hp:1}));
    const support=kind==='action_skill'&&['skill_cover','skill_heal','skill_healing_cross','skill_defense_line','skill_mana_gift'].includes(activeSkill(a));
    return (support?side===a.side:side!==a.side)&&range(a,{pos})<=attackReach(a,kind)&&(support||kind!=='action_skill'||reachFilteredPower(a,{pos},kind).base>0);
  }
  const HardTrial = require('./trials/hard-threat.cjs');
  const AccuracyTrial = require('./trials/accuracy.cjs');
  function legalFor(s,a,kind,target) {
    if(s.deploying||s.result||!a||a.hp<=0||a.pendingStamp)return false;
    if(s.apVersion){
      if(typeof kind!=='string'||AP.reason(s,a,kind,kind==='action_skill'?activeSkill(a):null))return false;
      if(kind==='action_end_turn')return a.side==='ally'&&target==null;
    }
    if(kind==='action_skill'&&!activeSkill(a))return false;
    if(s.skillCooldownVersion===1&&kind==='action_skill'&&actionSkillOption(a,kind)?.cooldown>0)return false;
    if(Object.hasOwn(orders,kind))return a.side==='ally'&&target==null&&s.commandGauge===3;
    const tool=tacticalItem(kind);
    if(tool){
      const recipient=alive(s).find(u=>u.id===target);
      return a.side==='ally'&&!!s.itemInventories&&itemCount(s,a,tool.id)>0&&!!recipient&&
        (tool.effect==='hawk'?recipient.side===a.side:recipient.side!==a.side)&&range(a,recipient)<=3;
    }
    if(HardTrial.isResponse(kind))return HardTrial.legal(s,a,kind,target);
    if(kind==='action_cut_rope')return !!s.beacon&&a.side==='ally'&&target==null&&range(a,{pos:s.beacon.rope})===1;
    if(kind==='action_repair_cargo')return a.side==='ally'&&a.job==='job_porter'&&target==null&&s.freightHit===true&&!s.freightRepaired;
    if(kind==='action_defend')return true;
    if(kind==='action_move')return target!==a.pos&&(paths(s,a,moveReach(a,s)).has(target)||!!swapTarget(s,a,target));
    if(kind==='action_return')return Number.isInteger(target)&&target>=0&&target<50&&inRange(a,a.side,target,kind,s);
    if(kind==='action_skill'&&equipmentSkills[activeSkill(a)]){
      const id=activeSkill(a),d=equipmentSkills[id];if(a.mp<d.cost||id==='skill_item_use')return false;
      if(id==='skill_leg_sweep')return target===a.id;
      if(id==='skill_spear_throw'){const option=selectedSkillOption(a),b=alive(s).find(u=>u.id===target);return !!b&&b.side!==a.side&&range(a,b)===4&&['rightHand','leftHand'].includes(option?.slot)&&a.equipment?.[option.slot]===option.itemId&&option.itemId==='javelin-wood';}
      if(id==='skill_pole_vault')return vaultCell(s,a,target);
      if(d.target==='pair'||d.target==='upToTwo'){
        return Array.isArray(target)&&target.length>0&&target.length<=2&&(d.target!=='pair'||target.length===2)&&new Set(target).size===target.length&&target.every(t=>{const b=alive(s).find(u=>u.id===t);return b&&b.id!==a.id&&inRange(a,b.side,b.pos,kind,s);});
      }
      const b=alive(s).find(u=>u.id===target);if(!b||!inRange(a,b.side,b.pos,kind,s))return false;
      if(id==='skill_unravel_mana')return b.mp>0;
      if(id==='skill_retreat_slash')return retreatCell(s,a)!==null;
      if(id==='skill_healing_cross')return alive(s).some(u=>u.side===a.side&&crossCells(b.pos).includes(u.pos)&&u.hp<u.max);
      if(id==='skill_mana_gift')return b.id!==a.id&&a.mp>0&&b.mp<b.maxMp;
      return true;
    }
    if(kind==='action_skill'&&activeSkill(a)==='skill_stamp')return a.mp>0&&stampCells(a,target,s).length>0;
    const b=alive(s).find(u=>u.id===target);if(!b)return false;
    if(kind==='action_ether')return a.side==='ally'&&a.job==='job_porter'&&itemCount(s,a,'ether')>0&&itemInRange(a,b)&&b.mp<b.maxMp;
    if(kind==='action_item')return itemCount(s,a,'potion')>0&&itemInRange(a,b)&&b.hp<b.max;
    if(kind==='action_attack')return a.job!=='job_porter'&&b.side!==a.side&&range(a,b)<=attackReach(a,'action_attack');
    if(kind!=='action_skill'||a.mp<skillCost(a))return false;
    if(a.job==='job_porter')return b.id===a.id&&formation(s,a.side);
    if(activeSkill(a)==='skill_ambush')return !!ambush(s,a,b);
    if(!inRange(a,b.side,b.pos,kind,s))return false;
    return activeSkill(a)==='skill_heal'?b.hp<b.max:activeSkill(a)==='skill_cover'?b.id!==a.id:true;
  }
  const legal=(s,k,t)=>legalFor(s,s.units.find(u=>u.id===s.actor),k,t);
  function standardDefense(s,u) {
    if(!s.standardBearerId||u.side!=='enemy'||u.hp<=0||u.id===s.standardBearerId)return 0;
    const bearer=s.units.find(v=>v.id===s.standardBearerId);
    return bearer?.hp>0&&range(bearer,u)===1?4:0;
  }
  function damageResult(s,target,power,formed=formation(s,target.side)) {
    const protector=alive(s).find(u=>u.side===target.side&&(u.cover===target.id||u.covers?.includes(target.id)));
    const recipient=protector||target,formationFactor=formed?(boosted(s,target.side)?.65:.75):1,guardFactor=recipient.guard?.5:recipient.guardOrder?.75:1;
    const physicalDefense=(recipient.def??0)+standardDefense(s,recipient);
    const raw=typeof power==='number'?power-physicalDefense:Object.entries(power).reduce((n,[kind,value])=>{
      const defense={physical:physicalDefense,fire:recipient.defFire??0,water:recipient.defWater??0,earth:recipient.defEarth??0}[kind]||0;
      const element=recipient.element,advantage={water:'fire',fire:'earth',earth:'water'}[kind],disadvantage={fire:'water',earth:'fire',water:'earth'}[kind];
      const factor=!element||element==='none'||kind==='physical'?1:advantage===element?1.25:disadvantage===element?0.75:1;
      return n+Math.max(0,value-defense)*factor;
    },0);
    const hit=Math.max(0,Math.round(raw*formationFactor*guardFactor));
    return {protector,recipient,hit};
  }
  function attackAccuracy(s,a,recipient,kind='action_attack'){
    const campaign=s.difficulty==='normal'||s.difficulty==='hard';
    const sweep=kind==='action_skill'&&activeSkill(a)==='skill_leg_sweep';
    const base=sweep?Math.round(sweepChance(a)*100):campaign?(s.difficulty==='hard'?85:95):100;
    const parts=[{label:sweep?'足払い':'基礎',points:base}];
    if(campaign){
      if(s.weather==='storm')parts.push({label:'嵐',points:-12});
      if(s.weather==='fog')parts.push({label:'濃霧',points:-15});
      if(s.night)parts.push({label:'夜間',points:-6});
    }
    const evasion=kind==='action_attack'||(campaign&&!sweep)?Math.round(evasionChance(recipient)*100):0;
    const chain=Field.chain(a,recipient);
    if(s.field&&chain&&(kind==='action_attack'||!sweep&&['skill_snipe','skill_ambush','skill_knockback','skill_pincer','skill_retreat_slash','skill_spear_throw'].includes(activeSkill(a))))parts.push({label:chain+'C',points:10*chain});
    if(evasion)parts.push({label:'回避',points:-evasion});
    if(a.blindTurns)parts.push({label:'暗闇',points:-25});
    if(a.hawkTurns)parts.push({label:'鷹の目',points:25});
    return {percent:Math.min(100,Math.max(0,parts.reduce((n,p)=>n+p.points,0))),parts};
  }
  function attackPreview(s,a,target) {
    if(!legalFor(s,a,'action_attack',target.id))return null;
    const contribution=reachFilteredPower(a,target),{recipient,hit}=damageResult(s,target,power(s,a,contribution.components,false));
    return {targetId:target.id,targetName:target.name,recipientId:recipient.id,recipientName:recipient.name,damage:hit,hpLoss:Math.min(recipient.hp,hit),evasionChance:evasionChance(recipient),accuracy:attackAccuracy(s,a,recipient),...contribution};
  }
  function receive(s,target,power,formed=formation(s,target.side),contribution=null) {
    const {protector,recipient,hit}=damageResult(s,target,power,formed);
    if(s.damagePreviewEvents)s.damagePreviewEvents.push({targetId:target.id,targetName:target.name,recipientId:recipient.id,recipientName:recipient.name,damage:hit,hpLoss:Math.min(recipient.hp,hit),...(contribution||{base:power,weapons:[],bonus:0})});
    if(hit===0)Presentation.feedback(s,recipient,'block');
    if(hit>0 && recipient.carriesFreight){
      s.freightHits=(s.freightHits||0)+1;
      if(s.linkupQualityGuard && !s.linkupQualityGuardUsed){
        s.linkupQualityGuardUsed=true;
        log(s,'連結の荷守り：荷傷みを1回軽減（品質S保護）。');
      }else{
        s.freightHit=true;
      }
    }
    recipient.hp=Math.max(0,recipient.hp-hit);
    if(recipient.hp===0&&recipient.id===s.cargoOwnerId)checkFreight(s);
    if(recipient.hp===0&&recipient.covers)recipient.covers=[];
    log(s,`${protector?`${recipient.name}が${target.name}をかばう：`:""}${recipient.name}に${hit}ダメージ${recipient.hp===0?"・戦闘不能":""}`);
  }
  function apply(s,a,kind,target,landing,fixedCells,random=Math.random,resolvingCast=false,assumeHit=false) {
    function damageSkill(unit,components,contribution){
      if((s.difficulty||a.blindTurns)&&!assumeHit){
        const recipient=damageResult(s,unit,0).recipient;
        const {percent}=attackAccuracy(s,a,recipient,'action_skill');
        if(percent<100&&random()>=percent/100){Presentation.feedback(s,recipient,'miss');log(s,a.name+'の攻撃は外れた。');return false;}
      }
      receive(s,unit,components,undefined,contribution);
      return true;
    }
    if(kind==='action_skill'&&activeSkill(a)==='skill_stamp'&&!resolvingCast){
      const option=selectedSkillOption(a);
      a.pendingStamp={key:option.key,center:target,origin:a.pos,cells:[...(fixedCells||stampCells(a,target,s))]};
      Presentation.mark(s,a,'action_cast',target,{activeSkill,skillName});a.mp-=skillCost(a);log(s,`${a.name}はスタンプを構えた。次の本人の行動で指定マスへ発動する。`);return;
    }
    Presentation.mark(s,a,kind,target,{activeSkill,skillName,...(resolvingCast?{resolvedCells:fixedCells}:{})});
    const tool=tacticalItem(kind);
    if(tool){
      const recipient=s.units.find(u=>u.id===target);
      consumeItem(s,a,tool.id);
      if(tool.effect==='stun'){
        recipient.skipNextTurn=true;
        if(HardTrial.pending(s,recipient)){
          s.hardThreat.active=false;s.hardThreat.resolved='interrupted';recipient.next+=8;log(s,'詠唱ブレイク！');
        }
      }else if(tool.effect==='delay'){
        recipient.next+=8;
      }else if(tool.effect==='slow'){
        if(!recipient.slowTurns)recipient.next=a.next+Math.max(0,recipient.next-a.next)/0.65;
        recipient.slowTurns=3;
        Field.cancel(s,recipient,'遅延',log);
      }else if(tool.effect==='blind')recipient.blindTurns=2;
      else recipient.hawkTurns=recipient===a?3:2;
      Presentation.feedback(s,recipient,tool.effect==='delay'?'slow':tool.effect);
      log(s,a.name+'：'+tool.name+' → '+recipient.name);
      return;
    }
    startSkillCooldown(s,a,kind);
    if(kind==='action_return'){a.pos=target;Field.land(s,a,log);if(s.skillCooldownVersion===1){const option=returnSkillOption(a);(a.returnUsedGrants||(a.returnUsedGrants={}))[option.key]=true;}else a.returnUsed=true;emit(s,a,'skill_return_home',{target});log(s,`${a.name}の帰還 → (${x(target)+1},${y(target)+1})`);return;}
    if(kind==='action_skill'&&equipmentSkills[activeSkill(a)]){
      const id=activeSkill(a),b=s.units.find(u=>u.id===target),d=equipmentSkills[id];
      a.mp-=d.cost;emit(s,a,id,{target});log(s,`${a.name}の${d.name}`);
      if(id==='skill_unravel_mana'){const before=b.mp;b.mp--;log(s,`${b.name}のMP ${before} → ${b.mp}`);return;}
      if(id==='skill_brace'){b.pos=pushCell(s,a,b);Field.cancel(s,b,'押し出し',log);Field.land(s,b,log);a.guard=true;log(s,`${b.name}を1マス押し、${a.name}は防御。`);return;}
      if(id==='skill_spear_throw'){
        const option=selectedSkillOption(a),weapon=a.attackWeapons.find(w=>w.slot===option.slot&&w.itemId===option.itemId);
        const components={physical:weapon.atk+(a.attackBonus||0),fire:weapon.atkFire||0,water:weapon.atkWater||0,earth:weapon.atkEarth||0};
        const contribution={base:Object.values(components).reduce((n,v)=>n+v,0),weapons:[weapon],bonus:a.attackBonus||0,components};
        damageSkill(b,power(s,a,components),contribution);
        (a.thrownWeapons||(a.thrownWeapons={}))[option.slot]=option.itemId;
        a.equipment[option.slot]='empty-'+option.slot;
        a.attackWeapons=a.attackWeapons.filter(w=>w.slot!==option.slot);
        a.skillSources=a.skillSources.flatMap(source=>source.slot===option.slot?(source.grantSlot===1?[{id:'skill_item_use',slot:option.slot,itemId:'empty-'+option.slot,grantSlot:1,classification:'passive',level:a.job==='job_porter'?3:1}]:[]):[source]);
        a.activeSkills=[...new Set(a.skillSources.filter(source=>source.classification==='active'&&source.id!=='skill_return_home').map(source=>source.id))];
        a.effects=[...new Set(a.skillSources.filter(source=>source.classification==='passive'||source.id==='skill_return_home').map(source=>source.id))];
        a.equippedSkill=a.activeSkills[0]||null;delete a.selectedSkill;delete a.selectedSkillKey;
        const first=a.attackWeapons[0];a.weapon=first?require('./master-data.cjs').getMaster().gear.find(g=>g.id===first.itemId)?.type:'empty';a.atk=first?first.atk+(a.attackBonus||0):(a.attackBonus||0);a.reach=first?.reach||1;
        if(a.skillCooldowns)delete a.skillCooldowns[option.key];
        log(s,'投げた手は拳になった。槍は戦闘後に回収する。');return;
      }
      if(id==='skill_leg_sweep'){
        for(const u of sweepTargets(s,a)){
          const chance=AccuracyTrial.chance(s,a,kind,id);
          const success=chance===null?(assumeHit||random()<attackAccuracy(s,a,u,kind).percent/100):AccuracyTrial.attempt(s,a,kind,u.id,chance,{assumeHit});
          if(success)u.skipNextTurn=true; // Repeated successes never add skipped turns.
          log(s,`${u.name}：足払い${success?'成功（次の1手番をスキップ）':'失敗'}`);
        }
        return;
      }
      if(id==='skill_pole_vault'){a.pos=target;Field.land(s,a,log);log(s,`${a.name}が${x(target)+1},${y(target)+1}へ跳躍。`);return;}
      if(id==='skill_grapple'){const p=grappleCell(a,b);if(a.bridgeHook&&hasEffect(b,'skill_hook_resist')){log(s,b.name+'は踏み靴で鉤引きに耐えた。');return;}if(freeCell(s,p)){b.pos=p;Field.cancel(s,b,'引き寄せ',log);Field.land(s,b,log);log(s,`${b.name}を1マス引き寄せた。`);}else log(s,'引き寄せ先が占有されているため移動なし。');return;}
      if(id==='skill_mana_gift'){const amount=Math.min(2,a.mp,b.maxMp-b.mp);a.mp-=amount;b.mp+=amount;log(s,`${a.name}から${b.name}へMP${amount}移譲。`);return;}
      if(id==='skill_defense_line'){a.covers=[...target];a.cover=null;log(s,`次の本人の番まで ${target.map(id=>s.units.find(u=>u.id===id).name).join('・')} をかばう。`);return;}
      if(id==='skill_healing_cross'){for(const u of alive(s).filter(u=>u.side===a.side&&crossCells(b.pos).includes(u.pos))){const n=Math.min(30,u.max-u.hp);u.hp+=n;log(s,`${u.name}のHP＋${n}`);}return;}
      const factor=power(s,a,1);
      if(id==='skill_split_shot'){for(const id of target){const u=s.units.find(u=>u.id===id),contribution=reachFilteredPower(a,u,'action_skill');if(u.hp>0&&contribution.base>0)damageSkill(u,Object.fromEntries(Object.entries(contribution.components).map(([k,v])=>[k,v*factor*.6])),contribution);}return;}
      const destination=id==='skill_retreat_slash'?retreatCell(s,a):null;
      const multiplier=id==='skill_retreat_slash'?.7:id==='skill_pincer'&&alive(s).some(u=>u.side===a.side&&u.id!==a.id&&range(u,b)===1)?1.5:1;
      const contribution=reachFilteredPower(a,b,'action_skill');
      const hit=contribution.base>0&&damageSkill(b,Object.fromEntries(Object.entries(contribution.components).map(([k,v])=>[k,v*factor*multiplier])),contribution);
      if(id==='skill_retreat_slash'){a.pos=destination;Field.land(s,a,log);log(s,`${a.name}が後退。`);}
      if(id==='skill_knockback'&&hit&&b.hp>0){const {pos:p,loss,interruptsCast}=pushImpact(s,a,b);if(p!==null){
        b.pos=p;Field.cancel(s,b,'押し出し',log);Field.land(s,b,log);log(s,`${b.name}を1マス押し出した。`);
      }else if(s.field){
        b.hp-=loss;log(s,b.name+'：衝突 HP−'+loss);
        if(interruptsCast)Field.cancel(s,b,'壁衝突',log);
      }
      else log(s,'押し出し先なし：攻撃のみ。');}
      return;
    }
    if(kind==='action_move'){const b=swapTarget(s,a,target);if(hasEffect(a,'skill_first_stride')&&!a.firstMoveUsed){a.firstMoveUsed=true;emit(s,a,'skill_first_stride',{target});log(s,`${a.name}の先駆け：最初の移動。`);}if(b){b.pos=a.pos;a.pos=target;log(s,`${a.name}と${b.name}が入れ替わった。`);}else{a.pos=target;log(s,`${a.name}が${boardOf(target)==='ally'?'味方陣':'敵陣'}へ移動。`);}
      Field.land(s,a,log);
      if(s.sluice && !s.sluice.open && operatesSluiceLever(a, s.sluice)){
        s.sluice.open=true;log(s,`${a.name}が巻上機を回した。水門が開いた！`);
      }
      return;}
    if(kind==='action_cut_rope'){s.beacon.cut=true;log(s,a.name+'が吊り索を切り、火床が谷へ落ちた。');return;}
    if(kind==='action_repair_cargo'){s.freightHit=false;s.freightRepaired=true;log(s,`${a.name}が荷を締め直した。荷品質の損傷を回復（HP・毒はそのまま）。`);return;}
    if(kind==='action_defend')return defend(s,a);
    const b=s.units.find(u=>u.id===target);
    if(kind==='action_ether'){consumeItem(s,a,'ether');const heal=Math.min(3,b.maxMp-b.mp);b.mp+=heal;log(s,`${a.name}のエーテル：${b.name}のMP＋${heal}`);return;}
    if(kind==='action_item'){consumeItem(s,a,'potion');const heal=Math.min(55,b.max-b.hp);b.hp+=heal;log(s,`${a.name}の回復薬：${b.name}のHP＋${heal}`);return;}
    if(kind==='action_skill'&&!resolvingCast)a.mp-=skillCost(a);
    if(kind==='action_skill'&&activeSkill(a)==='skill_stamp'){
      const cells=fixedCells||stampCells(a,target,s),targets=alive(s).filter(u=>u.side!==a.side&&cells.includes(u.pos));
      // 各対象へ通常威力。陣形・かばう・防御は既存のダメージ処理を使う。
      const factor=power(s,a,1);
      log(s,`${a.name}のスタンプ → 中心(${x(target)+1},${y(target)+1})・${cells.length}マス${targets.length?'':'：空振り。'}`);
      for(const enemy of targets){const contribution=reachFilteredPower(a,enemy,'action_skill');if(enemy.hp>0&&contribution.base>0)damageSkill(enemy,Object.fromEntries(Object.entries(contribution.components).map(([k,v])=>[k,v*factor])),contribution);}
      return;
    }
    if(kind==='action_skill'&&a.job==='job_porter'){a.boost=true;log(s,`${a.name}の陣形強化：次の本人の番まで攻撃＋75％・被害−35％。重複なし。`);return;}
    if(kind==='action_skill'&&activeSkill(a)==='skill_heal'){const heal=Math.min(60,b.max-b.hp);b.hp+=heal;log(s,`${a.name}のヒール：${b.name}のHP＋${heal}`);return;}
    if(kind==='action_skill'&&activeSkill(a)==='skill_cover'){a.cover=b.id;log(s,`${a.name}は次の自分の番まで${b.name}をかばう。`);return;}
    if(kind==='action_skill'&&activeSkill(a)==='skill_ambush'){a.pos=landing;Field.land(s,a,log);if(a.hp<=0)return;}
    log(s,`${a.name}の${kind==='action_skill'?skillName(a):'攻撃'} → ${b.name}`);
    const contribution=reachFilteredPower(a,b,kind);
    const accuracy=AccuracyTrial.chance(s,a,kind,activeSkill(a));
    if(accuracy!==null&&!AccuracyTrial.attempt(s,a,kind,b.id,accuracy,{assumeHit})){Presentation.feedback(s,b,'miss');log(s,`攻撃ミス（命中${accuracy}%）。`);return;}
    if(kind==='action_attack'&&accuracy===null&&(s.difficulty||a.blindTurns||a.hawkTurns)){
      const recipient=damageResult(s,b,0).recipient,percent=attackAccuracy(s,a,recipient).percent;
      if(!assumeHit&&percent<100){
        const roll=random();
        if(roll>=percent/100){
          if(roll<(percent+Math.round(evasionChance(recipient)*100))/100)emit(s,recipient,'skill_evasion',{sourceId:a.id});
          Presentation.feedback(s,recipient,'miss');log(s,a.name+'の攻撃は外れた。');return;
        }
      }
    }else if(kind==='action_attack'&&accuracy===null){const recipient=damageResult(s,b,0).recipient,chance=evasionChance(recipient);if(chance>0&&random()<chance){emit(s,recipient,'skill_evasion',{sourceId:a.id});Presentation.feedback(s,recipient,'miss');log(s,`${recipient.name}は攻撃を回避した。`);return;}}
    if(contribution.base>0){
      if(kind==='action_skill'&&accuracy===null)damageSkill(b,power(s,a,contribution.components),contribution);
      else receive(s,b,power(s,a,contribution.components),undefined,contribution);
    }
  }
  // Run the exact action on a detached copy; no turn advance or live events.
  function applyOrder(s,kind){
    const order=orders[kind];
    for(const ally of alive(s).filter(u=>u.side==='ally'))ally[order.effect]=true;
    if(s.field&&kind==='action_order_march'){
      const now=s.units.find(u=>u.id===s.actor).next;
      for(const ally of alive(s).filter(u=>u.side==='ally'))ally.next=now+(ally.next-now)*0.65;
    }
    s.commandGauge=-1;
    log(s,'号令：'+order.name);
  }
  function tacticalPreview(s,a,kind,target){
    const tool=tacticalItem(kind);
    if(!tool||!legalFor(s,a,kind,target))return null;
    const projected=structuredClone(s),actor=projected.units.find(u=>u.id===a.id);
    apply(projected,actor,kind,target);
    const unit=projected.units.find(u=>u.id===target);
    const position=state=>{
      const turns=queue(state);
      const index=turns.findIndex(turn=>turn.id===target&&!turn.skip);
      return index<0?turns.length:index;
    };
    return {effect:tool.effect,hitPercent:100,targetNext:unit.next,orderDelta:position(s)-position(projected),
      castBreak:!!s.hardThreat?.active&&projected.hardThreat?.resolved==='interrupted'};
  }
  function effectPreview(s,a,kind,target) {
    if(!legalFor(s,a,kind,target))return [];
    if(Object.hasOwn(orders,kind))return [];
    if(tacticalItem(kind))return [{id:target,...tacticalPreview(s,a,kind,target)}];
    if(kind==='action_repair_cargo')return [{id:a.id,repairCargo:true}];
    if(kind==='action_skill'&&activeSkill(a)==='skill_stamp')return [{id:a.id,cast:true,cells:stampCells(a,target,s),mp:-1}];
    if(kind==='action_skill'&&activeSkill(a)==='skill_leg_sweep')return [{id:a.id,mp:-1},...sweepTargets(s,a).map(u=>({id:u.id,skipChance:(AccuracyTrial.chance(s,a,kind,activeSkill(a))??attackAccuracy(s,a,u,kind).percent)/100,alreadySkipping:!!u.skipNextTurn}))];
    const copy=JSON.parse(JSON.stringify(s)),actor=copy.units.find(u=>u.id===a.id);
    const landing=kind==='action_skill'&&activeSkill(actor)==='skill_ambush'?ambush(copy,actor,copy.units.find(u=>u.id===target))?.destination:undefined;
    apply(copy,actor,kind,target,landing,undefined,()=>1,false,true);
    const changes=copy.units.map(u=>{const old=s.units.find(v=>v.id===u.id);return {id:u.id,position:u.pos!==old.pos?u.pos:null,hp:u.hp-old.hp,mp:u.mp-old.mp,guard:u.guard&&!old.guard,boost:u.boost&&!old.boost,cover:u.cover!==old.cover?u.cover:null,covers:JSON.stringify(u.covers)!==JSON.stringify(old.covers)?u.covers:[]};}).filter(e=>e.position!==null||e.hp||e.mp||e.guard||e.boost||e.cover||e.covers?.length);
    if(kind==='action_skill'&&activeSkill(a)==='skill_unravel_mana'){
      for(const change of changes){
        const unit=s.units.find(u=>u.id===change.id);
        change.mpBefore=unit.mp;change.mpAfter=unit.mp+change.mp;
        change.stopsHeal=unit.id===target&&['skill_heal','skill_healing_cross'].includes(activeSkill(unit))&&unit.mp>=skillCost(unit)&&change.mpAfter<skillCost(unit);
      }
    }
    return changes;
  }
  function damagePreview(s,a,kind,target) {
    if(!['action_attack','action_skill'].includes(kind)||!legalFor(s,a,kind,target)||kind==='action_skill'&&activeSkill(a)==='skill_leg_sweep')return [];
    const copy=JSON.parse(JSON.stringify(s)),actor=copy.units.find(u=>u.id===a.id);
    copy.damagePreviewEvents=[];
    const landing=kind==='action_skill'&&activeSkill(actor)==='skill_ambush'?ambush(copy,actor,copy.units.find(u=>u.id===target))?.destination:undefined;
    apply(copy,actor,kind,target,landing,undefined,()=>1,false,true);
    return copy.damagePreviewEvents.map(hit=>({...hit,...(kind==='action_attack'?{evasionChance:evasionChance(copy.units.find(u=>u.id===hit.recipientId))}:{})}));
  }
  // Choose an enemy action on its turn from the live board. Nothing about the
  // target, movement path, or attack cells is stored between turns.
  function fugitiveRoute(s){
    const {targetId,net,exit}=s.bounty,runner=s.units.find(u=>u.id===targetId);
    if(!runner||runner.hp<=0||s.result)return [];
    const routes=paths(s,runner,49,net);
    if(routes.has(exit))return routes.get(exit);
    const distance=p=>range({pos:p},{pos:exit});
    const closest=[...routes.keys()].sort((a,b)=>distance(a)-distance(b))[0];
    return routes.get(closest);
  }
  function beaconOutcome(s){
    if(!s.beacon)return null;
    if(s.beacon.cut)return 'rope_cut';
    if(s.units.find(u=>u.id===s.beacon.targetId)?.hp===0)return 'signal_stopped';
    return s.beacon.turns===3?'signal_lit':null;
  }
  function bountyOutcome(s){
    if(!s.bounty)return null;
    const runner=s.units.find(u=>u.id===s.bounty.targetId);
    if(runner.hp<=0)return 'bounty_kill';
    if(runner.pos===s.bounty.net)return 'bounty_capture';
    if(runner.pos===s.bounty.exit)return 'bounty_escape';
    return null;
  }
  function chooseAction(s,a) {
    const friends=alive(s).filter(u=>u.side===a.side), enemies=alive(s).filter(u=>u.side!==a.side).sort((l,r)=>l.hp-r.hp);
    const make=(kind,target)=>({kind,target,name:kind==='action_skill'?skillName(a):({action_attack:'攻撃',action_move:'移動',action_defend:'防御',action_item:'回復薬'})[kind]});
    if(s.field&&a.side==='enemy'){
      const role=Field.role(s,a,enemies,paths(s,a,moveReach(a)),legalFor,range,make);
      if(role)return role;
    }
    if(s.beacon?.targetId===a.id)return {kind:'action_prepare_signal',target:null,name:'着火準備'};
    if(s.bounty?.targetId===a.id){
      const [next]=fugitiveRoute(s);
      return next===undefined?make('action_defend',null):make('action_move',next);
    }
    if(a.bridgeHook&&s.defense){
      const anchor=s.defense.anchor,post=anchor+2;
      const guard=enemies.find(u=>u.pos===anchor);
      if(guard&&legalFor(s,a,'action_skill',guard.id))return make('action_skill',guard.id);
      if(a.pos!==post&&paths(s,a,moveReach(a)).has(post))return make('action_move',post);
      return make('action_defend',null);
    }
    if(a.id==='enemy-guard'&&s.defense){
      const goal={pos:s.defense.anchor};
      const steps=[...paths(s,a,moveReach(a)).keys()];
      const blocker=enemies.filter(u=>range(u,goal)<range(a,goal)&&legalFor(s,a,'action_attack',u.id))
        .sort((u,v)=>range(u,goal)-range(v,goal))[0];
      if(blocker)return make('action_attack',blocker.id);
      if(steps.includes(goal.pos))return make('action_move',goal.pos);
      steps.sort((p,q)=>range({pos:p},goal)-range({pos:q},goal));
      if(range({pos:steps[0]},goal)<range(a,goal))return make('action_move',steps[0]);
    }
    if(a.id==='enemy-archer' && s.sluice?.route==='short'){
      const slots=formationSlots(s,'ally');
      const exposed=enemies.filter(u=>u.job!=='job_porter' && !slots.includes(u.pos));
      for(const target of exposed){
        if(activeSkill(a)==='skill_snipe' && legalFor(s,a,'action_skill',target.id))return make('action_skill',target.id);
        if(legalFor(s,a,'action_attack',target.id))return make('action_attack',target.id);
      }
      if(formation(s,'ally') && exposed.length===0)return make('action_defend',null);
    }
    if(a.id==='enemy-guard' && s.sluice?.route==='safe' && !s.sluice.open){
      const lever={pos:s.sluice.lever};
      if(a.pos!==lever.pos){
        const steps=[...paths(s,a,moveReach(a)).keys()].filter(p=>range({pos:p},lever)<range(a,lever));
        steps.sort((l,r)=>range({pos:l},lever)-range({pos:r},lever));
        if(steps.length)return make('action_move',steps[0]);
      }else{
        const target=enemies.find(u=>legalFor(s,a,'action_attack',u.id));
        return target?make('action_attack',target.id):make('action_defend',null);
      }
    }
    const hurt=[...friends].sort((l,r)=>(r.max-r.hp)-(l.max-l.hp));
    if(activeSkill(a)==='skill_heal'){const b=hurt.find(b=>(a.id!==s.reconMedicId||b.id!==a.id)&&b.max-b.hp>=30&&legalFor(s,a,'action_skill',b.id));if(b)return make('action_skill',b.id);}
    if(activeSkill(a)==='skill_cover'){const b=hurt.find(b=>b.id!==a.id&&b.hp<b.max*.65&&legalFor(s,a,'action_skill',b.id));if(b)return make('action_skill',b.id);}
    const endangered=hurt.find(b=>b.hp<b.max*.3&&legalFor(s,a,'action_item',b.id));if(endangered)return make('action_item',endangered.id);
    if(activeSkill(a)==='skill_stamp'){
      const centers=Array.from({length:50},(_,p)=>p).filter(p=>legalFor(s,a,'action_skill',p));
      const count=p=>enemies.filter(b=>stampCells(a,p,s).includes(b.pos)).length;centers.sort((l,r)=>count(r)-count(l));
      if(centers.length&&count(centers[0]))return make('action_skill',centers[0]);
    }
    const skill=enemies.find(b=>legalFor(s,a,'action_skill',b.id));if(skill)return make('action_skill',skill.id);
    const inRange=alive(s).filter(u=>u.side!==a.side&&legalFor(s,a,'action_attack',u.id));
    const attack=inRange.find(u=>u.job==='job_porter')||inRange.sort((l,r)=>l.hp-r.hp)[0];if(attack)return make('action_attack',attack.id);
    const goal=activeSkill(a)==='skill_heal'&&hurt[0]?.hp<hurt[0]?.max*.7?hurt[0]:enemies[0];
    if(goal){const options=[...paths(s,a,2).keys()].filter(p=>p!==a.pos).sort((l,r)=>range({pos:l},goal)-range({pos:r},goal));if(options.length&&range({pos:options[0]},goal)<range(a,goal))return make('action_move',options[0]);}
    return make('action_defend',null);
  }
  function enemyAction(s,a) {
    // A road telegraph is paid once at impact. Stamp already paid on reservation.
    if(s.apVersion&&HardTrial.pending(s,a))AP.spend(s,a,'action_trial_cast');
    if(HardTrial.resolve(s,a,{log,receive,mark:()=>Presentation.mark(s,a,'action_trial_cast',s.hardThreat.cells[0],{activeSkill,skillName})}))return;
    const action=chooseAction(s,a);
    if(s.defense&&action.kind==='action_move'&&paths(s,a,moveReach(a)).get(action.target)?.includes(s.defense.anchor))action.target=s.defense.anchor;
    Presentation.mark(s,a,action.kind==='action_skill'&&activeSkill(a)==='skill_stamp'?'action_cast':action.kind,action.target,{activeSkill,skillName});
    s.recentEnemies.push({name:a.name,action:action.name});
    if(action.kind==='action_prepare_signal'){if(s.apVersion)AP.spend(s,a,action.kind);log(s,'合図役が着火を準備した。');return;}
    if(s.skillCooldownVersion===1&&actionSkillOption(a,action.kind)?.cooldown>0){log(s,`${a.name}の${action.name}は再使用待ち。`);return;}
    if(!legalFor(s,a,action.kind,action.target)){log(s,`${a.name}の${action.name}は対象・経路が無効になり見送り。`);return;}
    if(s.apVersion)AP.spend(s,a,action.kind,activeSkill(a));
    const rush=action.kind==='action_skill'&&activeSkill(a)==='skill_ambush'?ambush(s,a,s.units.find(u=>u.id===action.target)):null;
    if(s.defense&&rush?.path.includes(s.defense.anchor)){
      a.mp-=skillCost(a);a.pos=s.defense.anchor;log(s,a.name+'が奇襲で橋の支柱に侵入した。');return;
    }
    const landing=rush?.destination;
    const cells=action.kind==='action_skill'&&activeSkill(a)==='skill_stamp'?stampCells(a,action.target,s):undefined;
    apply(s,a,action.kind,action.target,landing,cells);
    return action.kind;
  }
  function enemyStep(s,a){
    const kind=enemyAction(s,a);
    // Scripted turns and reserved casts never chain. Recompute on the settled board.
    const repeat=s.apVersion===2;
    if(s.apVersion&&kind&&(repeat||kind==='action_move')&&!AP.terminal(kind,activeSkill(a))&&
       a.hp>0&&a.ap>0&&!check(s)&&s.bounty?.targetId!==a.id&&s.beacon?.targetId!==a.id){
      const next=chooseAction(s,a);
      if((['action_skill','action_attack','action_item'].includes(next.kind)||repeat&&next.kind==='action_move')&&
         legalFor(s,a,next.kind,next.target))return true;
    }
    a.next+=turnCost(a);finishOpportunity(a);
    if(s.apVersion)delete s.apTurn;
    return false;
  }
  const order=(a,b)=>a.next-b.next||b.agi-a.agi||a.tie-b.tie;
  function bridgeBreached(s){return !!s.defense&&alive(s).some(u=>u.side==='enemy'&&u.pos===s.defense.anchor);}
  function moveOptions(s,actor,steps){
    const options={};
    for(const pos of steps){
      const swap=swapTarget(s,actor,pos);
      const mover={...actor,pos};
      if(s.field)delete mover.focus;
      const units=s.units.map(u=>u===actor?mover:u===swap?{...swap,pos:actor.pos}:u);
      const future={...s,units};
      if(s.apVersion){
        future.apTurn=structuredClone(s.apTurn);
        AP.spend(future,mover,'action_move');
      }
      const risk=Field.hazard(future,mover,pos);
      if(risk){mover.pos=risk.to;mover.hp+=(risk.heal||0)-(risk.loss||0);}
      const targets=units.filter(u=>u.side==='enemy').map(u=>attackPreview(future,mover,u)).filter(Boolean)
        .map(hit=>({id:hit.targetId,name:hit.recipientId===hit.targetId?hit.targetName:hit.recipientName+'がかばう',damage:hit.damage,hit:hit.accuracy.percent}));
      const hazard=risk;
      options[pos]={targets,breakthrough:canBreakThrough(future),...(hazard?{hazard}:{})};
    }
    return options;
  }
  // On an unladen journey the original lead porter remains the runner.
  function deliveryPorter(s){
    const porters=s.units.filter(u=>u.side==='ally'&&u.job==='job_porter');
    if(s.cargoOwnerId)return porters.find(u=>u.id===s.cargoOwnerId);
    return porters.find(u=>u.carriesFreight)||porters[0];
  }
  function canBreakThrough(s){
    if(s.freightFailed||s.defense||s.bounty||s.beacon)return false;
    if(s.rescue)return s.rescue.carried&&s.units.some(u=>u.id===s.rescue.carrierId&&u.hp>0&&x(u.pos)===0);
    const porter=deliveryPorter(s);
    if(!porter||porter.hp<=0)return false;
    if(s.sluice&&porter.carriesFreight)return s.sluice.open&&porter.pos===s.sluice.exit;
    if(s.sluice)return s.sluice.open&&alive(s).some(u=>u.side==='ally'&&u.job==='job_porter'&&u.pos===s.sluice.exit);
    return x(porter.pos)===9&&!s.units.some(u=>u.id===s.banditChiefId&&u.hp>0);
  }
  function pickUpRescue(s){
    if(!s.rescue||s.rescue.carried)return;
    const porter=s.units.find(u=>u.side==='ally'&&u.job==='job_porter'&&u.hp>0&&u.pos===s.rescue.pickup);
    if(!porter)return;
    s.rescue.carried=true;
    s.rescue.carrierId=porter.id;
    setCarriedWeight(porter,porter.carriedWeight+s.rescue.burden);
    log(s,'運び屋を担ぎ上げた。搬送Wt＋6。左端へ戻ろう。');
  }
  function checkFreight(s){
    const owner=s.cargoOwnerId&&deliveryPorter(s);
    if(owner&&owner.hp<=0&&!s.freightFailed){
      s.freightFailed=true;
      log(s,owner.name+'が戦闘不能。配送依頼は失敗、戦闘は続行。');
    }
  }
  function check(s){
    if(s.hardThreat?.active&&!alive(s).some(u=>u.id===s.hardThreat.caster)){s.hardThreat.active=false;s.hardThreat.resolved='caster_defeated';}
    pickUpRescue(s);
    if(s.sluice?.open && !s.units.some(unit=>operatesSluiceLever(unit, s.sluice))){
      s.sluice.open=false;
      log(s,'巻上機から手が離れ、水門が閉じた。');
    }
    const porter=s.units.find(u=>u.side==='ally'&&u.job==='job_porter');
    checkFreight(s);
    const bounty=bountyOutcome(s),signal=beaconOutcome(s);
    if(s.rescue?.carried&&s.units.some(u=>u.id===s.rescue.carrierId&&u.hp<=0)){s.failure='porter';s.resultKind='defeat';s.result='救出失敗。搬送中のポーターが倒れた。';}
    else if(bridgeBreached(s)){s.failure='bridge';s.resultKind='defeat';s.result='防衛失敗。敵が支柱を破壊した。';}
    else if(!s.cargoOwnerId&&porter&&porter.startedAlive!==false&&porter.hp<=0){
      s.failure='porter';s.resultKind='defeat';
      if(s.rescue)s.result=`救出失敗。${porter.name}が倒れ、運び屋を連れ帰れなかった。`;
      else s.result=s.defense?`防衛失敗。${porter.name}が倒れた。`:`クエスト失敗。${porter.name}が倒れ、荷物を運べなくなった。`;
    }
    else if(signal){
      s.resultKind=signal;
      if(s.resultKind==='signal_lit')s.failure='signal';
      s.result={rope_cut:'吊り索が切れ、火床が谷へ落ちた。',signal_stopped:'合図役を倒し、避難路を守った。',signal_lit:'狼煙が上がり、避難路を知られた。'}[s.resultKind];
    }
    else if(bounty){
      s.resultKind=bounty;
      s.result={bounty_capture:'捕縛成功。印判屋を生きたまま網にかけた。',bounty_kill:'印判屋を撃破した。',bounty_escape:'印判屋が抜け口から逃げた。'}[s.resultKind];
    }
    else if(s.defense&&alive(s).some(u=>u.side==='ally')&&s.defense.turnsLeft===0){s.resultKind='defense';s.result='防衛成功！ 古橋の支柱が固定された。';}
    else if(canBreakThrough(s)){s.resultKind='breakthrough';s.result=s.rescue?'救出成功！ 運び屋を連れて雪道を脱出した。':s.sluice?'突破成功！ 水門を抜けて荷物を運び出した。':'突破成功！ ポーターが敵陣最奥へ到達。';}
    else if(!s.rescue&&!alive(s).some(u=>u.side==='enemy')){s.resultKind='annihilation';s.result=s.defense?'防衛成功！ 橋を襲った敵を全滅させた。':'勝利！ ミラーマッチを制した。';}
    else if(!alive(s).some(u=>u.side==='ally')){s.failure='wipe';s.resultKind='defeat';s.result='敗北。配置と連携を変えて再挑戦しよう。';}
    if(s.result){
      if(s.hardThreat?.poisonFog && !s.failure && ['breakthrough','annihilation'].includes(s.resultKind))
        s.result='勝利！ 毒霧の街道を抜けた。';
      if(s.hardThreat)s.hardThreat.active=false;
      for(const u of s.units){if(u.covers)u.covers=[];delete u.skillCooldowns;delete u.pendingStamp;}
      if(!s.failure&&['breakthrough','annihilation','defense'].includes(s.resultKind)&&!s.victoryEffectsApplied&&s.units.some(u=>hasEffect(u,'skill_victory_breath'))){
        s.victoryEffectsApplied=true;
        for(const u of alive(s).filter(u=>u.side==='ally'&&hasEffect(u,'skill_victory_breath'))){const amount=Math.min(2,u.maxMp-u.mp);u.mp+=amount;emit(s,u,'skill_victory_breath',{amount});log(s,`${u.name}の一息：MP＋${amount}`);}
      }
    }
    return !!s.result;
  }
  // Only the loaded snow courier on an ordinary, unobstructed row. A swap
  // or detour is a player decision, even if another exit is reachable.
  function safeEscortWait(s,a){
    const r=s.rescue;
    if(r?.carried!==true||r.pickup!==27||r.burden!==6||s.deploying||s.result||s.failure||
       s.field||s.hardThreat||s.defense||s.bounty||s.beacon||s.sluice||s.accuracyTrial||
       a.side!=='ally'||a.job==='job_porter')return false;
    const party=alive(s);
    if(party.some(u=>u.side!=='ally'||u.roadPoison||u.fogPoison||u.skipNextTurn||u.pendingStamp||
       !canEnter(u,u.pos)||!Number.isFinite(u.next)||!Number.isFinite(u.agi)||u.agi<=0))return false;
    const porters=party.filter(u=>u.job==='job_porter');
    const p=porters[0];
    if(porters.length!==1||p.id!==r.carrierId||x(p.pos)===0)return false;
    const distance=x(p.pos);
    return paths(s,p,distance).has(p.pos-distance)&&legal(s,'action_defend',null);
  }
  function defend(s,a){
    a.guard=true;
    log(s,`${a.name}は防御。`);
  }
  function advance(s){
    let waits=0;
    while(!s.result&&!check(s)){
      const a=alive(s).sort(order)[0];a.guard=false;a.cover=null;if(a.covers)a.covers=[];a.boost=false;s.actor=a.id;
      if(a.roadPoison){
        const loss=Math.min(a.hp,Math.max(1,Math.floor(a.max/10)));a.hp-=loss;
        log(s,a.name+'：毒でHP−'+loss);if(!a.hp)continue;
      }
      if(a.id===s.beacon?.targetId){
        s.beacon.turns++;
        if(s.beacon.turns===3){check(s);break;}
      }
      if(s.apVersion)AP.begin(s,a);
      if(a.skipNextTurn){
        if(a.pendingStamp){delete a.pendingStamp;log(s,`${a.name}のスタンプの構えは足払いで中断された。`);}
        Presentation.mark(s,a,'action_skip',null,{activeSkill,skillName});
        delete a.skipNextTurn;a.next+=turnCost(a);finishOpportunity(a);
        log(s,`${a.name}：足払いで手番をスキップ。`);
        continue;
      }
      if(a.pendingStamp){
        const reserved=a.pendingStamp;delete a.pendingStamp;
        const option=activeSkillOptions(a).find(option=>option.key===reserved.key&&option.id==='skill_stamp');
        if(option){a.selectedSkill=option.id;a.selectedSkillKey=option.key;apply(s,a, 'action_skill',reserved.center,undefined,reserved.cells,Math.random,true);}
        else log(s,`${a.name}のスタンプは使用条件を満たさないため中止。`);
        a.next+=turnCost(a);finishOpportunity(a);s.actions++;continue;
      }
      // Bound a single input even for anomalous legacy CT values.
      if(waits<64&&safeEscortWait(s,a)){
        waits++;
        resolveAction(s,a,'action_defend',null,Math.random,true);
        continue;
      }
      if(a.side==='ally'||Presentation.isStepping(s))return;
      while(enemyStep(s,a)){/* Each continuation spends positive AP. */}
      if(s.result||check(s))break;
    }
    if(s.apVersion)delete s.apTurn;
    s.actor=null;
  }
  function stepEnemy(s){
    const a=s.units.find(u=>u.id===s.actor);
    if(!a||a.side!=='enemy'||s.result)return false;
    if(!enemyStep(s,a))advance(s);
    return true;}
  function create(options={}){
    const units=[];
    for(const side of ['ally','enemy']){
      const ids=options[side]||defaultIds,used=new Set();
      const members=ids.map(id=>({...memberTemplate(id)}));
      for(const t of members){if(!used.has(t.pos)){used.add(t.pos);}else t.pos=null;}
      for(const t of members){if(t.pos===null){t.pos=(t.job==='job_porter'?[32,12,2,42]:[24,13,33,4,14,34]).find(p=>!used.has(p));used.add(t.pos);}}
      if(side==='ally'&&options.formation==='flank'){const scout=members.find(t=>t.job==='job_scout');if(scout)scout.pos=14;}
      members.forEach((t,index)=>{
        const roleIndex=templates.findIndex(p=>t.id==='warrior'?p.id===t.id:p.job===t.job),old=side==='ally'?options.previous?.find(p=>p.id===t.id):null;
        const maxMp=old?.maxMp??t.mp+(side==='ally'?(options.bonusMp||0):0);
        // AB-261220-02 (36,000-trial sim): cap starting enemy-mage MP at 3 while keeping maxMp=template.mp
        // (100% compatible with campaign.js save validator & existing saves; ally mages stay at MP 8).
        const startMp=old?.mp??(side==='enemy'&&t.job==='job_mage'?Math.min(maxMp,3):maxMp);
        if(side==='enemy'){
          const pool=appearances.candidates(t,index===options.strongEnemy?'strong':'normal');
          if(pool.length){
            const pick=options.appearanceRolls ? Math.floor(options.appearanceRolls[index]*pool.length) : index%pool.length;
            appearances.assign(t,pool[pick]);
          }
        }
        units.push({...t,id:side==='ally'?t.id:'enemy-'+t.id,side,name:side==='ally'?t.name:'敵'+t.role+(options.enemy?' '+(index+1):''),pos:side==='ally'?t.pos:y(t.pos)*10+9-x(t.pos),hp:old?.hp??t.max,mp:startMp,maxMp,def:0,...(options.skillStage!==undefined?{skillStage:options.skillStage}:{}),next:100/t.agi,guard:false,cover:null,tie:roleIndex*4+(side===(roleIndex%2?'ally':'enemy')?0:1)+index*.01});
      });
    }
    const s={...(options.formationVersion?{formationVersion:options.formationVersion,formationKind:options.formation||'convoy',...(options.formationBasis?{formationBasis:options.formationBasis}:{})}:{}),units,actor:null,result:null,potions:{ally:options.potions??3,enemy:options.enemyPotions??3},log:[options.ally?'荷物を守り、街道を切り抜けよう。':'4対4ミラーマッチ。ポーターの突破を目指そう。'],actions:0,recentEnemies:[]};
    const trial=options.apTrial??(typeof process!=='undefined'?process.env.NATIVE5525_AP_TRIAL:null);
    if([true,1,2,'1','2'].includes(trial))AP.init(s,Number(trial));
    if(options.ethers!==undefined)s.ethers=options.ethers;
    if(options.deployment){s.deploying=true;return s;}
    advance(s);
    return s;
  }
  function deploy(s,id,pos){
    const a=alive(s).find(u=>u.id===id&&u.side==='ally');
    if(!s.deploying||!a||!Number.isInteger(pos)||pos<0||pos>=50||(boardOf(pos)==='enemy'&&(s.beacon||!a.canDeployEnemySide)))return false;
    const b=alive(s).find(u=>u.pos===pos&&u.id!==id);
    if(b&&(b.side!=='ally'||boardOf(a.pos)==='enemy'&&!b.canDeployEnemySide))return false;
    if(b)b.pos=a.pos;a.pos=pos;return true;
  }
  function begin(s){
    if(!s.deploying)return false;
    const units=alive(s);
    if(new Set(units.map(u=>u.pos)).size!==units.length||units.some(u=>!Number.isInteger(u.pos)||u.pos<0||u.pos>=50||(u.side==='enemy'&&boardOf(u.pos)==='ally')||(u.side==='ally'&&boardOf(u.pos)==='enemy'&&!u.canDeployEnemySide)))return false;
    if(s.roadCaster){
      const caster=alive(s).find(u=>u.id===s.roadCaster),allies=alive(s).filter(u=>u.side==='ally');
      const focus=allies.find(u=>u.job==='job_porter')||allies[0];
      if(caster&&focus){
        const cells=s.bankVolley??[focus.pos,...[focus.pos-10,focus.pos+10].filter(p=>p>=0&&p<50)];
        s.hardThreat={campaign:true,active:true,caster:caster.id,cells,interrupts:0,delayUsed:false,resolved:null};
        caster.next=Math.max(caster.next,Math.min(...allies.map(u=>u.next))+turnCost(caster));
        log(s,caster.name+'が毒の詠唱を開始。斜線のマスに着弾する。');
      }
    }
    s.deploying=false;advance(s);return true;
  }
  function canFollowToGate(s,porter) {
    return porter.hp>0 && !porter.skipNextTurn && !porter.pendingStamp &&
      paths(s,porter,moveReach(porter)).has(s.sluice.exit);
  }
  function orderDelta(s,kind){
    if(!s.field||!Object.hasOwn(orders,kind)||!legal(s,kind,null))return [];
    const after=structuredClone(s);applyOrder(after,kind);
    const before=alive(s).sort(order),next=alive(after).sort(order);
    return before.map((u,i)=>({id:u.id,name:u.name,delta:i-next.findIndex(t=>t.id===u.id)})).filter(row=>row.delta);
  }
  function act(s,kind,target,random=Math.random,endTurn=false){
    if(!legal(s,kind,target))return false;
    if(s.apVersion&&!s.units.some(u=>u.id===s.actor&&u.side==='ally'))return false;
    const a=s.units.find(u=>u.id===s.actor);
    Field.clear(s);
    const snapshot=s.field&&kind==='action_move'&&!Field.hazard(s,a,target)&&!swapTarget(s,a,target)&&
      !s.units.some(u=>u.pendingStamp||u.skipNextTurn||u.roadPoison)?structuredClone(s):null;
    if(Object.hasOwn(orders,kind)){
      applyOrder(s,kind);
      return true;
    }
    const continues=resolveAction(s,a,kind,target,random,false,endTurn);
    if(!continues)advance(s);
    Field.remember(s,snapshot);
    return true;
  }
  function resolveAction(s,a,kind,target,random,automaticWait=false,endTurn=false){
    // The opening move still gives the enemy a chance to block the porter.
    // Once the gate is held, clearing a previously unavailable route earns the relay.
    const waiting=s.sluice?.open && !s.sluice.relayUsed && a.job!=='job_porter'
      ? alive(s).filter(u=>u.side==='ally' && u.job==='job_porter' && !canFollowToGate(s,u)) : [];
    s.recentEnemies=[];
    if(s.accuracyTrial)s.accuracyTrial.last=[];
    const jump=kind==='action_skill'&&activeSkill(a)==='skill_ambush'?ambush(s,a,s.units.find(u=>u.id===target)):null;
    const skill=activeSkill(a);
    const canAct=!!s.apTurn?.used.length||HardTrial.tickPoison(s,a,{log,mark:()=>Presentation.mark(s,a,'action_trial_poison_tick',null,{activeSkill,skillName})});
    if(canAct){
      // Keep CT, status expiry, gauge, log and action count identical. No
      // additional presentation frames between the input and its settlement.
      if(s.apVersion)AP.spend(s,a,kind,skill);
      if(kind==='action_end_turn'){
        Presentation.mark(s,a,kind,null);
        log(s,a.name+'は手番終了。残りAP '+a.ap+'を温存。');
      }
      else if(automaticWait)defend(s,a);
      else if(HardTrial.isResponse(kind))HardTrial.apply(s,kind,log);
      else apply(s,a,kind,target,jump?.destination,undefined,random);
      if(s.apLineCharge&&kind==='action_skill'&&skill==='skill_defense_line')
        log(s,a.name+'：防衛線で次の手番のAP回復＋1（上限まで）。');
    }
    if(kind!=='action_end_turn')Field.focus(s,a,kind,target,activeSkill(a));
    pickUpRescue(s);
    const relay=()=>{
      if(waiting.length&&!s.result){
        const runner=s.sluice.open&&waiting.find(u=>canFollowToGate(s,u));
        if(runner){
          runner.next=Math.min(...alive(s).map(u=>u.next))*(1-Number.EPSILON);
          s.sluice.relayUsed=true;
          log(s,`舟守の合図！ 道が空き、${runner.name}の手番が繰り上がった。`);
          return true;
        }
      }
      return false;
    };
    if(s.apVersion){
      if(!endTurn&&canAct&&a.hp>0&&a.ap>0&&!AP.terminal(kind,skill)&&!check(s)&&!relay())return true;
      delete s.apTurn;
    }
    if(s.defense&&a.job==='job_porter')s.defense.turnsLeft--;
    a.next+=turnCost(a);finishOpportunity(a);
    if(s.commandGauge>=0)s.commandGauge=Math.min(3,s.commandGauge+1);
    s.actions++;
    if(waiting.length&&!s.result&&!s.sluice.relayUsed&&!check(s))relay();
  }
  function deploymentHoverSummary(s,allyId,cell){
    const u=alive(s).find(unit=>unit.id===allyId&&unit.side==='ally');
    if(!u||!Number.isInteger(cell)||cell<0||cell>=50)return null;
    const hypothetical=JSON.parse(JSON.stringify(s));
    const moved=hypothetical.units.find(unit=>unit.id===allyId);
    const occupant=hypothetical.units.find(unit=>unit.hp>0&&unit.pos===cell&&unit.id!==allyId);
    if(occupant&&occupant.side==='ally')occupant.pos=moved.pos;
    moved.pos=cell;
    const turns=queue(hypothetical,128);
    const turnIdx=turns.findIndex(t=>t.id===allyId&&!t.skip);
    const enemyIdx=turns.findIndex(t=>t.side==='enemy');
    const enemies=alive(hypothetical).filter(e=>e.side==='enemy');
    const attackers=enemies.filter(e=>range(e,{pos:cell})<=attackReach(e,'action_attack')).map(e=>e.id);
    const reach=moveReach(moved,hypothetical)+attackReach(moved,'action_attack');
    const reachableEnemies=moved.job==='job_porter'?[]:enemies.filter(e=>range(moved,e)<=reach).map(e=>e.id);
    return {allyId,cell,turnRank:turnIdx>=0?turnIdx+1:null,enemyFirstRank:enemyIdx>=0?enemyIdx+1:null,inEnemyRange:attackers.length>0,isBlindSpot:attackers.length===0,attackers,reachableEnemies};
  }
  function escapePreview(s,actor,projection){
    const t=s.hardThreat;
    if(!t?.active||!t.campaign||!actor||actor.hp<=0)return null;
    const turns=projection??queue(s,128);
    const actorIdx=turns.findIndex(row=>row.id===actor.id&&!row.skip);
    const castIdx=turns.findIndex(row=>row.queuedAttack);
    const actorBeforeCast=actorIdx>=0&&(castIdx<0||actorIdx<castIdx);
    const threatSet=new Set(t.cells);
    const reach=paths(s,actor,moveReach(actor,s));
    const safeCells=actorBeforeCast?[...reach.keys()].filter(pos=>pos!==actor.pos&&!threatSet.has(pos)&&pos!==s.field?.trap&&
      legalFor(s,actor,'action_move',pos)):[];
    const caster=alive(s).find(u=>u.id===t.caster);
    const cancelCandidates=[];
    if(actorBeforeCast&&caster){
      const offer=kind=>{
        if(legalFor(s,actor,kind,caster.id))cancelCandidates.push({kind,targetId:caster.id});
      };
      offer('action_stun_grenade');
      if(s.field){
        offer('action_caltrops');
        const skill=activeSkill(actor);
        if(skill==='skill_brace'||(skill==='skill_knockback'&&pushImpact(s,actor,caster).interruptsCast)||
           (skill==='skill_grapple'&&freeCell(s,grappleCell(actor,caster))&&
            !(actor.bridgeHook&&hasEffect(caster,'skill_hook_resist'))))offer('action_skill');
      }
    }
    return {inThreatCells:threatSet.has(actor.pos),actorRank:actorIdx>=0?actorIdx+1:null,castRank:castIdx>=0?castIdx+1:null,actorBeforeCast,safeCells,canEscape:actorBeforeCast&&safeCells.length>0,canCancel:cancelCandidates.length>0,cancelCandidates};
  }
  function queue(s,limit=10){const copies=alive(s).map(u=>({...u})),result=[];for(let i=0;i<limit&&copies.length;i++){copies.sort(order);result.push({id:copies[0].id,name:copies[0].name,side:copies[0].side,...(copies[0].skipNextTurn?{skip:true}:HardTrial.pending(s,copies[0])&&!result.some(entry=>entry.queuedAttack)?{queuedAttack:s.field||s.hardThreat?.campaign?i+1:1}:{})});delete copies[0].skipNextTurn;copies[0].next+=turnCost(copies[0]);if(copies[0].slowTurns)copies[0].slowTurns--;}return result;}
  return {deliveryPorter,deploymentHoverSummary,escapePreview,orderDelta,pushCell,pushImpact,moveOptions,attackAccuracy,tacticalPreview,orders,poisonFogPreview:(s,a)=>a&&!s.apTurn?.used.length?HardTrial.poisonPreview(s,a):null,hardThreatPreview:(s,kind)=>HardTrial.preview(s,kind,order,damageResult),beaconOutcome,fugitiveRoute,bountyOutcome,standardDefense,memberTemplate,bridgeBreached,canBreakThrough,setCarriedWeight,operatesSluiceLever,returnSkillOptions,returnSkillOption,selectReturnSkill,activeSkillOptions,selectedSkillOption,itemSkillOption,sweepCells,sweepChance,sweepTargets,vaultCell,itemUseLevel,itemInRange,grappleCell,skillLevel,skillInfo,effectCount,percentageIncrease,stepEnemy,damagePreview,effectPreview,reachFilteredPower,attackPreview,activeSkills,selectSkill,equipmentSkills,hasEffect,moveReach,skillCost,skillTargets,crossCells,retreatCell,MAX_LOG_LINES,trimLog,legacyRoster,recruitRoster,roster,create,deploy,begin,act,legal,legalFor,formation,formationStatus,boosted,swapTarget,slots,formationSlots,queue,range,screen,cell,boardOf,activeSkill,skillName,attackReach,stampCells,inRange,paths,ambush,receive,chooseAction};
})();
if(typeof module!=='undefined')module.exports=Battle;
