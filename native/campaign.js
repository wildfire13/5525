'use strict';
// Replayable native prototype adapter. The frozen Journey/Battle defaults are
// still usable independently. Every number, road, offer and shop item below is
// a PROVISIONAL playtest choice, not a newly settled design decision.
const East = require("./east-contracts.cjs");
const Field=require('./road-field.cjs');
const B = require('./campaign-battle.js');
const appearances = require('./enemy-appearance.cjs');
const J = require('./journey.js');
const E = require('./equipment-skills.js');
const S = require('./equipment-slots.js');
const I = require('./character-inventory.js');
const Context = require('./packing-context.cjs');
const Cargo = require('./quest-cargo.js');
const Clock = require('./party-clock.cjs');
const Workshop = require('./workshop.cjs');
const CycleStory = require('./cycle-story.cjs');
const openingGuidance=require('./opening-guidance.cjs');
const Balance=require('./balance-policy.cjs');
const Encounters=require('./road-encounters.cjs');
const {createHash,randomUUID} = require('node:crypto');
const {isDeepStrictEqual} = require('node:util');
const Campaign = (() => {
  const INN_PRICE = 30; // Whole active party, provisional playtest price.
  const VERSION = 3, MAX_SAVE_BYTES = 1024 * 1024;
  const clone = value => JSON.parse(JSON.stringify(value));
  const inventoryEpochs=new WeakMap();
  function inventoryEpoch(s){if(!inventoryEpochs.has(s))inventoryEpochs.set(s,{id:randomUUID(),revision:0});return inventoryEpochs.get(s);}
  function invalidateInventory(s){inventoryEpoch(s).revision++;}
  const locations = [
    {id:'astaris',name:'アスタリス',kind:'city',facilities:['board','guild','inn']},
    {id:'east',name:'イース',kind:'village',facilities:['board','weapon']},
    {id:'west',name:'ウエス',kind:'village',facilities:['board','armor']},
    {id:'south',name:'サウス',kind:'village',facilities:['board','items']},
    {id:'north',name:'ノース',kind:'village',facilities:['board','accessory']},
  ];
  const outpost={id:'bridge_outpost',name:'対岸の工兵詰所',kind:'outpost',facilities:['supply','board']};
  const relay={id:'relay_post',name:'北西の峠中継所',kind:'outpost',facilities:['warehouse','firstAid','board']};
  const waymarks={id:'relay-waymarks',from:relay.id,to:relay.id,name:'嵐前の道標点検',client:'峠の道守',reward:80,xp:30,
    text:'「嵐の前に、倒れた道標を立て直したい。足をくじいたが、薬があれば近道を案内できる。薬を温存するなら、麓から尾根まで一本ずつ見てきてくれ」'};
  const waymarkMethods={guide:{label:'道守と近道',hours:1},walk:{label:'尾根を巡回',hours:4}};
  const manifest={id:'west-relay-manifest',from:'west',to:'west',name:'当日便の荷札合わせ',client:'ウエスの荷受係',hours:1,reward:25,xp:0,
    text:'峠の道守から点検票が届いた。荷札と照らし合わせて、どの道標の下に荷を置けばいいか確かめてほしい。'};
  const courierHour=10;
  const courierDeparture=s=>s.worldTime-s.worldTime%24+courierHour;
  const manifestAvailable=s=>s.phase==='town'&&s.location==='west'&&!s.activeQuest&&Number.isSafeInteger(s.relayManifestAt)&&s.worldTime>=s.relayManifestAt&&!s.relayManifestChecked;
  const relayLegHours=costs=>costs.short*2;
  const relayTowns=['west','north'];
  const parcels={id:'relay-parcels',from:relay.id,to:'north',name:'峠の染料便',client:'峠の荷受係',
    cargo:'染料箱と注文札',weight:9,deadline:24,reward:200,xp:60,rewardRevision:1,rewardType:'money',
    text:'峠道で二町へ。ノースの注文札（Wt1）を先に届ければ、工房が早く染め始められる。ウエスの染料箱（Wt8）を先に降ろせば帰りは軽い。二件目で精算。'};
  const parcelBoxFirstReward=160;
  const parcelQuest=q=>q?.id===parcels.id;
  function parcelStops(q){return q.firstStop?[q.to]:relayTowns;}
  const materials = {
    wood:{name:'木製',metal:false},iron:{name:'鉄製',metal:true},
    silver:{name:'銀製',metal:true},cloth:{name:'布製',metal:false},leather:{name:'革製',metal:false},
    glass:{name:'ガラス',metal:false},steel:{name:'鋼',metal:true},
  };
  // Legacy IDs retained; weapon/armor storage keys now mean right hand/upper body.
  const gear = require('./master-data.cjs').getMaster().gear;
  const {items}=I;
  const bandage={id:'bandage',name:'包帯',weight:1};
  const Emma=require('./emma-workshop.cjs');
  const Silver=require('./silver-delivery.cjs');
  const northSilver={id:'north-silver',name:'北の銀',weight:2,price:60,kind:'material'};
  const carriedItems=[...items,bandage,northSilver];
  const SILVER_TARGETS=['bow-silver-2','staff-silver-1','armor-silver-1'];
  const CREDIT_TOWNS=['astaris','east','north'];
  function townCreditOf(s,townId){return s.townCredit?.[townId]??0;}
  function addTownCredit(s,townId,delta=1){
    if(!CREDIT_TOWNS.includes(townId)||!Number.isSafeInteger(delta)||delta<=0)return false;
    s.townCredit??={astaris:0,east:0,north:0};
    s.townCredit[townId]=Math.min(1000,(s.townCredit[townId]||0)+delta);
    return true;
  }
  function northSilverLimit(s){return townCreditOf(s,'north')>=2?2:1;}
  // Base shop gear never requires town credit. Only optional material bulk cap scales.
  function buyNorthSilver(s,ownerId,count=1){
    if(s.phase!=='town'||s.location!=='north'||!s.selected.includes(ownerId)||!I.quantity(count))return false;
    if(count>northSilverLimit(s))return false;
    const cost=northSilver.price*count;
    if(s.gold<cost||!I.canReceive(s.characters[ownerId].inventory,northSilver.id,count,inventoryCapacity(s,ownerId)))return false;
    return commitInventory(s,draft=>{
      const bag=I.add(draft.characters[ownerId].inventory,northSilver.id,count);if(!bag)return false;
      draft.characters[ownerId].inventory=bag;draft.gold-=cost;
      note(draft,`${displayName(draft,ownerId)}が北の銀を${count}個、${cost}Gで購入。`);return true;
    });
  }
  function shopTownForGear(gearDef){
    if(!gearDef)return null;
    if(['weapon','leftHand'].includes(gearDef.slot))return 'east';
    if(['armor','head','lowerBody','feet'].includes(gearDef.slot))return 'west';
    if(['accessory1','accessory2'].includes(gearDef.slot))return 'north';
    return null;
  }
  function isGearShopPurchasable(gearDef){
    return !!gearDef&&!outpostStock.includes(gearDef.id)&&!gearDef.starterOnly&&gearDef.purchasable!==false&&gearDef.type!=='fist'&&gearDef.type!=='empty'&&!!shopTownForGear(gearDef);
  }
  function northSilverOffer(s){
    const silverOwned=Object.values(s.characters||{}).reduce((n,c)=>n+I.count(c?.inventory,northSilver.id),0)+I.count(s.warehouse,northSilver.id);
    const limit=northSilverLimit(s);
    const canCarry=s.selected.some(id=>I.canReceive(s.characters[id]?.inventory,northSilver.id,1,inventoryCapacity(s,id)));
    return {
      id:northSilver.id,name:northSilver.name,weight:northSilver.weight,price:northSilver.price,kind:'material',
      credit:townCreditOf(s,'north'),limit,owned:silverOwned,gold:s.gold,
      canBuy:s.phase==='town'&&s.location==='north'&&s.gold>=northSilver.price&&canCarry,
    };
  }
  function memberPresenceOf(s,id){
    if(s.selected?.includes(id)){
      const p1=s.dispatch?.parties?.[0];
      const orderMoving=!!(p1?.order&&p1.order.kind==='move');
      const journeyMoving=['road','deployment','battle','camp','arrival'].includes(s.phase);
      const moving=orderMoving||journeyMoving;
      const destination=orderMoving?p1.order.to:(journeyMoving?(s.journey?.destination||null):null);
      const remainingHours=orderMoving?Math.max(0,p1.order.duration-p1.order.done):null;
      return {town:s.location,moving,destination,remainingHours,partyId:p1?.id||'party-1',isReserve:false};
    }
    const p=s.dispatch?.parties?.slice(1).find(row=>row.selected?.includes(id));
    if(p){
      const moving=!!(p.order&&p.order.kind==='move');
      const remainingHours=moving?Math.max(0,p.order.duration-p.order.done):null;
      return {town:p.location,moving,destination:moving?p.order.to:null,remainingHours,partyId:p.id,isReserve:false};
    }
    return {town:'astaris',moving:false,destination:null,remainingHours:null,partyId:null,isReserve:true};
  }
  function memberTownOf(s,id){return memberPresenceOf(s,id).town;}
  // Pure read-only 3-option comparison for Gate 3A (X20): ALL 3 options evaluate the EXACT SAME finished item.
  function logisticsComparison(s,targetOrOpts='armor-silver-1'){
    const opts=typeof targetOrOpts==='string'?{targetItemId:targetOrOpts}:(targetOrOpts&&typeof targetOrOpts==='object'?targetOrOpts:{});
    const reqId=opts.targetItemId||opts.targetGearId||'armor-silver-1';
    const gearDef=getGear(SILVER_TARGETS.includes(reqId)?reqId:'armor-silver-1');
    const workshopTown='astaris';
    const targetId=typeof opts.targetId==='string'&&Object.hasOwn(s.characters,opts.targetId)?opts.targetId:null;
    const targetPresence=targetId?memberPresenceOf(s,targetId):null;
    const p1=s.dispatch?.parties?.[0];
    const p1Moving=!!(p1?.order&&p1.order.kind==='move')||['road','deployment','battle','camp','arrival'].includes(s.phase);
    const p1Remaining=p1?.order?.kind==='move'?Math.max(0,p1.order.duration-p1.order.done):null;
    const referenceTown=targetPresence?targetPresence.town:s.location;
    const referenceMoving=targetPresence?targetPresence.moving:p1Moving;
    const targetElig=targetId?eligibility(s,targetId,gearDef.id):opts.targetId?{ok:false,reason:'対象不明'}:{ok:true,reason:null};
    const target=targetId?s.characters[targetId]:null;
    const own=target&&(I.count(target.inventory,gearDef.id)>0||Object.values(equipment(target)).includes(gearDef.id));
    const targetCanReceive=target?!!(target.hp>0&&!target.buried&&I.canReceive(target.inventory,gearDef.id,1,inventoryCapacity(s,targetId))):opts.targetId?false:null;
    const targetReceiveReason=targetCanReceive?null:!target?'対象未選択':target.hp<=0||target.buried?'行動不能':'所持枠不足';
    const before=target?carriedWeight(s,targetId).total:null;
    const targetWeight=target?{before,after:before===null?null:before+(gearDef.weight??1),limit:stats(target).str}:null;
    const targetEligible=opts.targetId?!!targetElig.ok:null;
    const targetEligibilityReason=targetEligible===false?targetElig.reason:null;
    const targetSelected=!!targetId;
    const targetInParty=targetSelected&&s.selected.includes(targetId);
    // Count north-silver separately: ONLY stationary Astaris (workshopTown) warehouse & members count as usableSilver.
    const warehouseSilver=I.count(s.warehouse,northSilver.id);
    let usableSilver=warehouseSilver,remoteSilver=0,movingSilver=0;
    const silverHolders=[];
    if(warehouseSilver>0){
      silverHolders.push({ownerId:'warehouse',name:'倉庫',town:workshopTown,moving:false,destination:null,remainingHours:null,usableAtWorkshop:true,count:warehouseSilver});
    }
    for(const [id,c] of Object.entries(s.characters||{})){
      if(!c||(c.hp??0)<=0||c.buried||s.buriedRecruitIds?.includes(id))continue;
      const n=I.count(c.inventory,northSilver.id);
      if(n<=0)continue;
      const pr=memberPresenceOf(s,id);
      const usableAtWorkshop=!pr.moving&&pr.town===workshopTown;
      if(usableAtWorkshop)usableSilver+=n;
      else if(pr.moving)movingSilver+=n;
      else remoteSilver+=n;
      silverHolders.push({ownerId:id,name:displayName(s,id),town:pr.town,moving:pr.moving,destination:pr.destination,remainingHours:pr.remainingHours,partyId:pr.partyId,isReserve:pr.isReserve,usableAtWorkshop,count:n});
    }
    const remoteOrMovingSilver=remoteSilver+movingSilver;
    const silverOwned=usableSilver+remoteOrMovingSilver;
    const holders=[],localHolders=[],remoteHolders=[],movingHolders=[];
    let gearOwned=0,localCount=0,remoteCount=0,movingCount=0;
    const pushHolder=entry=>{
      gearOwned+=entry.count;
      holders.push(entry);
      if(entry.moving){movingCount+=entry.count;movingHolders.push(entry);}
      else if(entry.sameTown&&!referenceMoving){localCount+=entry.count;localHolders.push(entry);}
      else{remoteCount+=entry.count;remoteHolders.push(entry);}
    };
    const whCount=I.count(s.warehouse,gearDef.id);
    if(whCount>0){
      const sameTown=workshopTown===referenceTown;
      pushHolder({ownerId:'warehouse',name:'倉庫',equipped:false,town:workshopTown,moving:false,destination:null,remainingHours:null,sameTown,usableNow:sameTown&&!referenceMoving&&targetEligible!==false,count:whCount});
    }
    for(const [id,c] of Object.entries(s.characters||{})){
      if(!c||(c.hp??0)<=0||c.buried||s.buriedRecruitIds?.includes(id))continue;
      const pr=memberPresenceOf(s,id);
      const sameTown=!pr.moving&&pr.town===referenceTown;
      const usableNow=sameTown&&!referenceMoving&&targetEligible!==false;
      const bagCount=I.count(c.inventory,gearDef.id);
      if(bagCount>0){
        pushHolder({ownerId:id,name:displayName(s,id),equipped:false,town:pr.town,moving:pr.moving,destination:pr.destination,remainingHours:pr.remainingHours,partyId:pr.partyId,isReserve:pr.isReserve,sameTown,usableNow,count:bagCount});
      }
      const eq=equipment(c);
      for(const [slot,eqId] of Object.entries(eq)){
        if(eqId===gearDef.id){
          pushHolder({ownerId:id,name:displayName(s,id),equipped:true,slot,town:pr.town,moving:pr.moving,destination:pr.destination,remainingHours:pr.remainingHours,partyId:pr.partyId,isReserve:pr.isReserve,sameTown,usableNow,count:1});
        }
      }
    }
    const northCredit=townCreditOf(s,'north');
    const costs=routeCosts(s);
    const tripHours=shortestTripHours(costs);
    const escorted=t=>t.selected.some(id=>template(id)?.job!=='job_porter'&&s.characters[id]?.hp>0);
    const hasEscort=escorted(s);
    const hasPorterAlive=s.selected.some(id=>template(id)?.job==='job_porter'&&s.characters[id]?.hp>0);
    const movingMaxHours=movingHolders.reduce((m,h)=>Math.max(m,Number.isFinite(h.remainingHours)?h.remainingHours:0),referenceMoving&&Number.isFinite(p1Remaining)?p1Remaining:0);
    const canHandOver=localCount>0&&!referenceMoving&&(!!own||targetCanReceive!==false);
    const handDownAvailable=canHandOver&&targetEligible!==false;
    const handDownHours=handDownAvailable?0
      :(targetEligible===false&&localCount>0&&!referenceMoving)?0
      :referenceMoving?(movingMaxHours||tripHours)
      :(movingHolders.length>0&&remoteHolders.length>0)?Math.max(tripHours,movingMaxHours||0)
      :movingHolders.length>0?(movingMaxHours||tripHours)
      :remoteHolders.length>0?tripHours
      :0;
    const handDownRisk=handDownAvailable?'なし'
      :targetCanReceive===false?targetReceiveReason
      :targetEligible===false?'不可（装備条件未達）'
      :referenceMoving?'移動中（到着後に引渡し可）'
      :(movingHolders.length>0&&remoteHolders.length>0)?'別町・移動中（回収・到着待ち）'
      :movingHolders.length>0?'移動中（到着後に引渡し可）'
      :remoteHolders.length>0?(hasEscort?'低〜中（別町から回収要）':'高（別町・護衛不足）')
      :'なし（完成品なし）';
    const shopTown=shopTownForGear(gearDef);
    const shopTownLabel=shopTown?(getPlace(shopTown)?.name||shopTown):null;
    const shopAvailable=isGearShopPurchasable(gearDef);
    const directBuyHours=s.location===shopTown?0:tripHours;
    const craftAssistantId=opts.assistantId||Object.keys(s.characters||{}).find(id=>!s.selected?.includes(id)&&!(s.dispatch?.parties?.some(p=>p.selected?.includes(id)))&&bondParticipant(s,id))||s.selected?.[0]||null;
    const craftPreview=Workshop.previewCraft(s,{recipeId:'armor-silver-1',assistantId:craftAssistantId,gearCatalog:gear,statsOf:c=>stats(c),targetId,eligible:(st,id,itemId)=>eligibility(st,id,itemId).ok});
    const craftCost=craftPreview.ok?craftPreview.cost:90;
    const craftHours=craftPreview.ok?craftPreview.duration:8;
    const materialNeeded=Math.max(0,1-usableSilver);
    const common={escortMissing:!hasEscort,deadlineMargin:null,targetItemId:gearDef.id,targetName:targetId?displayName(s,targetId):null,targetId,targetSelected,targetInParty,targetEligible,targetEligibilityReason,
      targetCanReceive,targetReceiveReason,targetWeight,assistantId:craftAssistantId};
    // Short roads, unchanged roster, no discretionary stops, purchases or fights.
    // Project the load separately on each leg (crate out, silver back).
    const leg=t=>shortestTripHours(routeCosts(t));
    const porterId=s.selected.find(id=>template(id)?.job==='job_porter'&&s.characters[id]?.hp>0);
    const activeTeam=s.dispatch?.parties?.slice(1).find(p=>Silver.isSilver(p.activeQuest));
    const current=Silver.isSilver(s.activeQuest)?s.activeQuest:activeTeam?.activeQuest;
    const team=Silver.isSilver(s.activeQuest)?null:activeTeam;
    const base=team?partyContext(s,team):s;
    const offer=current||(!s.activeQuest&&s.location==='astaris'&&s.phase==='town'&&s.completed>0
      ?board(clone(s)).find(Silver.isSilver):null);
    const carrier=current?.cargoOwnerId||porterId;
    function transport(job){
      const source=job?base:s;
      const t={...source,characters:{...source.characters}};
      const id=job?carrier:porterId;
      if(id){
        const c=t.characters[id]={...t.characters[id],inventory:{...t.characters[id].inventory}};
        if(job&&!current){
          t.activeQuest={...job,token:s.sequence+1};
          Cargo.issue(t,id);
        }
        const moving=job&&current&&(team||p1)?.order;
        const out=moving?.kind==='move'?moving.duration-moving.done:
          job&&current&&t.journey?remainingHours(t,routeCosts(t)):t.location==='north'?0:leg(t);
        if(job)delete c.inventory[t.activeQuest.cargoItemId];
        c.inventory[northSilver.id]=(c.inventory[northSilver.id]||0)+1;
        return {outboundHours:out,returnHours:leg(t)};
      }
      return {outboundHours:s.location==='north'?0:tripHours,returnHours:tripHours};
    }
    const recover=silverHolders.map(h=>{
      const p=s.dispatch?.parties?.slice(1).find(row=>row.id===h.partyId);
      const t=p?partyContext(s,p):s;
      const wait=h.moving?(h.remainingHours??remainingHours(t,routeCosts(t))):0;
      const dest=h.destination||h.town;
      return {ownerId:h.ownerId,outboundHours:0,returnHours:wait+(dest===workshopTown?0:leg(t))};
    }).sort((a,b)=>a.returnHours-b.returnHours)[0];
    function budget(hours,price,reward=0){
      let wages=0;
      for(const id of Clock.members(s)){
        const c=s.characters[id];
        if(!c||c.buried||isPlayer(s,id))continue;
        const first=s.contractRenewals?.[id]??s.worldTime+24;
        const end=Math.min(s.worldTime+hours,c.rescueUntil??Infinity);
        if(end>=first)wages+=dailyFee(s,id)*(1+Math.floor((end-first)/24));
      }
      const balance=s.gold+reward-price-wages-(s.unpaidWages||0);
      return {hours,finishAt:s.worldTime+hours,price,wages,remainingGold:Math.max(0,balance),shortfall:Math.max(0,-balance),affordable:balance>=0};
    }
    const supported=gearDef.id===Silver.targetItemId;
    const assistantReason=craftPreview.assistantReason;
    const canAccept=!!(!current&&offer&&porterId&&!p1?.order&&(!p1||!Clock.blocked(p1))&&
      I.canReceive(s.characters[porterId].inventory,Cargo.key(s.sequence+1),1,inventoryCapacity(s,porterId)));
    function plan(contract){
      const job=contract?offer:null;
      const escort=contract?escorted(base):hasEscort;
      const route=contract?transport(job):recover||transport(null);
      const purchaseCount=contract||recover?0:1;
      const materialPrice=purchaseCount*northSilver.price;
      const elapsed=job?(job.elapsedHours||0)+route.outboundHours:null;
      const late=job?elapsed>job.deadline:null;
      const rewards=job?questRewards(job):null;
      const reward=job?rewards.base+(late?0:rewards.bonus):0;
      const terms=budget(route.outboundHours+route.returnHours+craftHours,materialPrice+craftCost,reward);
      const atStart=budget(route.outboundHours+route.returnHours,materialPrice+craftCost,reward);
      terms.projectedUnpaid=terms.shortfall;
      terms.shortfall=atStart.shortfall;
      terms.affordable=atStart.affordable;
      let reason=null;
      if(!supported)reason='この装備は素材調達のみ';
      else if(contract&&!job)reason='初便完了後、他の依頼がないときにアスタリスの掲示板で受注';
      else if(contract?!carrier:!recover&&!porterId)reason='運搬者が必要';
      else if(contract&&!current&&!canAccept)reason='隊の指示と荷物の空き枠を確認';
      else if(purchaseCount&&!I.canReceive(s.characters[porterId].inventory,northSilver.id,1,inventoryCapacity(s,porterId)))reason='銀の所持枠不足';
      else reason=assistantReason||(!terms.affordable?'資金不足':null);
      return {...common,...route,...terms,available:!reason,reason,canAccept:contract&&canAccept,
        partyId:contract?(team?.id||Clock.first):null,carrierId:(contract?carrier:recover?.ownerId||porterId)??null,
        mode:contract?'contract':recover?'owned':'purchase',offerId:job?.id??null,questToken:job?.token??null,
        materialId:northSilver.id,workshopTown,materialOwned:usableSilver,usableSilver,remoteSilver,movingSilver,
        remoteOrMovingSilver,totalSilverOwned:silverOwned,materialNeeded,purchaseCount,materialPrice,
        craftCost,craftHours,canCraftNow:supported&&!!craftPreview.canStart,bonusTag:craftPreview.bonusTag,
        contributions:craftPreview.contributions,weight:gearDef.weight??1,deadline:job?.deadline??null,
        elapsed,late,reward,creditTown:job?.creditTown??null,materialReward:job?{...job.materialReward}:null,rp:job?rewards.baseRP+(late?0:rewards.bonusRP):0,
        quality:job?'運搬者の被弾で変化':'製作',creditDelta:job&&!late?Math.min(1000-northCredit,job.onTimeCredit):0,
        escortMissing:!escort,deadlineMargin:job?job.deadline-elapsed:null,
        destination:job?.to||(!recover?'north':'astaris'),
        nextAction:reason|| (job?(current?'ノースで道具箱を納品':'アスタリスで素材便を受注'):
          recover?(usableSilver?(warehouseSilver?'本部倉庫の銀で製作':'本部倉庫に銀を預ける'):'保有銀をアスタリスへ運ぶ'):'ノースで銀を自費購入'),
        risk:usableSilver&&!contract?'なし（工房町に素材あり）':movingSilver&&!contract?'素材輸送中':
          remoteSilver&&!contract?'別町から回収':escort?'中（街道交戦）':'高（護衛不足）',
        roundTrips:route.outboundHours?1:0};
    }
    const directTerms=budget(directBuyHours,gearDef.price);
    const directReason=!shopAvailable?'取扱なし':!directTerms.affordable?'資金不足':
      targetCanReceive===false?targetReceiveReason:targetSelected&&!targetInParty?'受取人の編成が必要':null;
    const selfPurchase=plan(false);
    const contractDelivery=plan(true);
    // Preserve the old procurement-only option for non-recipe gear.
    const third=!supported?{...selfPurchase,available:hasPorterAlive,mode:'procurementOnly'}:
      recover&&!current?selfPurchase:contractDelivery;
    return {
      ...common,selfPurchase,contractDelivery,emmaWorkshop:Emma.view(s),
      targetGear:{id:gearDef.id,name:gearDef.name,price:gearDef.price,weight:gearDef.weight??1,def:gearDef.def??0,hp:gearDef.hp??0,slot:gearDef.slot,shopTown,shopTownName:shopTownLabel},
      workshopTown,targetTown:referenceTown,targetMoving:referenceMoving,
      silverOwned,usableSilver,remoteSilver,movingSilver,remoteOrMovingSilver,silverHolders,
      gearOwned,localCount,remoteCount,movingCount,holders,localHolders,remoteHolders,movingHolders,
      northCredit,northSilverCap:northSilverLimit(s),
      craftPreview:craftPreview.ok?{
        sourceOfferId:craftPreview.sourceOfferId??null,sourceQuestToken:craftPreview.sourceQuestToken??null,
        recipeId:craftPreview.recipeId,
        assistantId:craftAssistantId,
        cost:craftPreview.cost,
        baseCost:craftPreview.baseCost,
        duration:craftPreview.duration,
        baseHours:craftPreview.baseHours,
        bonusTag:craftPreview.bonusTag,
        contributions:craftPreview.contributions,
        canStart:craftPreview.canStart,
        reason:craftPreview.reason,
      }:null,
      options:[
        {...common,...budget(handDownHours,0),targetWeight:own?{...targetWeight,after:before}:targetWeight,id:'handDown',label:'既製品の引渡し',canHandOver,available:handDownAvailable,
          destination:referenceTown,nextAction:own?'本人の装備を確認':!gearOwned?'完成品なし':
            !handDownAvailable?handDownRisk:localHolders.some(h=>h.ownerId==='warehouse')?'倉庫から受取人に出庫':'同じ町で受取人へ渡す',
          holders,localHolders,remoteHolders,movingHolders,
          count:gearOwned,localCount,remoteCount,movingCount,
          targetTown:referenceTown,targetMoving:referenceMoving,
          weight:gearDef.weight??1,deadline:null,
          quality:'既製品',creditDelta:0,risk:handDownRisk,roundTrips:remoteHolders.length>0&&!handDownAvailable?1:0},
        {...common,...directTerms,id:'directBuy',label:'完成品を直接購入',available:!directReason,reason:directReason,
          destination:shopTown,nextAction:directReason||shopTownLabel+'の店で購入して装備',
          shopTown,shopTownName:shopTownLabel,shopAvailable,
          weight:gearDef.weight??1,deadline:null,
          quality:'新品（店売り）',creditDelta:0,risk:s.location===shopTown?'なし':hasEscort?'低〜中（護衛あり）':'高（護衛不足）',roundTrips:s.location===shopTown?0:1},
        {...third,id:'contractDelivery',label:third.mode==='owned'?'保有銀で製作':supported?'素材便を受けて製作':'素材調達'}
      ]
    };
  }
  const skills = {...require('./master-data.cjs').getMaster().legacySkills,...Object.fromEntries(Object.entries(E.definitions).map(([id,d])=>[id,d.name]))};
  const provisional = [
    '地名・商品・価格・能力・成長値・依頼・経路は試遊用の仮設定です',
    '中央と各村、および隣接する村同士を結ぶ道路。各村から3方向へ移動できます',
    '装備は右手・左手・頭・上半身・下半身・足・装飾2枠。両手剣・両手槍は左右2枠を占有します',
    '防具の保護を最大HP増加で仮表現。武器スキル・材質・要求能力に差があります',
    'C01は保留。ポーターの攻撃不可を維持し、買い替えても攻撃スキルを有効化しません',
    '旅の失敗時は受注直前（自由移動なら出発直前）の状態に戻ります。旅で進んだ世界時刻は、そのまま引き継ぎます',
    'セーブはこの試作の単一データJSON。職解放・別セーブ統合・本開発の引継ぎを確定しません',
  ];
  const getGear = id => gear.find(g=>g.id===id);
  const getPlace = id => id===relay.id?relay:id===outpost.id?outpost:locations.find(p=>p.id===id);
  const template = B.memberTemplate;
  const {availableMember,formerPlayer}=require('./member-availability.cjs');
  const isPlayer=(s,id)=>s.playerProfile?.created&&s.playerProfile.memberId===id;
  const dailyFee=(s,id)=>isPlayer(s,id)?0:s.characters[id].level*(formerPlayer(s,id)?1:2);
  const burialFee=(s,id)=>s.characters[id].level*(formerPlayer(s,id)?5:10);
  const expired=(s,c)=>c.rescueUntil!==undefined&&(c.rescueExclusive?s.worldTime>=c.rescueUntil:s.worldTime>c.rescueUntil);
  function settleWages(s){
    if(!s.unpaidWages)return 0;
    const paid=Math.min(s.gold,s.unpaidWages);
    s.gold-=paid;s.unpaidWages-=paid;
    if(paid)note(s,`雇用費を${paid}G支払いました。`);
    return paid;
  }
  function chargeGuild(s,cost,wages=false){
    if(!cost)return;
    if(s.rollback)s.guildCostsSinceRollback=(s.guildCostsSinceRollback||0)+cost;
    if(wages){
      s.unpaidWages=(s.unpaidWages||0)+cost;
      settleWages(s);
      if(s.unpaidWages)note(s,`未払い雇用費 ${s.unpaidWages}G。`);
    }else s.gold-=cost;
  }
  function updateContracts(s,start){
    const goldBefore=s.gold;
    const renewals=s.contractRenewals??={};
    for(const id of Clock.members(s)){
      const c=s.characters[id];
      if(c.buried)continue;
      if(c.hp<=0&&template(id).job!=='job_porter')c.rescueUntil??=start+12;
      if(!isPlayer(s,id)&&start<=(c.rescueUntil??Infinity)){
        renewals[id]??=start+24;
        const until=Math.min(s.worldTime,c.rescueUntil??s.worldTime);
        if(renewals[id]<=until){
          const days=1+Math.floor((until-renewals[id])/24);
          chargeGuild(s,days*dailyFee(s,id),true);
          renewals[id]+=days*24;
        }
      }
      if(expired(s,c))delete renewals[id];
    }
    settleWages(s);
    return goldBefore-s.gold;
  }
  function bury(s,id){
    const c=s.characters[id];
    if(s.phase!=='town'||s.location!=='astaris'||!c||c.buried||!expired(s,c)||isPlayer(s,id))return false;
    if(s.selected.includes(id)&&s.selected.length===1||s.gold<burialFee(s,id))return false;
    chargeGuild(s,burialFee(s,id));c.buried=true;c.mp=0;if(s.contractRenewals)delete s.contractRenewals[id];
    s.selected=s.selected.filter(uid=>uid!==id);
    if(s.battleSelected)s.battleSelected=s.battleSelected.filter(uid=>uid!==id);
    s.buriedRecruitIds=[...new Set([...(s.buriedRecruitIds||[]),id])];
    c.inventory={};
    if(s.silverLots)s.silverLots=s.silverLots.filter(l=>l.ownerId!==id);
    for(const slot of Object.keys(S.slots))c[S.storage(slot)]='empty-'+slot;
    invalidateInventory(s);note(s,displayName(s,id)+'をギルドで埋葬しました。');return true;
  }
  function rosterFor(s){
    const list=B.roster.filter(t=>Object.hasOwn(s.characters||{},t.id)&&(s.playerProfile?.created===false||availableMember(s,t.id)));
    if(s.playerProfile?.memberId?.endsWith('_successor'))list.push(template(s.playerProfile.memberId));
    if(s.registeredMember&&availableMember(s,s.registeredMember.id))list.push(template(s.registeredMember.id));
    return list;
  }
  const bases = {
    job_warrior:{race:'human',str:16,int:8,agi:10,weapon:'sword-wood'},
    job_archer:{race:'human',str:12,int:8,agi:14,weapon:'bow-wood'},
    job_mage:{race:'elf',str:14,int:16,agi:11,weapon:'staff-wood'},
    job_scout:{race:'elf',str:10,int:9,agi:13,weapon:'dagger-wood'},
    job_porter:{race:'human',str:14,int:10,agi:12,weapon:'porter-kit'},
    legacyHammer:{race:'dwarf',str:18,int:8,agi:10,weapon:'hammer-iron-1'},
  };
  // Standalone story calendars are a playtest schedule. New games start at
  // world hour 0; an older save receives the calendar at its current hour.
  const STANDALONE_QUESTS = [
    {eventId:'turnip',from:'north',to:'astaris',name:'世界一のカブ',client:'農夫',cargo:'大きなカブ',weight:8,deadline:18,reward:240,xp:100,portrait:'farmer',cast:['farmer','weigher'],story:[['farmer','今年のは勝つ。持てば分かる。'],['farmer','アスタリスの品評会まで、丸ごと頼めるか。俺は先に行って、受付を済ませる。'],['farmer','計量が終わったら、どんな大物でも出せない。そこだけは頼むぞ。']],successStory:[['weigher','出品のカブですね。こちらへ。'],['narration','カブを載せると、秤の針が大きく振れた。'],['farmer','見たか。……まだ他にも来るのか？'],['weigher','締切までは受け付けます。'],['farmer','ともかく、間に合った。約束の礼だ。']]},
    {eventId:'kiln',from:'astaris',to:'east',name:'最後の窯',client:'若い陶工',cargo:'包みの器',weight:2,deadline:20,reward:150,xp:100,portrait:'apprentice',cast:['apprentice','master'],story:[['narration','若い陶工が、包みの結び目を確かめている。'],['apprentice','師匠が、最後に窯を焚くんだ。'],['apprentice','これを一つ、入れてもらいたくて。最後まで直していたら、こんな時間だ。'],['apprentice','イースの工房まで、届けてくれる？']],successStory:[['master','あの子のかい。見せてごらん。'],['master','底が厚い。昔からだ。'],['narration','師匠は器を傾けて見てから、ほかの器の隣へ置いた。'],['master','入るよ。まだ閉じてない。'],['master','次は薄く作れ、と伝えておくれ。']]},
    {eventId:'wheel',from:'east',to:'astaris',name:'宛先は、こっちへ来る',client:'車輪職人',cargo:'替えの車輪',weight:6,deadline:24,reward:220,xp:100,lateDeadline:36,lateReward:110,portrait:'wheelwright',cast:['wheelwright','merchant'],story:[['narration','職人が、完成した車輪を立てて転がりを確かめている。'],['wheelwright','替えの車輪だ。あの行商人に届けてくれ。'],['wheelwright','本人から、受け取る場所と時刻が届いてる。追うより、先で待つ方が早いかもな。'],['wheelwright','今の輪は、ひびが入ってる。次の市までは、持たんかもしれん。']],successStory:[['merchant','あっ、それ！ 助かった。走るたびに音がしてたのよ。'],['narration','行商人が古い車輪を外し、新しい輪を取り付ける。'],['merchant','これなら、市に間に合う。'],['merchant','約束の分ね。今度は、うちで買い物もしていって。']],lateStory:[['narration','傾いた荷車の脇で、行商人が荷物を下ろしている。'],['merchant','……ああ、替えの車輪ね。見てのとおりよ。'],['merchant','市には、もう間に合わない。でも、ここからは動ける。'],['merchant','報酬は約束どおり、半分。車輪は受け取るわ。']]}
  ];
  const SCENARIO_BY_ID=Object.fromEntries(STANDALONE_QUESTS.map(q=>[q.eventId,q]));
  const SCENARIO_DEADLINE_REASON='納品期限を過ぎました。世界の時刻は巻き戻りません。';
  function freshWorldEvents(epoch=0){return {epoch,events:Object.fromEntries(STANDALONE_QUESTS.map(q=>[q.eventId,{status:'available'}]))};}
  const postingExpired=(s,eventId)=>s.worldTime>s.standaloneEvents.epoch+SCENARIO_BY_ID[eventId].deadline;
  function syncWorld(s){
    if(!Number.isSafeInteger(s.worldTime))s.worldTime=s.hours;
    if(!s.standaloneEvents||typeof s.standaloneEvents!=='object')s.standaloneEvents=freshWorldEvents(s.worldTime);
    for(const q of STANDALONE_QUESTS){const e=s.standaloneEvents.events?.[q.eventId];if(e?.status==='available'&&postingExpired(s,q.eventId))e.status='missed';}
  }
  function waiting(s,hours=0){
    return !!s.dispatch && (Clock.nextDecision(s)!=null || s.dispatch.parties[0].order!=null || Clock.wouldSkip(s,hours));
  }
  function tickWorld(s,hours){
    if(waiting(s,hours))return false;
    return commitTime(s,hours);
  }
  function commitTime(s,hours){
    syncWorld(s);
    const start=s.worldTime;
    const stopped=[];
    Clock.elapse(s,hours,(p,step)=>{
      const t=p.id===Clock.first?s:partyContext(s,p);
      const elapsed=movementHours(t,p.order,step);
      if(!elapsed||!applyRoadPoison(t,elapsed,true))return false;
      stopped.push(p);
      return true;
    });
    // A protagonist wipe clears every order. Resolve the other casualty first
    // so a simultaneous rescue still has its original destination.
    const hero=s.playerProfile?.memberId;
    const hasHero=p=>(p.id===Clock.first?s:p).selected.includes(hero);
    for(const p of stopped.sort((a,b)=>Number(hasHero(a))-Number(hasHero(b))))desk.roadKnockout(s,p);
    let wagesPaid=0;
    Clock.runTickOrder(s,{
      onTrain:()=>{
        if(!s.reserveTraining||!Object.keys(s.reserveTraining).length)return;
        const r=Workshop.resolveTrainingTick(s,s.worldTime);
        if(!r.ok)return;
        const hadExpired=Object.keys(r.state.reserveTraining||{}).length!==Object.keys(s.reserveTraining).length;
        if(!r.completed.length&&!hadExpired)return;
        for(const item of r.completed){
          const target=s.characters[item.memberId],nextChar=r.state.characters[item.memberId];
          if(target&&nextChar?.trained)target.trained={...nextChar.trained};
        }
        s.reserveTraining=r.state.reserveTraining;
        s.trainingDoneTokens=r.state.trainingDoneTokens;
      },
      onCraft:()=>{
        if(!s.workshop?.active)return;
        const r=Workshop.resolveWorkshopTick(s,s.worldTime);
        if(r.ok&&r.completedIds.length)s.workshop=r.state.workshop;
      },
      onDelivery:()=>{
        wagesPaid=updateContracts(s,start);
        syncWorld(s);
        if(s.activeQuest?.eventId==='wheel')refreshWheelQuest(s,s.activeQuest);
      },
    });
    return wagesPaid;
  }
  function worldAge(s,id){syncWorld(s);return s.worldTime-s.standaloneEvents.epoch;}
  const MERCHANT_STOPS=[{stop:'astaris',from:10,to:18,endInclusive:false},{stop:'south',from:18,to:36,endInclusive:true}];
  function merchantSchedule(age){
    const currentWindow=MERCHANT_STOPS.find(w=>age>=w.from&&(w.endInclusive?age<=w.to:age<w.to))||null;
    return {currentWindow,currentStop:currentWindow?.stop||null,nextStop:MERCHANT_STOPS.find(w=>age<w.from)||null};
  }
  // Pure projection: never stores UI state or changes a contract/destination.
  function recipientMeeting(s,q=s.activeQuest,options={}){
    if(q?.eventId!=='wheel')return null;
    const epoch=q.eventEpoch??s.standaloneEvents?.epoch??s.worldTime;
    const age=options.age??(s.worldTime-epoch),location=options.location??s.location,phase=options.phase??s.phase;
    const {currentWindow,currentStop,nextStop}=merchantSchedule(age);
    const townWindow=MERCHANT_STOPS.find(w=>w.stop===location)||null;
    const futureTownStop=townWindow&&age<townWindow.from?townWindow:null;
    const accepted=!!s.activeQuest&&s.activeQuest.token===q.token&&s.activeQuest.id===q.id;
    const cargoAboard=accepted&&Cargo.aboard(s),canWait=accepted&&phase==='town'&&!!futureTownStop;
    const handoffReason=!accepted?'not_accepted':phase!=='town'?'not_in_town':age>36?'departed':futureTownStop?'before_arrival':currentStop!==location?'wrong_town':!cargoAboard?'cargo_missing':'available';
    const waitHours=futureTownStop?futureTownStop.from-age:0,worldTime=epoch+age;
    return {schedule:MERCHANT_STOPS.map(w=>({...w})),recipient:'行商人',age,worldTime,location,state:age<10?'in_transit':age>36?'departed':'at_stop',
      currentStop,currentWindow:currentWindow?{...currentWindow}:null,nextStop:nextStop?{...nextStop}:null,globalNextStop:nextStop?{...nextStop}:null,
      townWindow:townWindow?{...townWindow}:null,localWindow:townWindow?{...townWindow}:null,futureTownStop:futureTownStop?{...futureTownStop}:null,
      handoffAvailable:handoffReason==='available',canDeliver:handoffReason==='available',handoffReason,reason:handoffReason,cargoAboard,
      canWait,waitHours,waitPreferredMet:!!futureTownStop&&futureTownStop.from<=q.deadline,waitUntilAge:futureTownStop?.from??null,waitUntilWorldTime:futureTownStop?epoch+futureTownStop.from:null,waitUntil:futureTownStop?epoch+futureTownStop.from:null,
      waitExpected:{questToken:q.token??null,location,worldTime,waitHours},
      deadline:q.deadline,lateDeadline:q.lateDeadline,preferredMet:age<=q.deadline,preferredRemaining:Math.max(0,q.deadline-age),preferredBoundary:age===q.deadline,atPreferredBoundary:age===q.deadline,
      finalOpen:age<=q.lateDeadline,finalRemaining:Math.max(0,q.lateDeadline-age),finalBoundary:age===q.lateDeadline,atFinalBoundary:age===q.lateDeadline,
      canSettleFailure:accepted&&phase==='town'&&!!getPlace(location)&&age>q.lateDeadline,
      failureExpected:{questToken:q.token??null,location,worldTime}};
  }
  function refreshWheelQuest(s,q){
    const m=recipientMeeting(s,q),stop=m.currentStop||m.nextStop?.stop||'south';
    q.to=stop;
    q.text=m.state==='departed'?'行商人はサウスを出発しました。どの町でも期限切れを確認すると、荷物と受注前の状態へ戻ります。世界の時刻は巻き戻りません。':questText({to:stop,cargo:q.cargo});
  }
  function wheelArrival(s,q,hours){
    const age=s.worldTime-(q.eventEpoch??s.standaloneEvents.epoch)+hours;
    const {currentStop,nextStop}=merchantSchedule(age);
    return {hours,arrival:s.worldTime+hours,currentStop,upcoming:nextStop,late:age>q.deadline,carriers:[]};
  }
  function wheelPresentation(s,q){
    if(q?.eventId!=='wheel')return q;
    const shown=clone(q);refreshWheelQuest(s,shown);const m=recipientMeeting(s,q);
    shown.meeting=m;
    shown.merchantAtStop=m.currentStop===s.location;
    shown.merchantCurrentStop=m.currentStop;
    shown.merchantTraveling=m.state==='in_transit';
    shown.merchantCanWait=m.canWait;
    shown.merchantWaitHours=m.waitHours;
    shown.merchantWindow=m.currentWindow||m.nextStop;
    shown.merchantDeparted=m.state==='departed';
    if(q===s.activeQuest){
      shown.mapDestination='';
      if(m.finalOpen)shown.text=m.currentStop?'行商人は現在'+getPlace(m.currentStop).name+'に停車中です。':'行商人は最初の停車先へ移動中です。';
      if(s.phase==='town'&&m.finalOpen){
        if(m.cargoAboard){
          if(m.canDeliver||m.canWait)shown.mapDestination=s.location;
          const stops=MERCHANT_STOPS.map(w=>w.stop).filter(stop=>mapRoutes(s)[s.location]?.includes(stop));
          if(stops.length){
            const costs=routeCosts(s);
            const hours=s.location===outpost.id?costs.short/2:shortestTripHours(costs);
            const quote=wheelArrival(s,q,hours);
            quote.stops=stops;shown.arrivalQuotes=[quote];
            if(!shown.mapDestination)shown.mapDestination=[quote.currentStop,quote.upcoming?.stop].find(stop=>stops.includes(stop))||'';
          }
        }
      }else if(m.finalOpen&&m.cargoAboard&&s.journey){
        const dest=s.journey.returning?s.journey.origin:s.journey.destination;
        if(MERCHANT_STOPS.some(w=>w.stop===dest)){
          const quote=wheelArrival(s,q,remainingHours(s,routeCosts(s)));
          quote.stops=[dest];shown.arrivalQuotes=[quote];
          if(quote.currentStop===dest||quote.upcoming?.stop===dest)shown.mapDestination=dest;
        }
      }
    }
    return shown;
  }
  const elements={job_archer:'water',job_mage:'fire',job_scout:'earth',job_porter:'none',job_warrior:'earth'};
  // The prototype hammer fighter keeps its original stats and loadout.
  function buildKey(u){
    if(u.id==='warrior'||u.id==='enemy-warrior')return 'legacyHammer';
    return u.side==='enemy'?template(u.id.slice('enemy-'.length)).job:u.job;
  }
  function loadoutFor(u){
    const loadout=enemyLoadout[buildKey(u)];
    if(u.bridgeHook)return {...loadout,weapon:'grappling-rope'};
    return u.job==='job_warrior'&&u.race==='dwarf'?{...loadout,weapon:'onehand-hammer-wood'}:loadout;
  }
  const enemyLoadout={job_warrior:{weapon:'sword-wood',shield:'guard-shield-wood',inventory:{potion:99}},job_archer:{weapon:'bow-wood',inventory:{potion:99}},job_mage:{weapon:'staff-wood',inventory:{potion:99}},job_scout:{weapon:'dagger-wood',inventory:{potion:99}},job_porter:{weapon:'porter-kit',inventory:{potion:99}},legacyHammer:{weapon:'hammer-iron-1',inventory:{potion:99}}};
  function equipment(c,replacement) {
    const out=Object.fromEntries(Object.keys(S.slots).map(slot=>[slot,c[S.storage(slot)]||(slot.startsWith('accessory')?defaultAccessory(c,slot):`empty-${slot}`)]));
    if(replacement){out[S.canonical(replacement.targetSlot||replacement.slot)]=replacement.id;if(replacement.hands===2)out.leftHand='empty-leftHand';}
    return out;
  }
  function effectiveGear(c,slot,id,eq=equipment(c)) {
    const g=getGear(id);
    if(c.combatRevision!==1)return id==='longspear-wood'?{...g,skill:undefined}:g;
    if(['rightHand','leftHand'].includes(slot)&&g?.type==='empty'&&!(slot==='leftHand'&&getGear(eq.rightHand)?.hands===2)) {
      const fist=getGear(template(c.id).job==='job_porter'?'fist-2':'fist');
      return {...fist,id,type:'empty',virtualDefault:true};
    }
    return g;
  }
  function gearGrants(g) {
    const canonical=getGear(g.id),same=g.skill===canonical?.skill&&g.effect===canonical?.effect;
    return same?(require('./master-data.cjs').getMaster().grantsByEquipment[g.id]||[]).filter(x=>x.sourceField!=='legacySkill'):[g.skill,g.effect].filter(Boolean).map((id,index)=>({id,level:g.skillLevel??1,slotNo:index+1}));
  }
  function displayGear(g) {
    return {...clone(g),skillGrants:gearGrants(g).map(({id,level,slotNo})=>({id,level,slotNo}))};
  }
  function stats(c,replacement) {
    const t=template(c.id),base=bases[buildKey(t)],eq=equipment(c,replacement),entries=Object.entries(eq).map(([slot,id])=>({slot,gear:c.equipmentRevision===2?effectiveGear(c,slot,id,eq):{...getGear(id),skill:id==='longspear-wood'?undefined:getGear(id)?.legacySkill||getGear(id)?.skill}}));
    const w=entries.find(e=>['rightHand','leftHand'].includes(e.slot)&&e.gear.type!=='empty'&&(e.gear.atk||0)>0)?.gear||getGear('empty-rightHand');
    const skillSources=entries.flatMap(({slot,gear:g})=>{
      // Effective virtual fists and old save revisions retain their legacy contract.
      const grants=gearGrants(g);
      return grants.map(({id,level,slotNo})=>({id,slot,itemId:g.id,grantSlot:slotNo,classification:E.definitions[id]?.classification||(id==='skill_invasion'?'passive':'active'),...(['skill_ambush','skill_item_use','skill_snipe','skill_leg_sweep','skill_grapple','skill_pole_vault','skill_secret_pouch','skill_hole_pouch'].includes(id)?{level}: {})}));
    });
    const countEffect=id=>skillSources.filter(source=>source.id===id).length;
    const racialStr=countEffect('skill_dwarf_proof')*c.level,racialInt=countEffect('skill_elf_proof')*c.level;
    const trainedStr=c.trained?.str||0,trainedInt=c.trained?.int||0,trainedAgi=c.trained?.agi||0;
    const str=base.str+c.allocations.str+racialStr+trainedStr,int=base.int+c.allocations.int+racialInt+trainedInt,agi=base.agi+c.allocations.agi+trainedAgi;
    const speedBonus=10*(countEffect('skill_speed_up')-countEffect('skill_speed_down'));
    const supplied=[...new Set(skillSources.filter(x=>x.classification==='active'&&x.id!=='skill_return_home').map(x=>x.id))];
    const activeSkills=t.job==='job_porter'?['skill_formation_boost',...supplied.filter(id=>['skill_item_use','skill_leg_sweep','skill_grapple','skill_pole_vault','skill_brace'].includes(id))]:supplied;
    const effects=[...new Set(skillSources.filter(x=>x.classification==='passive'||x.id==='skill_return_home').map(x=>x.id))];
    const attackWeapons=t.job==='job_porter'?[]:entries.filter(e=>['rightHand','leftHand'].includes(e.slot)&&e.gear.type!=='empty'&&['atk','atkFire','atkWater','atkEarth'].some(key=>(e.gear[key]||0)>0)).map(({slot,gear:g})=>({slot,itemId:g.id,name:g.name,atk:g.atk||0,atkFire:g.atkFire||0,atkWater:g.atkWater||0,atkEarth:g.atkEarth||0,reach:g.reach,skill:g.skill||null}));
    const attackBonus=t.job==='job_porter'?0:Math.floor(c.allocations.str/2);
    const sum=key=>entries.reduce((n,e)=>n+(e.gear[key]||0),0);
    return {str,int,agi,element:c.element||'none',attributeBreakdown:{str:{base:base.str,growth:c.allocations.str,equipment:racialStr},int:{base:base.int,growth:c.allocations.int,equipment:racialInt},speed:{agi,equipment:sum('agiBonus')+speedBonus}},effects,activeSkills,skillSources,attackWeapons,attackBonus,normalReach:Math.max(0,...attackWeapons.map(w=>w.reach)),equipment:eq,weaponType:w.type,max:t.max+sum('hp')+3*c.allocations.str,maxMp:t.mp+Math.floor(c.allocations.int/2)+sum('mp'),
      atk:t.job==='job_porter'?0:(w.atk||0)+Math.floor(c.allocations.str/2),atkFire:attackWeapons.reduce((n,x)=>n+x.atkFire,0),atkWater:attackWeapons.reduce((n,x)=>n+x.atkWater,0),atkEarth:attackWeapons.reduce((n,x)=>n+x.atkEarth,0),
      def:(c.def??0)+sum('def'),defFire:sum('defFire'),defWater:sum('defWater'),defEarth:sum('defEarth'),reach:t.job==='job_porter'?0:w.reach||1,
      speed:Math.max(1,agi+sum('agiBonus')+speedBonus),skill:activeSkills[0]||null};
  }
  function weightLookup(s,id){return Cargo.isKey(id)?Cargo.definition(s,id):getGear(id)||carriedItems.find(item=>item.id===id);}
  function carriedWeight(s,id,breakdown=false){
    const c=s.characters[id],bag=I.weight(c.inventory,key=>weightLookup(s,key));
    const equipped=I.equipmentWeight(equipment(c),getGear);
    const total=bag.total===null?null:bag.total+equipped;
    const weight={known:bag.known+equipped,total,unknown:bag.unknown};
    if(breakdown){
      const cargo={},items={};
      for(const [key,count] of Object.entries(c.inventory))(Cargo.isKey(key)?cargo:items)[key]=count;
      weight.equipment=equipped;
      weight.items=I.weight(items,key=>weightLookup(s,key)).total;
      weight.cargo=I.weight(cargo,key=>weightLookup(s,key)).total;
    }
    return weight;
  }
  const CORPSE_WEIGHT=10;
  function transportWeight(s,id){
    return (carriedWeight(s,id).total??0)+(expired(s,s.characters[id])?CORPSE_WEIGHT:0);
  }
  function weightLoads(s,battle=null){
    const hp=id=>battle?.units.find(u=>u.side==='ally'&&u.id===id)?.hp??s.characters[id].hp;
    const alive=s.selected.filter(id=>hp(id)>0),fallen=s.selected.filter(id=>hp(id)<=0);
    const downWeight=fallen.reduce((n,id)=>n+transportWeight(s,id),0),share=alive.length?downWeight/alive.length:0;
    return Object.fromEntries(s.selected.map(id=>[id,{own:carriedWeight(s,id),fallenShare:hp(id)>0?share:0,burden:hp(id)>0?share:0,total:(carriedWeight(s,id).total??0)+(hp(id)>0?share:0)}]));
  }
  const defaultAccessory=(c,slot)=>slot==='accessory1'&&template(c.id).job==='job_scout'?'invasion-charm-1':`empty-${slot}`;
  function character(id) {
    const t=template(id),base=bases[buildKey(t)];
    const c={id,equipmentRevision:2,combatRevision:1,inventory:{},element:elements[t.job]||'none',...(buildKey(t)==='warrior'?{leftHand:'guard-shield-wood'}:{}),race:t.race??base.race,weapon:base.weapon,armor:'armor-cloth',hp:t.max,mp:t.mp,def:0,xp:0,level:1,statPoints:0,skillPoints:0,allocations:{str:0,int:0,agi:0}};
    if(t.recruitRevision===1){
      c.sex=t.sex;
      c.weapon=t.job==='job_porter'?'porter-whistle':t.race==='dwarf'&&['job_warrior','job_scout'].includes(t.job)?'onehand-hammer-wood':base.weapon;
      c.leftHand=t.job==='job_warrior'?'guard-shield-wood':'empty-leftHand';
      c.head=t.race==='human'?'empty-head':t.race+'-hair-ornament';
      c.lowerBody=t.sex==='male'?'cloth-lowerBody':'cloth-skirt';c.feet='cloth-feet';
      c.accessory1='pouch-belt';c.accessory2=t.job==='job_porter'?'porter-bag':t.job==='job_scout'?'stealth-cloak':'empty-accessory2';
    }
    return c;
  }
  function createLegacy() {
    const state={version:VERSION,phase:'town',location:'astaris',gold:180,partyRP:0,xp:0,level:1,hours:0,worldTime:0,standaloneEvents:freshWorldEvents(0),
      selected:['guard','archer','mage','scout','porter'],characters:Object.fromEntries(B.legacyRoster.map(t=>[t.id,character(t.id)])),
      activeQuest:null,journey:null,battle:null,rollback:null,
      sequence:0,boardRound:0,completed:0,result:null,history:['アスタリスに到着。繰り返し遊べる試作を開始。']};
    state.cargoRevision=1;state.characters[state.selected[0]].inventory={potion:3,ether:1};return state;
  }
  function create({returningPlayer,predecessor,buriedRecruitIds,roadTrial,growthTrial,roadChoiceTrial}={}){
    const s=createLegacy();
    if(roadChoiceTrial){
      if(roadChoiceTrial!=='north-v1')throw new Error('未知の道中選択試験条件');
      s.roadChoiceTrial=roadChoiceTrial;
    }
    if(growthTrial){
      if(!['40','60'].includes(growthTrial))throw new Error('未知の成長試験条件');
      s.growthTrial=Number(growthTrial);
    }
    if(roadTrial)s.roadTrial=Encounters.create(roadTrial);
    Balance.start(s);
    s.dispatch=Clock.initial();
    s.difficulty='normal';
    s.characters=Object.fromEntries(B.recruitRoster.map(t=>[t.id,character(t.id)]));
    if(typeof returningPlayer==='boolean'){
      s.playerProfile={created:false,returningPlayer};
      s.selected=[B.recruitRoster.find(t=>t.job==='job_porter'&&t.race==='human'&&t.sex==='female').id];
    }else s.selected=['character_mirei','character_rio','character_merina','character_shion','character_yuno'];
    if(buriedRecruitIds!==undefined){validateBuriedIds(buriedRecruitIds);s.buriedRecruitIds=[...buriedRecruitIds];}
    if(predecessor!=null){
      validatePredecessor(predecessor);
      s.predecessor={memberId:predecessor.memberId,name:predecessor.name,hire:predecessor.hire};
    }
    s.updatePlanRevision=1;s.inventoryRevision=1;s.warehouse={};
    return s;
  }
  function displayName(s,id){
    if(s?.playerProfile?.created&&s.playerProfile.memberId===id&&typeof s.playerProfile.name==='string'&&s.playerProfile.name.trim())return s.playerProfile.name.trim();
    if(s.playerProfile?.created&&s.predecessor?.hire&&s.predecessor.memberId===id)return s.predecessor.name;
    if(s.registeredMember?.id===id)return s.registeredMember.name;
    return template(id)?.name||id;
  }
  const registrationVoiceKeys=['recruit-guard-human-female','recruit-guard-human-male'];
  const registrationTemplate=id=>typeof id==='string'&&id.endsWith('_registered')&&template(id);
  function registrationAvailable(s){
    return !!s&&['town','result'].includes(s.phase)&&!s.activeQuest&&!s.battle&&!!s.registrationBook&&!s.registeredMember&&
      (s.phase!=='town'||s.location==='astaris');
  }
  function registerMember(s,options={}){
    if(!registrationAvailable(s))return false;
    const spec=B.recruitRoster.find(t=>t.race===options.race&&t.sex===options.sex&&t.job===options.job);
    const name=typeof options.name==='string'?options.name.trim():'';
    if(!spec||!name||name.length>16||/[\u0000-\u001f]/.test(name))return false;
    const id=spec.id+'_registered';
    if(Object.hasOwn(s.characters,id))return false;
    const voiceKey=options.voiceKey;
    if(!registrationVoiceKeys.includes(voiceKey))return false;
    s.characters[id]=character(id);
    s.registeredMember={id,name,voiceKey};
    s.bookUsed=true;delete s.registrationBook;
    invalidateInventory(s);
    return true;
  }
  function editRegisteredMember(s,options={}){
    const member=s.registeredMember;
    if(!member||s.phase!=='town'||s.location!=='astaris'||s.activeQuest||s.battle||options.id!==member.id||!availableMember(s,member.id))return false;
    const name=typeof options.name==='string'?options.name.trim():'';
    if(!name||name.length>16||/[\u0000-\u001f]/.test(name)||!registrationVoiceKeys.includes(options.voiceKey))return false;
    member.name=name;
    member.voiceKey=options.voiceKey;
    return true;
  }
  const lostOnDeletion=new Set(['porter-bag','porter-whistle','stealth-cloak','elf-hair-ornament','dwarf-hair-ornament']);
  function registeredBelongings(member){
    const items={...member.inventory};
    for(const slot of Object.keys(S.slots)){
      const gear=getGear(member[S.storage(slot)]);
      if(!gear||gear.virtualDefault||gear.type==='empty'||gear.type==='fist')continue;
      items[gear.id]=(items[gear.id]||0)+1;
    }
    return items;
  }
  function deleteRegisteredMember(s,id){
    if(!id||s.registeredMember?.id!==id||s.phase!=='town'||s.location!=='astaris'||s.activeQuest||s.battle||isPlayer(s,id)||!availableMember(s,id))return false;
    const member=s.characters[id], remaining=s.selected.filter(uid=>uid!==id);
    if(!member||!remaining.length||member.hp<=0)return false;
    const returned=registeredBelongings(member);
    const warehouse={...s.warehouse};
    for(const [item,count] of Object.entries(returned)){
      if(lostOnDeletion.has(item))continue;
      if(getGear(item)?.transferable===false)return false;
      warehouse[item]=(warehouse[item]||0)+count;
      if(warehouse[item]>1e10)return false;
    }
    s.warehouse=warehouse;
    s.selected=remaining;
    if(s.battleSelected)s.battleSelected=s.battleSelected.filter(uid=>uid!==id);
    if(s.contractRenewals)delete s.contractRenewals[id];
    delete s.characters[id];
    s.bookUsed=true;delete s.registeredMember;
    invalidateInventory(s);
    return true;
  }
  function createPlayer(s,options={}){
    if(!s||s.phase!=='town'||s.activeQuest||s.battle||s.playerProfile?.created)return false;
    const difficulty=options.difficulty??'normal';
    if(!['normal','hard'].includes(difficulty))return false;
    const race=['human','elf','dwarf'].includes(options.race)?options.race:'human';
    const job=options.job??'job_porter';
    if(!['job_warrior','job_scout','job_mage','job_porter'].includes(job)||(!s.playerProfile?.returningPlayer&&job!=='job_porter'))return false;
    const sex=['female','male'].includes(options.sex)?options.sex:'female';
    let chosen=B.recruitRoster.find(t=>t.race===race&&t.job===job&&t.sex===sex);
    if(!chosen||!Object.hasOwn(s.characters||{},chosen.id))return false;
    const rawName=typeof options.name==='string'?options.name.replace(/[\r\n\t]/g,'').trim():'';
    const name=(rawName||chosen.name).slice(0,16);
    if(formerPlayer(s,chosen.id)||s.buriedRecruitIds?.includes(chosen.id)){
      chosen=template(chosen.id+'_successor');
      s.characters[chosen.id]=character(chosen.id);
    }
    s.difficulty=difficulty;
    // Only the new dwarf porter starts with the lighter bag. Do not rewrite existing kits.
    if(job==='job_porter'&&race==='dwarf')s.characters[chosen.id].accessory2='trail-bag';
    s.selected=[chosen.id];
    delete s.battleSelected;
    invalidateInventory(s);
    const skip=Boolean(options.skipTutorial);
    const firstLife=s.playerProfile?.returningPlayer===false;
    s.playerProfile={created:true,memberId:chosen.id,name,race,job,sex,firstLife};
    s.tutorial={active:!skip,completed:skip,skipped:skip,introShown:false};
    // Trial supply is granted only on new first-campaign creation.
    if(firstLife&&!skip){
      const owner=s.characters[chosen.id], bag=I.add(owner.inventory,bandage.id,1);
      if(bag&&!I.occupancy(bag,inventoryCapacity(s,chosen.id)).overflow.length){
        owner.inventory=bag;
        note(s,'出発の支給品：包帯1個。野営の重点手当てに使えます。');
      }
    }
    note(s,`主人公 ${name}（${chosen.role}）でアスタリスから旅を開始しました。`);
    return true;
  }
  function tutorialAction(s,action){
    if(!s)return false;
    if(!s.tutorial||typeof s.tutorial!=='object')s.tutorial={active:false,completed:false,skipped:false,introShown:false};
    if(action==='intro_done'){s.tutorial.introShown=true;return true;}
    if(action==='camp_seen'&&s.tutorial.active&&s.phase==='camp'){
      s.tutorial.campShown=true;
      if(s.rollback?.tutorial)s.rollback.tutorial.campShown=true;
      return true;
    }
    if(action==='skip'){s.tutorial={active:false,completed:true,skipped:true,introShown:true};return true;}
    if(action==='complete'){s.tutorial={active:false,completed:true,skipped:false,introShown:true};return true;}
    return false;
  }
  function inventoryTotals(s,ids=s.selected) {
    return Object.fromEntries(items.map(item=>[item.id,ids.reduce((n,id)=>n+I.count(s.characters[id]?.inventory,item.id),0)]));
  }
  function inventoryToken(s) {
    return createHash('sha256').update(JSON.stringify([inventoryEpoch(s),s.version,s.phase,s.location,s.worldTime,s.boardRound,s.activeQuest?.id,s.selected,s.gold,s.characters,s.sequence,s.warehouse])).digest('hex');
  }
  function inventoryCapacity(s,ownerId){
    // Older saves stay unrestricted until the complete update migration is enabled.
    if(s.inventoryRevision!==1)return null;
    const values=stats(s.characters[ownerId]).skillSources.map(source=>{
      if(source.id==='skill_four_dimensional')return null;
      if(source.id==='skill_secret_pouch')return [0,1,3,5][source.level??1];
      if(source.id==='skill_hole_pouch')return -[0,1,3,5][source.level??1];
      return 0;
    });
    return I.capacity(values);
  }
  function inventoryOverflow(s){return s.selected.filter(id=>I.occupancy(s.characters[id].inventory,inventoryCapacity(s,id)).overflow.length>0);}
  function note(s,text) {s.history.push(text);if(s.history.length>200)s.history.splice(0,s.history.length-200);}
  function hasPorter(s) {return s.selected.some(id=>template(id)?.job==='job_porter');}
  // R08: center spokes plus the bidirectional east-north-west-south ring.
  const routes={astaris:['east','west','south','north'],east:['north','astaris','south'],north:['east','astaris','west'],west:['north','astaris','south'],south:['east','astaris','west']};
  const BRIDGE_ID='old-bridge-defense';
  const bridgeQuest=q=>q?.id===BRIDGE_ID;
  const RESCUE_ID='north-rescue', RESCUE_BURDEN=6;
  const rescueQuest=q=>q?.id===RESCUE_ID;
  const BOUNTY_ID='seal-forger',bountyQuest=q=>q?.id===BOUNTY_ID;
  const SIGNAL_ID='outpost-beacon',signalQuest=q=>q?.id===SIGNAL_ID;
  const signalAvailable=s=>s.outpostReconCompleted&&s.northRescueCompleted&&!s.signalCompleted;
  const fieldQuest=q=>bridgeQuest(q)||rescueQuest(q)||bountyQuest(q)||signalQuest(q);
  const outpostStock=['bridge-stake-shield','mana-unravel-staff','outpost-recon-boots'];
  const RECON_ID='outpost-recon';
  const reconQuest=q=>q?.id===RECON_ID;
  const reconPatrols=[{safe:[],short:['scout','mage']},{safe:['scout'],short:['guard','archer','scout']}];
  function reconReturnHours(j,costs){
    return costs[j.outboundRoute]+(j.stage===2?costs[j.route]:0);
  }
  const openRoutes={...routes,south:[...routes.south,outpost.id],[outpost.id]:['south']};
  function mapRoutes(s){
    const base=s.bridgeDefenseCompleted===true?openRoutes:routes;
    return s.completed>=1?{...base,west:[...base.west,relay.id],north:[...base.north,relay.id],[relay.id]:relayTowns}:base;
  }
  function destinations(s) {
    if(parcelQuest(s.activeQuest))return s.location===relay.id?parcelStops(s.activeQuest).map(getPlace):[relay];
    if(fieldQuest(s.activeQuest))return [getPlace(s.activeQuest.to)];
    return (mapRoutes(s)[s.location]||[]).filter(id=>!s.activeQuest||id!==relay.id).map(getPlace);
  }
  // Preserve this exact legacy template only to recognize old saved quest copy.
  // Development purpose and alternate prices belong here, not in player text.
  const LEGACY_QUEST_TEXT="繰り返しの受注・移動・買い替えを確かめる仮の配達依頼です。急ぎは納期6時間・報酬180G、通常は10時間・150G。";
  function questText(q) {return `${q.cargo}を${getPlace(q.to).name}まで届けてください。`;}
  const sluiceSpeaker='sluice-ferrymaster';
  const sluiceRequest='八時間後、増水がイースの渡し場に届く。警鐘の鐘舌を運び、舟を出す三つ鐘を鳴らしてほしい。遅れても鐘舌は受け取る。';
  const sluiceStories={
    offer:[
      ['narration','舟守が布をほどく。拳ほどの鉄の棒に、小さな手の跡が煤でついている。'],
      [sluiceSpeaker,'鐘の舌だよ。ようやく鍛え直せた。イースの子らが毎朝、磨いてたやつさ。'],
      [sluiceSpeaker,'渡し場からは上の水が見えない。三つ鳴ったら、粉袋を堤に上げて、小舟の綱をほどく。それがうちの決まりだ。'],
      [sluiceSpeaker,'八時間したら水が来る。私は先に下って、舟を集める。あんたはこいつを、鐘の下まで。'],
      [sluiceSpeaker,'川沿いを通るなら番小屋を見ておくれ。見習いの舟守が一人、手前の岸へ回す舟を守ってる。']
    ],
    onTime:[
      ['narration','イースの鐘楼。舟守が鐘舌を吊るし、まだ乾いている石段の上で綱を三度引いた。'],
      ['narration','一つ。粉袋が肩に載る。二つ。子どもが舟に乗る。三つ。最後の係留綱が水から上がった。'],
      [sluiceSpeaker,'ごらん。水が石段を洗う前に、みんな手を離せた。'],
      ['narration','小さな手が布を差し出す。「明日の朝も、磨きに来ていい？」舟守は鐘の下にその布を掛けた。']
    ],
    late:[
      ['narration','イースの石段はもう水の下だった。舟守は櫂で戸を叩いて皆を起こし、最後の一人を堤へ上げたところだった。'],
      [sluiceSpeaker,'人は数えた。全員いるよ。粉袋は……あの白い筋になっちまった。'],
      ['narration','舟守は受け取った鐘舌を吊るし、一度だけ鳴らす。対岸の小舟から、櫂を立てる返事があった。'],
      [sluiceSpeaker,'今夜も水は動く。次の見張りには、この音を渡せる。運んでくれてありがとう。']
    ],
    retreat:[
      ['narration','退く合図に、護衛が荷車を堤の内側へ切り返した。布の中で鐘舌が車板を一度打つ。'],
      ['narration','イースの方角から返事はない。護送隊は車輪の跡を逆にたどって、街道を離れた。']
    ],
    porter:[
      ['narration','ポーターの膝が落ちた。護衛は転がりかけた鐘舌を止め、その布をほどいて傷口を押さえた。'],
      ['narration','空いた荷台に仲間を寝かせる。鐘楼へ向いていた車の柄が、今度は手当てのできる岸を向いた。']
    ],
    defeat:[
      ['narration','最後の護衛の手が、車の柄から滑った。車輪は岸の泥に沈み、包まれた鐘舌だけが荷台に残った。'],
      ['narration','渡し場で舟守が耳を澄ます。聞こえるのは、水が係留杭を打つ音だけだった。']
    ]
  };
  function sluiceScene(ending){
    return {storyId:'sluice-bell',portrait:sluiceSpeaker,cast:[sluiceSpeaker],story:clone(sluiceStories[ending])};
  }
  // Character growth is separate from guild RP. Do not replace XP contracts
  // or compensate previously completed / legacy deliveries.
  function completionXp(s,q){
    if(!s.growthTrial||q.legacyBalance||q.rewardRevision!==1||q.rewardType==='experience')return 0;
    if(fieldQuest(q)||reconQuest(q))return s.growthTrial;
    return q.weight>0&&!parcelQuest(q)&&!q.eventId?s.growthTrial:0;
  }
  function displayQuest(q,s) {
    if(!q)return q;
    const shown=q.eventId==='wheel'?wheelPresentation(s,q):clone(q);
    if(q.id==='sluice-bell')Object.assign(shown,sluiceScene('offer'),{text:sluiceRequest+'（一度限りの依頼。遅配・撤退・敗北でも再受注できません。）'});
    if(parcelQuest(q)){
      shown.deliveryStops=parcelStops(q);
      shown.orderQuotes=Object.fromEntries(relayTowns.map(stop=>{
        const reward=stop==='north'?parcels.reward:parcelBoxFirstReward;
        return [stop,{reward,late:questRewards({...q,reward}).base}];
      }));
    }
    const regularId=new RegExp(`^${q.from}-${q.to}-[0-9]+-[0-9]+$`);
    shown.deliveryFacility=regularId.test(q.id)?({east:'weapon',west:'armor',south:'items',astaris:'guild'}[q.to]||''):'';
    shown.rewards=questRewards(q);
    if(s.growthTrial&&!q.legacyBalance){
      const xp=completionXp(s,q),exp=shown.rewards.type==='experience';
      shown.rewards.characterXp={onTime:exp?q.reward:xp,late:exp?shown.rewards.base:xp};
      if(reconQuest(q))shown.rewards.characterXp.partial=xp/2;
    }
    shown.rewardType=q.rewardType||'money';
    if(q.text===LEGACY_QUEST_TEXT&&locations.some(p=>p.id===q.from)&&locations.some(p=>p.id===q.to)&&
       regularId.test(q.id))shown.text=questText(q);
    return shown; // Presentation only: never rewrite the saved quest or journey.
  }
  // Revisionless accepted quests retain their original character EXP contract.
  function questRewards(q) {
    if(fieldQuest(q)||reconQuest(q)||q.id===manifest.id||q.id===waymarks.id)return {type:'money',base:q.reward,bonus:0,baseRP:q.xp,bonusRP:0,legacyXP:false};
    const type=q.rewardType==='experience'?'experience':'money';
    const base=q.eventId?(q.eventId==='wheel'?q.lateReward:0):Math.floor(q.reward*.65);
    const baseRP=q.rewardRevision===1?(q.eventId&&q.eventId!=='wheel'?0:Math.min(60,q.xp)):0;
    return {type,base,bonus:q.reward-base,baseRP,bonusRP:q.rewardRevision===1?q.xp-baseRP:0,legacyXP:q.rewardRevision!==1};
  }
  function board(s) {
    if(s.phase!=='town'||s.activeQuest)return [];
    if(s.location===relay.id){
      if(s.relayWaymarks)return s.relayParcelsDelivered?[]:[displayQuest({...parcels},s)];
      if(s.completed<1)return [];
      const carrier=waymarkPotionCarrier(s);
      return [{...waymarks,courierHour,methods:Object.entries(waymarkMethods).map(([id,m])=>({id,...m,
        cost:id==='guide'?'ポーション1個'+(carrier?'（'+displayName(s,carrier)+'）':'（手持ちなし）'):'消費なし',
        makesCourier:s.worldTime+m.hours<=courierDeparture(s),available:id==='walk'||!!carrier}))}];
    }
    const choices=s.location==='astaris'?[locations[1+s.boardRound%4],locations[1+(s.boardRound+1)%4]]:(routes[s.location]||[]).map(getPlace);
    const offers=choices.map((p,i)=>{
      const returnParcel=s.firstBandageDelivered && s.location==='east' && s.boardRound===1 && p.id==='astaris';
      const urgent=returnParcel || (s.location==='astaris'?i===0:s.boardRound%2===0);
      const flavors={east:['鍛冶職人リタ','鍛冶場の包帯'],west:['仕立屋エマ','染料の小瓶'],south:['薬師イネス','診療所の薬箱'],north:['村の世話役ノア','雪道の灯油'],astaris:['ギルド受付サラ','村からの修理部品']},[client,cargo]=flavors[p.id];
      return {id:`${s.location}-${p.id}-${s.boardRound}-${i}`,from:s.location,to:p.id,
        name:returnParcel?'アスタリス帰還便・軽い修理部品（仮）':`${p.name}へ、${urgent?'急ぎの'+cargo:'修理用の部品箱'}（仮）`,client:client+'（仮）',
        cargo:urgent?cargo:'修理用の部品箱',weight:urgent?3:5,deadline:urgent?6:10,reward:returnParcel?120:urgent?180:150,xp:100,rewardRevision:1,rewardType:s.location==='astaris'&&p.id==='west'&&!urgent?'experience':'money',
        text:questText({to:p.id,cargo:urgent?cargo:'修理用の部品箱'})};
    });
    East.offers(s,offers);
    syncWorld(s);
    for(const q of STANDALONE_QUESTS){
      if(q.from!==s.location||s.standaloneEvents.events[q.eventId]?.status!=='available')continue;
      const event={...clone(q),rewardRevision:1,rewardType:'money',id:`standalone-${q.eventId}`,text:`${q.cargo}を${getPlace(q.to).name}まで届けてください。`,scenario:true,postedAt:s.standaloneEvents.epoch,deadlineAt:s.standaloneEvents.epoch+q.deadline};
      offers.push(q.eventId==='wheel'?wheelPresentation(s,event):event);
    }
    if(s.location===outpost.id&&signalAvailable(s))offers.push({
      id:SIGNAL_ID,from:outpost.id,to:'south',name:'狼煙が上がる前に',client:'避難隊の道案内',cargo:'なし',
      weight:0,deadline:0,reward:300,xp:120,rewardRevision:1,rewardType:'money',
      text:'避難隊が古橋を渡る。合図役の第3手番が始まる前に倒すか、吊り索の上下左右から1手で切り、火床を落としてほしい。'
    });
    if(manifestAvailable(s))offers.push({...manifest});
    if(s.location===outpost.id&&s.bridgeDefenseCompleted&&!s.outpostReconCompleted)offers.push({
      id:RECON_ID,from:outpost.id,to:outpost.id,name:'古橋対岸の見張り偵察',client:'橋の工兵',cargo:'なし',
      weight:0,deadline:0,reward:180,xp:120,rewardRevision:1,rewardType:'money',
      text:'手前の見張り跡を調べて帰れば90G・60RP。迂回すれば戦闘を避けられる。奥の野営跡まで調べれば180G・120RPだが、そこで敗北・撤退すれば手前の情報も失う。報酬は帰還時に支払う。2地点とも報告すれば、工兵の資材所に「見張り破りの軽脚絆」が入荷する。'
    });
    if(s.location==='east'&&s.completed>=1&&!s.bountyCompleted)offers.push({
      id:BOUNTY_ID,from:'east',to:'astaris',name:'生け捕りなら倍',client:'アスタリスの門番',cargo:'なし',
      weight:0,deadline:0,reward:120,xp:0,rewardRevision:1,rewardType:'money',
      text:'偽の通行証を売った印判屋が街道へ逃げた。生きたまま網にかければ買い手を聞き出せる。捕縛120G ／ 撃破60G ／ 逃走0G。'
    });
    if(s.location==='astaris'&&s.completed>=1&&!s.northRescueCompleted)offers.push({
      id:RESCUE_ID,from:'astaris',to:'north',name:'雪道のはぐれ運び屋救出',client:'運び屋の仲間',cargo:'なし',
      weight:0,deadline:0,reward:180,xp:100,rewardRevision:1,rewardType:'money',
      text:'ノース方面の雪道で運び屋が動けなくなった。ポーターで迎えに行き、担いで左端まで戻ってほしい。搬送中はWt＋6、限界を超えるとSPDが半減する。'
    });
    if(s.location==='astaris'&&s.completed>=1&&!s.bridgeDefenseCompleted)offers.push({
      id:BRIDGE_ID,from:'astaris',to:'south',name:'古橋の復旧防衛（仮）',client:'橋の工兵',cargo:'なし',
      weight:0,deadline:0,reward:180,xp:100,rewardRevision:1,rewardType:'money',
      text:'サウス街道で工兵が支柱を固定する。ポーターの手番を3回終えるまで支柱を守るか、敵を全滅させてほしい。敵が支柱に入ると失敗だ。護衛の同行を勧める。'
    });
    if(s.location==='astaris'&&!s.sluiceBellEnded)offers.push({
      id:'sluice-bell',from:'astaris',to:'east',name:'水門の鐘',client:'水門の舟守',portrait:'sluice-ferrymaster',cargo:'警鐘の鐘舌',
      weight:3,deadline:8,reward:260,xp:100,rewardRevision:1,rewardType:'money',
      text:sluiceRequest
    });
    // Keep the initial tutorial slate intact. A later board refresh must
    // never rewrite a job another team has already accepted.
    if(s.location==='astaris'&&s.completed>0){
      const job=Silver.offer(s.boardRound,northSilver.price);
      if(!s.dispatch?.parties?.some(p=>p.activeQuest?.id===job.id||
        (p.settlement?.quest===job.id&&p.settlement.outcome==='failed')))offers.push(job);
    }
    const followUp=Emma.offer(s);
    if(followUp)offers.push(followUp);
    if(s.emmaReceipts?.completion&&s.location==='west'){
      const back=offers.find(o=>o.to==='astaris'&&/^west-astaris-\d+-\d+$/.test(o.id));
      if(back){
        back.name='エマの布に包んで・'+back.cargo;
        back.text='エマが揃いの縞を指でなぞる。「これが直った織機で織った布。帰り荷に使ってね」'+back.text;
      }
    }
    return offers.map(q=>displayQuest(q,s));
  }
  function scenarioAftermath(s){
    syncWorld(s);const out=[],events=s.standaloneEvents.events,here=s.location;
    if(events.turnip?.status==='missed'&&here==='north')out.push({id:'turnip-aftermath',name:'品評会のあと',portrait:'farmer',story:[['narration','畑の脇に、今年の一位を知らせる札が掛かっている。'],['farmer','見たか、今年の一位。あれなら……いや、何でもない。']]});
    if(events.turnip?.status==='completed'&&worldAge(s,'turnip')>=18&&here==='north')out.push({id:'turnip-result',name:'品評会の後日談',portrait:'farmer',story:[['narration','畑の脇に、二位の札が飾ってある。'],['farmer','雨で傷むといかんからな。屋根だけ付けた。']]});
    if(events.kiln?.status==='missed'&&here==='east')out.push({id:'kiln-aftermath',name:'窯のあと',portrait:'',story:[['narration','工房の戸口には、看板を外した跡が残っている。']]});
    if(events.kiln?.status==='completed'&&worldAge(s,'kiln')>=23&&here==='east')out.push({id:'kiln-return',name:'窯焚きの後日談',portrait:'apprentice',story:[['narration','若い陶工が、イースの工房を訪ねてきている。'],['narration','棚には、一客だけ値札のない器が置かれている。'],['apprentice','売るつもりだったんだけどね。'],['apprentice','……次のを売るよ。']]});
    if(events.wheel?.status==='missed'&&worldAge(s,'wheel')>MERCHANT_STOPS.at(-1).to&&here==='south')out.push({id:'wheel-aftermath',name:'荷車のあと',portrait:'',story:[['narration','休憩場所には荷車の跡と、道脇へ寄せられた車輪の破片が残っている。']]});
    return out;
  }
  function scenarioStages(s){
    syncWorld(s);const age=worldAge(s,'turnip'),kilnAge=worldAge(s,'kiln'),wheelAge=worldAge(s,'wheel'),events=s.standaloneEvents.events;
    return {turnip:events.turnip.status==='completed'&&age>=18?'second':events.turnip.status,kiln:kilnAge<20?'open':kilnAge<21?'closed':kilnAge<22?'fired':kilnAge<23?'cooling':'returned',wheel:wheelAge<10?'in_transit':wheelAge<18?'astaris':wheelAge<=24?'south_full':wheelAge<=36?'south_late':'departed'};
  }
  function snapshot(s) {delete s.guildCostsSinceRollback;const saved=clone(s);saved.rollback=null;saved.battle=null;saved.journey=null;saved.result=null;return saved;}
  const PARTY_LIMIT=12,BATTLE_LIMIT=5;
  const battleIds=s=>s.battleSelected??s.selected;
  function select(s,ids) {
    if(s.phase!=='town'||s.location!=='astaris'||!Array.isArray(ids)||ids.length<1||ids.length>PARTY_LIMIT||new Set(ids).size!==ids.length||ids.some(id=>!template(id)||!s.characters[id]))return false;
    if(ids.some(id=>!availableMember(s,id))||s.selected.some(id=>s.characters[id].hp===0&&!ids.includes(id)))return false;
    if(s.dispatch?.parties.length>1 || s.dispatch?.parties[0].order)return false;
    const hires=ids.filter(id=>!s.selected.includes(id));
    if(hires.some(id=>expired(s,s.characters[id])||Workshop.isMemberBusy(s,id).busy))return false;
    const cost=hires.reduce((sum,id)=>sum+dailyFee(s,id),0);
    if(s.gold<cost)return false;
    chargeGuild(s,cost);
    s.contractRenewals=Object.fromEntries(ids.filter(id=>!isPlayer(s,id)&&!expired(s,s.characters[id])).map(id=>[id,s.selected.includes(id)?s.contractRenewals?.[id]??s.worldTime+24:s.worldTime+24]));
    if(s.battleSelected!==undefined||ids.length>BATTLE_LIMIT){const kept=battleIds(s).filter(id=>ids.includes(id));s.battleSelected=[...kept,...ids.filter(id=>!kept.includes(id))].slice(0,BATTLE_LIMIT);}
    s.selected=[...ids];invalidateInventory(s);note(s,cost?`ギルドで雇用し、初日分の${cost}Gを支払いました。`:'ギルドで編成を変更しました。');return true;
  }
  // #456 provisional R2 milestone, independent of RP or practice points.
  // Existing delivery records also cover saves from before the new board.
  function dispatchAccess(s){return dispatchStatus(s).access;}
  function dispatchStatus(s,offers){
    const porters=s.selected.filter(id=>template(id)?.job==='job_porter'&&s.characters[id].hp>0);
    const home=s.location==='astaris',ready=porters.length>=2;
    const open=!!s.dispatch?.permit;
    const intro=s.activeQuest?.dispatchIntro===true;
    const delivered=s.completed>0&&(['success','late'].includes(s.dispatch?.parties[0].settlement?.outcome)||s.practiceVisit==='home'||
      s.practiceVisit==='left'||s.firstBandageDelivered);
    const offer=!open&&home&&delivered&&ready&&s.phase==='town'&&!s.activeQuest
      ?(offers??board(s)).find(q=>q.id.startsWith('astaris-')&&!q.eventId&&q.weight>0)?.id:null;
    const hint=open&&!home?'開放済み。アスタリスへ戻って隊一覧で編成。':
      intro?'導入便を納品して精算。遅配でも開放。':
      !open&&!delivered?'R2相当（暫定）　初便を届けてアスタリスへ帰還。':
      !home?'アスタリスに帰還してギルドで編成。':
      !ready?'ギルドで元気なポーターを2人編成。':
      open?'隊一覧から第2隊を編成できます。':
      s.activeQuest?'今の便を終えてから導入便を受注。':'「導入便」を1件納品・精算。報酬は通常どおり。';
    return {delivered,access:{open,ready,offer:offer||null,hint}};
  }
  function acceptIntro(s,id,ownerId){
    if(s.dispatch.parties.length!==1||dispatchAccess(s).offer!==id||!accept(s,id,ownerId))return false;
    s.activeQuest.dispatchIntro=true;
    note(s,'第2隊の導入便を受注。納品・精算後に隊一覧が開きます。');
    return true;
  }
  function canTakeCargo(s,id){
    return s.selected.includes(id)&&template(id).job==='job_porter'&&s.characters[id].hp>0&&
      I.canReceive(s.characters[id].inventory,Cargo.key(s.sequence+1),1,inventoryCapacity(s,id));
  }
  function canCarryNewQuest(s,id){
    return s.selected.includes(id)&&template(id)?.job==='job_porter'&&s.characters[id].hp>0&&
      I.canReceive(s.characters[id].inventory,Cargo.key(s.sequence+1),1,inventoryCapacity(s,id));
  }
  function accept(s,id,ownerId) {
    if(s.phase!=='town'||s.activeQuest||(id!==RECON_ID&&id!==BOUNTY_ID&&id!==SIGNAL_ID&&!hasPorter(s)))return false;
    if(s.dispatch?.parties[0].order || s.dispatch?.parties.slice(1).some(p=>p.activeQuest?.id===id))return false;
    const quest=board(s).find(q=>q.id===id);if(!quest)return false;
    if(quest.id===waymarks.id||quest.id===manifest.id)return false;
    if(reconQuest(quest)){
      if(inventoryOverflow(s).length||!battleIds(s).some(id=>s.characters[id].hp>0)||s.selected.some(id=>template(id).job==='job_porter'&&s.characters[id].hp<=0))return false;
      s.rollback=snapshot(s);s.activeQuest={...quest,token:++s.sequence};
      return startJourney(s,outpost.id,'convoy');
    }
    if(fieldQuest(quest)){
      s.rollback=snapshot(s);s.activeQuest={...quest,token:++s.sequence};
      note(s,signalQuest(quest)?'狼煙の火床へ。出発前に編成を確認しよう。':bountyQuest(quest)?'印判屋の追跡を受注。アスタリス方面の街道へ。':quest.name+(bridgeQuest(quest)?'を受注。サウス街道の支柱を守ろう。':'を受注。ノース方面の雪道へ。'));return true;
    }
    if(!canCarryNewQuest(s,ownerId))return false;
    s.rollback=snapshot(s);s.sequence++;s.activeQuest={...quest,token:s.sequence};
    if(quest.id===repairCrateId)s.activeQuest.usedSupplies={};
    delete s.activeQuest.deliveryFacility;
    delete s.activeQuest.deliveryStops;
    delete s.activeQuest.orderQuotes;
    if(s.activeQuest.eventId==='wheel')for(const key of ['meeting','merchantAtStop','merchantCurrentStop','merchantTraveling','merchantCanWait','merchantWaitHours','merchantWindow','merchantDeparted'])delete s.activeQuest[key];
    if(quest.scenario){const event=s.standaloneEvents.events[quest.eventId];if(!event||event.status!=='available')return false;event.status='accepted';s.activeQuest.eventEpoch=s.standaloneEvents.epoch;}
    Cargo.issue(s,ownerId);invalidateInventory(s);note(s,quest.name+'を受注。'+displayName(s,ownerId)+'が「荷物」を受け取りました。');return true;
  }
  function firstDelivery(s){
    return s.tutorial?.active&&s.completed===0&&s.location==='astaris'&&s.activeQuest?.id==='astaris-east-0-0';
  }
  function depart(s,destination,formation='convoy') {
    if(waiting(s))return false;
    if(s.phase!=='town'||!destinations(s).some(p=>p.id===destination)||!['convoy','flank'].includes(formation))return false;
    if(inventoryOverflow(s).length)return false;
    if(rescueQuest(s.activeQuest)&&!battleIds(s).some(id=>template(id).job==='job_porter'&&s.characters[id].hp>0))return false;
    if(bridgeQuest(s.activeQuest)&&!hasPorter(s))return false;
    if(s.selected.some(id=>template(id).job==='job_porter'&&s.characters[id].hp<=0)){
      // An escort can bring an incapacitated porter home without taking a new job.
      if(!battleIds(s).some(id=>s.characters[id].hp>0))return false;
      if(s.activeQuest?!s.characters[s.activeQuest.cargoOwnerId]?.hp:destination!=='astaris')return false;
    }
    if(s.selected.some(id=>Workshop.isMemberBusy(s,id).busy))return false;
    if(signalQuest(s.activeQuest))return startJourney(s,destination,formation);
    const relayLeg=destination===relay.id||s.location===relay.id;
    if(relayLeg||destination===outpost.id||s.location===outpost.id){
      const costs=routeCosts(s);
      const hours=relayLeg?relayLegHours(costs):costs.short/2;
      if(waiting(s,hours))return false;
      s.hours+=hours;tickWorld(s,hours);
      if(rescueExpiredForPlayer(s))return endPlayerJourney(s);
      if(s.activeQuest)s.activeQuest.elapsedHours=(s.activeQuest.elapsedHours||0)+hours;
      Context.visit(s,destination);
      s.location=destination;note(s,`${relayLeg?'峠道を通り':'古橋を渡り'}、${getPlace(destination).name}に到着。`);return true;
    }
    if(!s.activeQuest){s.rollback=snapshot(s);s.sequence++;}
    return startJourney(s,destination,formation);
  }
  function startJourney(s,destination,formation){
    const j=J.create();j.phase='road';j.selected=[...s.selected];j.formation=formation;j.potions=inventoryTotals(s).potion;j.kit='campaign';
    j.job=s.activeQuest?clone(s.activeQuest):{name:'未受注の移動',deadline:100000000,reward:0};
    j.origin=s.location;j.destination=destination;j.token=s.sequence;j.questless=!s.activeQuest;j.history=[];
    if(firstDelivery(s)&&destination==='east')j.banditAmbush=true;
    s.journey=j;s.battle=null;s.result=null;s.phase='road';note(s,`${reconQuest(s.activeQuest)?'見張り偵察':getPlace(destination).name}へ出発${s.activeQuest?'':'（未受注：配達報酬なし）'}。`);return true;
  }
  function battleCharacter(c,u) {
    const copy=clone(c);for(const slot of Object.keys(u.thrownWeapons||{}))copy[S.storage(slot)]='empty-'+slot;return copy;
  }
  function enemyWeight(u){
    const bag=I.weight(u.inventory,id=>items.find(item=>item.id===id));
    return I.equipmentWeight(u.equipment,getGear)+bag.total;
  }
  function setEnemyWeight(u,deployment){
    u.str=bases[buildKey(u)].str;
    u.weightLimit=u.str;
    u.baseAgi=template(u.id.slice('enemy-'.length)).agi;
    B.setCarriedWeight(u,enemyWeight(u));
    if(deployment)u.next=100/u.agi;
  }
  function applyEnemyLoadouts(b,potionCarrier=-1){
    let enemyPotions=Number.isSafeInteger(b.potions?.enemy)?b.potions.enemy:0;
    const enemies=b.units.filter(u=>u.side==='enemy');
    for(const u of enemies){
      const loadout=loadoutFor(u),inventory=Object.fromEntries(Object.keys(loadout.inventory).map(id=>[id,0]));
      if(Object.hasOwn(inventory,'potion')&&enemyPotions>0){inventory.potion=Math.min(1,enemyPotions);enemyPotions-=inventory.potion;}
      applyEnemyEquipment(u,inventory);
    }
    if(enemyPotions>0){for(const u of enemies)if(Object.hasOwn(u.inventory,'potion')&&enemyPotions>0){const add=Math.min(enemyPotions,99-u.inventory.potion);u.inventory.potion+=add;enemyPotions-=add;}}
    if(b.potions)b.potions.enemy=enemyPotions;
    if(potionCarrier>=0)enemies[potionCarrier].inventory.potion=1;
    for(const enemy of enemies)setEnemyWeight(enemy,b.deploying);
  }
  function battleSpeed(c,st,load) {
    const overburdened=c.hp>0&&!!load&&load.total>st.str;
    return {overburdened,speed:overburdened?st.speed*0.5:st.speed};
  }
  function applyAllyEquipment(s,b,replacement) {
    b.skillCooldownVersion=1;
    b.weightRevision=2;b.damageRevision=1;b.enemyEquipmentRevision=2;
    const loads=weightLoads(s),active=new Set(b.units.filter(u=>u.side==='ally').map(u=>u.id));
    b.partyAliveInitial=s.selected.filter(id=>s.characters[id].hp>0).length;
    b.initialDownWeight=s.selected.filter(id=>s.characters[id].hp<=0).reduce((n,id)=>n+transportWeight(s,id),0);
    b.reserveDownWeight=s.selected.filter(id=>!active.has(id)&&s.characters[id].hp<=0).reduce((n,id)=>n+transportWeight(s,id),0);
    for(const u of b.units.filter(u=>u.side==='ally')) {
      const c=s.characters[u.id];if(!c)continue;
      const g=replacement?.characterId===u.id?{...getGear(replacement.gearId),targetSlot:replacement.slot}:null,st=stats(c,g);
      const load=loads[u.id],{overburdened,speed}=battleSpeed(c,st,load);
      if(c.roadPoison)u.roadPoison=true;
      u.max=st.max;u.maxMp=st.maxMp;u.hp=Math.min(st.max,c.hp);u.mp=Math.min(st.maxMp,c.mp);
      u.atk=st.atk;u.atkFire=st.atkFire;u.atkWater=st.atkWater;u.atkEarth=st.atkEarth;u.def=st.def;u.defFire=st.defFire;u.defWater=st.defWater;u.defEarth=st.defEarth;u.reach=st.reach;u.agi=st.speed;u.next=100/u.agi;u.equippedSkill=st.skill;
      u.attackWeapons=st.attackWeapons;u.attackBonus=st.attackBonus;u.activeSkills=st.activeSkills;u.skillSources=st.skillSources;u.effects=st.effects;u.canDeployEnemySide=st.effects.includes('skill_invasion');
      u.weapon=template(u.id).job==='job_porter'?undefined:st.weaponType;
      u.race=c.race;u.str=st.str;u.int=st.int;u.equipment=st.equipment;u.carriedWeight=load?.own.total??0;u.weightLimit=st.str;u.fallenWeightShare=load?.fallenShare??0;u.overburdened=overburdened;
      u.element=st.element;
      u.baseAgi=st.speed;u.startedAlive=u.hp>0;if(overburdened){u.agi=speed;u.next=100/u.agi;}
    }
  }
  function applyEnemyEquipment(u,inventory=null){
    const loadout=loadoutFor(u),weapon=getGear(loadout.weapon);
    const shield=loadout.shield?getGear(loadout.shield):null,gearList=[weapon,...(shield?[shield]:[])];
    u.equipment={rightHand:weapon.id,...(shield?{leftHand:shield.id}:{})};u.inventory=inventory||clone(loadout.inventory);u.element=elements[template(u.id.slice('enemy-'.length)).job]||'none';
    u.weapon=weapon.type;u.atk=weapon.atk||0;u.atkFire=weapon.atkFire||0;u.atkWater=weapon.atkWater||0;u.atkEarth=weapon.atkEarth||0;
    u.def=gearList.reduce((n,g)=>n+(g.def||0),0);u.defFire=gearList.reduce((n,g)=>n+(g.defFire||0),0);u.defWater=gearList.reduce((n,g)=>n+(g.defWater||0),0);u.defEarth=gearList.reduce((n,g)=>n+(g.defEarth||0),0);u.reach=weapon.reach||1;
    u.attackWeapons=[{slot:'rightHand',itemId:weapon.id,name:weapon.name,atk:u.atk,atkFire:u.atkFire,atkWater:u.atkWater,atkEarth:u.atkEarth,reach:u.reach,skill:null}];
    if(buildKey(u)==='job_scout')u.skillSources=enemySkillSources(u);
  }
  function enemySkillSources(u) {
    if(buildKey(u)!=='job_scout')return undefined;
    const g=getGear(u.bridgeHook?'grappling-rope':bases.job_scout.weapon);
    return [{id:u.bridgeHook?'skill_grapple':'skill_ambush',slot:'rightHand',itemId:g.id,grantSlot:1,classification:'active',level:g.skillLevel??1}];
  }
  function normalizedSkillSources(sources) {
    if(!Array.isArray(sources))return sources;
    const ordinals=new Map();
    return sources.map(source=>{
      const key=JSON.stringify([source.slot,source.itemId]),ordinal=(ordinals.get(key)||0)+1;ordinals.set(key,ordinal);
      // Only fill fields absent in old saves. Existing values still undergo exact validation.
      return {...source,...(source.grantSlot===undefined?{grantSlot:ordinal}:{}),...(['skill_ambush','skill_snipe'].includes(source.id)?{level:source.level??1}:{})};
    });
  }
  const separateHandCopies=(g,a,b)=>g&&!['fist','empty'].includes(g.type)&&g.hands!==2&&['rightHand','leftHand'].includes(a)&&['rightHand','leftHand'].includes(b)&&a!==b&&S.allowed(g).includes(a)&&S.allowed(g).includes(b);
  function deploymentPreset(ids,kind,field=false) {
    const preset=B.create({ally:ids,enemy:[],formation:kind,deployment:true}),used=new Set();
    const porter=preset.units.find(u=>u.job==='job_porter');
    const advance=field&&kind==='flank';
    if(porter){porter.pos=advance?24:22;used.add(porter.pos);}
    const formationCells=advance?[14,34,23]:[24,13,33];
    for(const u of preset.units.filter(u=>u!==porter)){
      const pos=formationCells.find(p=>!used.has(p))??[4,14,34,44,2,12,32,42,0,10,20,30,40].find(p=>!used.has(p));
      u.pos=pos;used.add(pos);
    }
    return preset;
  }
  function sluiceEncounter(s,j) {
    return s.activeQuest?.id==='sluice-bell' && j.origin==='astaris' && j.destination==='east' && !j.returning;
  }
  function sluiceLayout(j) {
    const row=j.route==='short'?10:30;
    const nearExit=j.stage===1 && j.outboundRoute==='safe';
    const exit=nearExit?(j.route==='short'?5:45):row+7;
    return {lever:row+4,exit,route:j.route};
  }
  function routeCosts(s,packing=null){
    // Battle item use settles to campaign inventories only after victory.
    if(s.battle?.itemInventories){
      const characters={...s.characters};
      for(const [id,bag] of Object.entries(s.battle.itemInventories)){
        const c=characters[id];
        characters[id]={...c,inventory:{...c.inventory,...bag}};
      }
      s={...s,characters};
    }
    const loads=weightLoads(s,s.battle);
    let overloaded=false;
    for(const id of s.selected){
      const hp=s.battle?.units.find(u=>u.side==='ally'&&u.id===id)?.hp??s.characters[id].hp;
      if(hp<=0)continue;
      const total=loads[id].total,limit=stats(s.characters[id]).str;
      if(total<=limit)continue;
      overloaded=true;
      if(!packing)break;
      packing[id]={total,limit};
    }
    return {short:overloaded?4:2,safe:overloaded?8:4,overloaded};
  }
  const repairCrateId='astaris-west-0-1';
  const roadBattleReward={xp:20,gold:8};
  function crateGuardOnLeg(s){
    const q=s.activeQuest,j=s.journey;
    if(q?.id!==repairCrateId||q.crateChoice||j?.stage!==1||j.returning||
       j.origin!==q.from||j.destination!==q.to||!Cargo.aboard(s))return null;
    return battleIds(s).find(id=>(!q.crateGuard||q.crateGuard===id)&&template(id).job!=='job_porter'&&s.characters[id].hp>0);
  }
  function crateCrisisQuote(s,costs){
    const q=s.activeQuest;
    if(s.phase!=='road'||!q?.crateGuard||!crateGuardOnLeg(s))return null;
    const guard=s.characters[q.crateGuard],max=stats(guard).max;
    const carriers=s.selected.filter(id=>I.count(s.characters[id].inventory,'potion')>0);
    const owner=carriers.find(id=>s.characters[id].hp>0)??carriers[0];
    const count=carriers.reduce((n,id)=>n+I.count(s.characters[id].inventory,'potion'),0);
    let treatedCosts=costs;
    if(owner){
      const c=s.characters[owner];
      const lighter={...c,inventory:I.remove(c.inventory,'potion',1)};
      treatedCosts=routeCosts({...s,characters:{...s.characters,[owner]:lighter}});
    }
    const healed=Math.min(max,guard.hp+items.find(item=>item.id==='potion').amount);
    const elapsed=(q.elapsedHours||0)+s.journey.hours;
    return {name:displayName(s,q.crateGuard),hp:guard.hp,max,healed,count,owner:owner||null,
      carrier:displayName(s,q.cargoOwnerId),load:cratePacking(s,q.cargoOwnerId,costs),
      elapsed,deadline:q.deadline,rewards:questRewards(q),battleReward:{...roadBattleReward},treatMove:treatedCosts.short,
      short:elapsed+costs.short+1,treat:elapsed+treatedCosts.short+1,safe:elapsed+costs.safe};
  }
  function recordCrateSupply(q,id,count){
    if(q?.id!==repairCrateId)return;
    if(!q.usedSupplies){q.usedSupplies={};q.partialSupplyRecord=true;}
    q.usedSupplies[id]=(q.usedSupplies[id]||0)+count;
  }
  function crateTripDetail(s,q,delivered){
    const amounts=questRewards(q);
    const used=items.filter(i=>q.usedSupplies?.[i.id]).map(i=>i.name+'×'+q.usedSupplies[i.id]);
    const supplies=used.join('、')+(q.partialSupplyRecord?'（記録開始後）':'') || (q.usedSupplies?'なし':'未記録');
    const party=s.selected.map(id=>{
      const unit=s.battle?.units.find(u=>u.side==='ally'&&u.id===id);
      const c=s.characters[id],hp=unit?.hp??c.hp;
      return displayName(s,id)+' '+(expired(s,c)?'死亡':hp===0?'戦闘不能':'HP '+hp);
    });
    const late=q.elapsedHours>q.deadline;
    const reward=delivered?(late?'遅配：'+q.deadline+'時間を超過したため基本報酬のみ':'定時：'+q.deadline+'時間以内の納品で基本と希望達成分を受領')+'（希望達成分 '+amounts.bonus+' EXP／人・'+amounts.bonusRP+' RP）':'納品前に終了。配達報酬なし';
    const lines=[reward,q.cargo+'：'+(delivered?'引き渡し済み':'未納品'),'使用品：'+supplies,(delivered?'納品時':'終了時')+'の同行者：'+party.join('、')];
    if(delivered)lines.push('補給はウエスの街道口から北西の峠中継所へ。共通倉庫と応急手当を利用できます。');
    return lines.join('\n');
  }
  function cratePacking(s,porter,costs){
    const {total,limit}=purchaseLoad(s,porter);
    return {total,limit,short:costs.short,safe:costs.safe,overloaded:costs.overloaded};
  }
  function rescueLoads(s){
    const loads=weightLoads(s);
    return battleIds(s).filter(id=>template(id).job==='job_porter'&&s.characters[id].hp>0).map(id=>{
      const st=stats(s.characters[id]),load=loads[id];
      const unit={baseAgi:st.speed,weightLimit:st.str};
      B.setCarriedWeight(unit,load.total);
      const speed=unit.agi;
      B.setCarriedWeight(unit,load.total+RESCUE_BURDEN);
      return {id,name:displayName(s,id),weight:load.total,carrying:load.total+RESCUE_BURDEN,limit:st.str,speed,returnSpeed:unit.agi};
    });
  }
  // One rehearsal on the first return. Use the same load rules as the rescue board.
  function packingHelp(s){
    const id=s.playerProfile?.memberId;
    if(!id||s.packingAnswered||!Context.firstHome(s)||s.phase!=='town'||s.activeQuest||!s.selected.includes(id)||s.characters[id].hp<=0)return null;
    const helper=rosterFor(s).find(u=>u.job==='job_porter'&&!s.selected.includes(u.id)&&s.characters[u.id].hp>0);
    const load=rescueLoads(s).find(u=>u.id===id);
    if(!helper||!load)return null;
    const owner=s.characters[id],gear=equipment(owner);
    // Compare the whole party on the same route. Another overloaded escort
    // can keep both travel times unchanged even after the porter lightens up.
    const offer={helper:displayName(s,helper.id),owner:id,token:inventoryToken(s),beforeRoute:routeCosts(s)};
    // Only quote familiar starter gear. No automatic removal of acquired equipment.
    for(const [slot,item] of Object.entries(gear)){
      if(!['armor-cloth','cloth-skirt','cloth-feet','pouch-belt'].includes(item))continue;
      const quote=inventoryQuote(s,id,item,'depositEquipped',null,1,slot);
      if(!quote.ok)continue;
      const lighter={...owner,[S.storage(slot)]:'empty-'+slot};
      const draft={...s,characters:{...s.characters,[id]:lighter}};
      const after=rescueLoads(draft).find(u=>u.id===id);
      if(after.carrying<(offer.after||load).carrying)
        Object.assign(offer,{item,slot,name:quote.name,after,afterRoute:routeCosts(draft),def:stats(owner).def,nextDef:stats(lighter).def});
    }
    return offer;
  }
  function answerPacking(s,choice,token){
    const offer=packingHelp(s);
    if(!offer||token!==offer.token||!['store','skip'].includes(choice))return false;
    if(choice==='store'&&(!offer.item||!inventoryAction(s,offer.owner,offer.item,'depositEquipped',null,1,offer.slot,token)))return false;
    s.packingAnswered=true;
    return true;
  }
  function boardWithTravelEstimates(s){
    const offers=board(s);
    if(s.completed>0&&s.location==='astaris'){
      const escorted=s.selected.includes(s.lastEscortId)&&s.characters[s.lastEscortId].hp>0;
      const preferred=escorted&&!(s.completed===1&&s.firstBandageDelivered)?[BRIDGE_ID,RESCUE_ID,RECON_ID]:[RESCUE_ID,RECON_ID,BRIDGE_ID];
      const next=preferred.map(id=>offers.find(q=>q.id===id)).find(Boolean);
      if(next)next.suggested=true;
    }
    for(const quest of offers){
      if(rescueQuest(quest)){
        quest.transport=rescueLoads(s);
        const help=packingHelp(s);
        if(help)quest.packingHelp=help;
      }
      const wheel=quest.eventId==='wheel';
      if(parcelQuest(quest)||(quest.scenario&&!wheel)||fieldQuest(quest)||reconQuest(quest)||quest.id===waymarks.id||quest.id===manifest.id)continue;
      if(wheel){
        quest.text='停車中の行商人に替えの車輪を届けてください。';
        quest.arrivalQuotes=[];
      }else quest.hoursByPorter={};
      if(quest.id===repairCrateId)quest.cratePackingByPorter={};
      for(const id of s.selected){
        if(template(id).job!=='job_porter')continue;
        const carrier=s.characters[id];
        const preview={...s,activeQuest:{...quest,token:s.sequence+1},
          characters:{...s.characters,[id]:{...carrier,inventory:{...carrier.inventory}}}};
        Cargo.issue(preview,id);
        const costs=routeCosts(preview);
        const hours=remainingHours(preview,costs);
        if(quest.cratePackingByPorter)quest.cratePackingByPorter[id]=cratePacking(preview,id,costs);
        if(wheel){
          if(carrier.hp<=0)continue;
          let quote=quest.arrivalQuotes.find(row=>row.hours===hours);
          if(!quote){
            quote=wheelArrival(s,quest,hours);
            quest.arrivalQuotes.push(quote);
          }
          quote.carriers.push(displayName(s,id));
        }else{
          quest.hoursByPorter[id]=hours;
          if(['astaris-east-0-0','astaris-east-0-2','east-astaris-1-1'].includes(quest.id)){
            const margin=quest.deadline-hours;
            (quest.timeMargins??=[]).push(displayName(s,id)+' '+(margin<0?'遅配':'余裕')+Math.abs(margin)+'時間');
          }
        }
        if(quest.id==='astaris-east-0-0'&&s.completed===0){
          // Forecast the same convoy on two short legs without resting or changing equipment.
          (quest.openingByPorter??={})[id]={firstArrival:s.worldTime+costs.short,delivery:s.worldTime+hours};
        }
        if(costs.overloaded&&firstDelivery(preview))(quest.packingHintFor??=[]).push(id);
      }
    }
    return offers;
  }
  function skipsBattle(s,stage,route){
    const j=s.journey;
    if(j?.campCareTrial===true&&stage===1&&route==='short'&&!j.returning)return true;
    if(stage===1&&route==='safe'&&crateGuardOnLeg(s)&&(s.phase==='camp'||s.activeQuest.crateGuard))return true;
    return stage===1&&route==='safe'&&(j.banditAmbush||s.tutorial?.active)&&!j.returning&&!sluiceEncounter(s,j);
  }
  const shortestTripHours=costs=>2*(costs.short+1);
  function remainingHours(s,costs,choice='short'){
    const j=s.journey;
    if(reconQuest(s.activeQuest)&&j){
      if(s.phase==='camp'||choice==='turnBack')return reconReturnHours(j,costs);
      const fighting=['battle','deployment'].includes(s.phase),route=fighting?j.route:choice;
      return (j.stage===1?costs[j.outboundRoute]:0)+costs[route]*(fighting?1:2)+(reconPatrols[j.stage][route].length?1:0);
    }
    if(fieldQuest(s.activeQuest))return ['battle','deployment'].includes(s.phase)?1:costs[choice]+1;
    if(parcelQuest(s.activeQuest))return parcelStops(s.activeQuest).includes(s.location)?0:relayLegHours(costs);
    if(!j)return s.phase==='town'&&s.activeQuest?.to!==s.location?shortestTripHours(costs):0;
    if(j.stage>=2)return 0;
    if(choice==='turnBack')return costs[j.outboundRoute||j.route]+1;
    const inBattle=['deployment','battle'].includes(s.phase);
    const route=choice==='rest'?'short':choice;
    const current=inBattle?1:costs[route]+(skipsBattle(s,j.stage,route)?0:1);
    return current+(j.stage===0?costs.short+1:0)+(choice==='rest'?2:0);
  }
  function crateRouteComparison(s,costs){
    const q=s.activeQuest;
    if(q?.id!==repairCrateId || !Cargo.aboard(s))return null;
    const atDeparture=s.phase==='town' && s.location===q.from;
    if(!atDeparture && (!['road','camp'].includes(s.phase) || s.journey.returning || s.journey.destination!==q.to))return null;
    const j=atDeparture?{stage:0,hours:0}:s.journey;
    const preview=atDeparture?{...s,journey:j}:s;
    const elapsed=(q.elapsedHours||0)+j.hours;
    const canRest=j.stage===0 || (s.phase==='camp' && !j.rested);
    const restHours=canRest?remainingHours(preview,costs,'rest')-remainingHours(preview,costs,'short'):0;
    const result={elapsed,deadline:q.deadline,stage:j.stage,restHours};
    for(const route of ['short','safe']){
      const travel=costs[route]+(j.stage===0?costs.short:0);
      const remaining=remainingHours(preview,costs,route);
      result[route]={travel,battle:remaining-travel,arrival:elapsed+remaining,encounter:!skipsBattle(preview,j.stage,route)};
    }
    return result;
  }
  // Repeat westbound parts deliveries only. The first crate has its own rockfall event.
  function westPassWatch(s){
    const q=s.activeQuest,j=s.journey;
    return !!q&&q.id!==repairCrateId&&q.id==='astaris-west-'+s.boardRound+'-1'&&
      j?.origin==='astaris'&&j.destination==='west'&&j.stage===1&&!j.returning&&Cargo.aboard(s);
  }
  function patrolSize(stage,route){
    return (route==='short'?3:2)+(stage===0?0:1);
  }
  const rescueDetour=s=>rescueQuest(s.activeQuest)&&(s.difficulty??'normal')==='normal';
  function fixedPatrol(s,j,route,crisis){
    const patrol=j.banditAmbush&&!j.returning,ambush=patrol&&j.stage===1&&route==='short';
    if(crisis)return route==='short'?['archer','scout']:[];
    if(reconQuest(s.activeQuest))return reconPatrols[j.stage][route];
    if(signalQuest(s.activeQuest))return ['archer','mage','guard'];
    if(bountyQuest(s.activeQuest))return ['scout'];
    if(ambush||fieldQuest(s.activeQuest))return ['guard','archer','scout'];
    if(patrol)return route==='short'?['scout','archer']:['scout'];
    return null;
  }
  const poisonRate=c=>Math.max(1,Math.floor(stats(c).max/10));
  function movementHours(t,order,step){
    // Legacy dispatch reserves the final hour before its road prompt for
    // combat. Trial encounters instead bill combat separately in settle().
    const stop=order.stops[0];
    return stop?.kind==='road'&&order.done+step===stop.after&&!Encounters.rates(t,t.activeQuest,order)?step-1:step;
  }
  function poisonLimit(s){
    let limit=Infinity;
    for(const p of s.dispatch.parties){
      if(p.order?.kind!=='move'||Clock.blocked(p))continue;
      const t=p.id===Clock.first?s:partyContext(s,p),owner=t.activeQuest?.cargoOwnerId;
      for(const id of t.selected){
        const c=s.characters[id];
        if(c.roadPoison&&c.hp>0&&(owner?owner===id:template(id).job==='job_porter'))
          limit=Math.min(limit,Math.ceil(c.hp/poisonRate(c)));
      }
    }
    return limit;
  }
  function applyRoadPoison(s,elapsed,dispatched){
    const start=s.worldTime,owner=s.activeQuest?.cargoOwnerId;
    let lostCarrier=false;
    for(const id of s.selected){
      const c=s.characters[id];
      if(!c.roadPoison||c.hp<=0)continue;
      const perHour=poisonRate(c),untilDown=Math.ceil(c.hp/perHour);
      c.hp=Math.max(0,c.hp-elapsed*perHour);
      syncCharacter(s,id);
      if(!c.hp){
        if(template(id).job!=='job_porter')c.rescueUntil??=start+untilDown+12;
        else{
          // No combat clock on a road KO. Count from the actual poison tick,
          // not the end of a multi-hour leg. Never renew an existing timer.
          if(owner||dispatched)startRescue(c,start+untilDown);
          if(!owner||owner===id)lostCarrier=true;
        }
      }
    }
    return lostCarrier;
  }
  function advanceRoadHours(s,hours,advanceWorld=tickWorld){
    s.hours+=hours;
    // Deployment projects a leg already paid for by the shared clock.
    const owner=s.activeQuest?.cargoOwnerId;
    const lostCarrier=!dispatchFields.has(s)&&applyRoadPoison(s,hours,false);
    advanceWorld(s,hours);
    if(lostCarrier){
      if(s.playerProfile?.created&&s.selected.every(id=>s.characters[id].hp===0))return endPlayerJourney(s);
      const failed=rollbackFailure(s,'街道の毒でポーターが戦闘不能になった。','porter');
      if(owner&&failed)Object.assign(s.result,{freightFailed:true,battleWon:false,battleGold:0,battleXp:0});
      return failed;
    }
    if(rescueExpiredForPlayer(s))return endPlayerJourney(s);
    return false;
  }
  const roadPassages=[
    {id:'ford',label:'浅瀬の飛び石を渡る',job:'job_scout',role:'スカウト',stat:'speed',ability:'SPD',min:16},
    {id:'marker',label:'旧街道の道標を読む',job:'job_mage',role:'魔法使い',stat:'int',ability:'INT',min:12},
    {id:'timber',label:'倒木をどけて進む',job:'job_warrior',role:'戦士',stat:'str',ability:'STR',min:14}
  ];
  function roadPassage(s,costs,destination,stage){
    const crossing=East.crossing(s,stats,displayName,costs,stage,destination);
    if(crossing)return crossing;
    if(s.activeQuest||!['town','road'].includes(s.phase)||s.journey?.returning||
       [outpost.id,relay.id].includes(s.location))return null;
    const locationIndex=locations.findIndex(place=>place.id===destination);
    if(locationIndex<0)return null;
    const event=roadPassages[(locationIndex+stage)%roadPassages.length];
    const guide=s.selected.find(id=>{
      const member=s.characters[id];
      return member.hp>0&&(template(id).job===event.job||stats(member)[event.stat]>=event.min);
    });
    return {id:event.id,label:event.label,requirement:event.role+' または '+event.ability+' '+event.min+'以上',
      guide:guide?displayName(s,guide):null,hours:costs.safe-1};
  }
  function roadConditions(s,cost,route){
    const arrival=s.worldTime+cost,hour=arrival%24;
    const weather=['clear','fog','clear','storm'][Math.floor(arrival/6)%4];
    const elite=s.difficulty==='hard'&&!s.activeQuest&&!s.tutorial?.active&&!s.journey.returning&&!s.journey.banditAmbush&&s.journey.stage===0&&route==='short';
    const j=s.journey;
    const rates=!dispatchFields.has(s)&&!j.returning&&!j.banditAmbush&&Encounters.rates(s,s.activeQuest);
    return {arrival,night:hour<6||hour>=18,weather,elite,
      ...(rates?{encounterPercent:rates[route],battleHours:1}:{})};
  }
  // Optional, slot-pinned second leg. The desk pays for movement on its own clock.
  const forkId=q=>'road:'+Clock.first+':'+q.id+':'+q.token+':1';
  const northJob=(s,q)=>s.roadChoiceTrial==='north-v1'&&q&&/^astaris-north-\d+-[01]$/.test(q.id)&&
    q.from==='astaris'&&q.to==='north'&&q.rewardRevision===1&&q.rewardType==='money'&&q.weight>0&&
    !q.scenario&&!q.eventId&&!q.dispatchIntro;
  function northFork(s){
    const q=s.activeQuest,j=s.journey;
    if(!northJob(s,q)||q.roadDecision||s.phase!=='road'||j?.phase!=='road'||j.stage!==1||
       j.origin!==q.from||j.destination!==q.to||j.token!==q.token||j.campCareTrial||Field.select(s,j)===null||
       s.dispatch?.parties.length!==1||s.dispatch.encounter||s.dispatch.rescue||dispatchFields.has(s)||
       waiting(s)||inventoryOverflow(s).length||!Cargo.aboard(s))return null;
    const members=s.selected.filter(id=>bondParticipant(s,id));
    if(members.length<2||!members.includes(q.cargoOwnerId))return null;
    const eventId=forkId(q),costs=routeCosts(s);
    const descriptor=roadChoiceEvent(s,{eventId,squadMemberIds:members,weather:s.roadWeather||'clear'});
    const choices=descriptor.choices.map(option=>{
      const routes={};
      for(const route of ['short','safe']){
        const moveHours=costs[route]+option.hoursDelta;
        if(waiting(s,moveHours))continue;
        const conditions=roadConditions(s,moveHours,route);
        const withBattle=routeForecast(s,route,option.hoursDelta);
        const withoutBattle=conditions.encounterPercent===undefined?null:routeForecast(s,route,option.hoursDelta-1);
        routes[route]={moveHours,conditions,withBattle,withoutBattle};
      }
      return {...option,routes};
    });
    if(!choices.every(c=>Object.keys(c.routes).length))return null;
    const key=createHash('sha256').update(JSON.stringify([inventoryToken(s),eventId,members,choices])).digest('hex');
    return {...descriptor,choices,key,partyId:Clock.first,questToken:q.token,stage:j.stage,members,deliveryXp:completionXp(s,q),
      condition:'納品時にも同行し生存する参加者に追加EXP、対象者同士に絆。撤退・失敗時はなし。'};
  }
  function travelWithChoice(s,key,choice,route){
    const fork=northFork(s);
    if(!fork||key!==fork.key||!['short','safe'].includes(route))return false;
    const option=fork.choices.find(c=>c.id===choice);
    if(!option?.routes[route])return false;
    const {eventId,partyId,questToken,stage,members}=fork;
    return travelLeg(s,route,Math.random,tickWorld,{eventId,partyId,questToken,stage,members,choice,route},option.hoursDelta);
  }
  function travel(s,choice,random=Math.random,advanceWorld=tickWorld){
    return travelLeg(s,choice,random,advanceWorld);
  }
  function travelLeg(s,choice,random,advanceWorld,decision=null,hoursDelta=0) {
    if(waiting(s))return false;
    if(inventoryOverflow(s).length)return false;
    if(s.phase!=='road'||s.journey?.phase!=='road'||typeof choice!=='string'||typeof random!=='function'||typeof advanceWorld!=='function')return false;
    const costs=routeCosts(s),crisis=crateCrisisQuote(s,costs);
    const passage=roadPassage(s,costs,s.journey.destination,s.journey.stage);
    if(!['short','safe','treat'].includes(choice)&&!(passage?.guide&&choice===passage.id))return false;
    if(choice==='treat'&&(!crisis?.owner||crisis.hp===crisis.max))return false;
    const wading=choice==='short'&&passage?.id==='brace';
    if(wading&&!passage.canWade)return false;
    const guided=choice===passage?.id;
    const route=guided?'safe':choice==='treat'?'short':choice;
    if(signalQuest(s.activeQuest)&&route!=='short')return false;
    const j=s.journey,encounterStage=j.returning?0:j.stage,count=patrolSize(encounterStage,route);
    if(j.returning&&route!==j.outboundRoute)return false;
    const field=crisis||westPassWatch(s)&&route==='short'?null:Field.select(s,j);
    const draw=()=>{
      const n=random();
      if(!Number.isFinite(n)||n<0||n>=1)throw new Error('Random value out of range');
      return n;
    };
    const patrol=j.banditAmbush&&!j.returning;
    const ambush=patrol&&j.stage===1&&route==='short';
    let enemies,appearanceRolls,potionCarrier=-1;
    try{
      enemies=field!==null?Field.patrol(field,count):fixedPatrol(s,j,route,crisis)||J.randomEnemies(count,draw);
      if(encounterStage===1&&enemies.length)potionCarrier=ambush?0:Math.floor(draw()*enemies.length);
      appearanceRolls=enemies.map(draw);
    }catch(e){return false;}
    if(sluiceEncounter(s,j)){
      const guards=route==='short'?['archer','guard','scout','mage']:['guard','archer','mage'];
      enemies=guards.slice(0,count);
    }
    const avoid=skipsBattle(s,j.stage,route);
    const cost=guided?passage.hours:choice==='treat'?crisis.treatMove:costs[route]+hoursDelta;
    if(waiting(s,cost))return false;
    const conditions=roadConditions(s,cost,route);
    if(!J.travel(s.journey,route,cost))return false;
    if(decision){
      s.activeQuest.roadDecision=decision;
      note(s,decision.choice==='speed'?'北街道を急いだ。移動を'+(-hoursDelta)+'時間短縮。':'北街道で隊を整えた。納品時に同行生存者へ育成加算。');
    }
    if(wading){
      s.characters[s.activeQuest.cargoOwnerId].hp-=5;
      note(s,passage.carrier+'が渡河。HP−5。');
    }
    if(guided&&choice==='brace')note(s,passage.guide+'が綱を張り、消耗を防いだ。');
    else if(guided)note(s,passage.guide+'の案内で「'+passage.label+'」。川沿いの道を1時間短縮。');
    if(crisis){
      const q=s.activeQuest;
      q.crateChoice=choice;
      if(choice==='treat'){
        const owner=s.characters[crisis.owner];
        owner.inventory=I.remove(owner.inventory,'potion',1);
        s.characters[q.crateGuard].hp=crisis.healed;
        syncCharacter(s,q.crateGuard);invalidateInventory(s);
        recordCrateSupply(q,'potion',1);
        note(s,crisis.name+'にポーションを1個使用。HP '+crisis.hp+'→'+crisis.healed+'。');
      }
    }
    if(j.stage===0)j.outboundRoute=route;
    if(advanceRoadHours(s,cost,advanceWorld))return true;
    if(reconQuest(s.activeQuest)&&enemies.length===0){
      j.stage=1;j.phase=s.phase='camp';note(s,'見張りに気づかれず、手前の見張り跡を調べた。');return true;
    }
    if(conditions.encounterPercent!==undefined&&!Encounters.occurs(
        Encounters.roll(s.roadTrial,Clock.first,j.token,j.origin,j.destination,j.stage),conditions.encounterPercent)){
      j.party=s.selected.map(id=>{
        const c=s.characters[id],st=stats(c);
        return {...template(id),name:displayName(s,id),hp:c.hp,mp:c.mp,max:st.max,maxMp:st.maxMp};
      });
      j.stage++;j.rested=false;j.phase=j.stage===1?'camp':'delivery';
      s.battle=null;s.phase=j.stage===1?'camp':'arrival';
      const line=j.stage+'区間目：敵と遭遇せず通過。';
      j.history.push(line);note(s,line);return true;
    }
    if(avoid){
      j.stage=2;j.rested=false;j.phase='delivery';
      s.battle=null;s.phase='arrival';
      const path=route==='short'?'峠の近道':'川沿いの迂回路';
      j.history.push('2区間：'+path+'を進み、戦闘を避けて目的地付近へ到着した。');
      note(s,'2区間目：'+path+'で戦闘を避け、目的地付近へ到達しました。');
      return true;
    }
    if(conditions.elite)potionCarrier=0;
    // The travelling roster can exceed the field limit. Keep the cargo with
    // its actual owner even after changing the owner between encounters.
    const owner=s.activeQuest?.cargoOwnerId;
    if(owner&&s.selected.includes(owner)&&!battleIds(s).includes(owner)){
      const field=[...battleIds(s)];
      if(field.length===BATTLE_LIMIT)field.splice(field.findLastIndex(id=>!isPlayer(s,id)),1);
      s.battleSelected=[...field,owner];
    }
    // Only new campaign encounters adopt AP2. Restored battles keep their own rules.
    const apTrial=typeof process==='undefined'?2:(process.env.NATIVE5525_AP_TRIAL??2);
    const ids=battleIds(s),b=B.create({apTrial,ally:ids,enemy:enemies,strongEnemy:potionCarrier,appearanceRolls,formation:j.formation,formationVersion:3,formationBasis:'porter_relative',
      potions:inventoryTotals(s,ids).potion,ethers:inventoryTotals(s,ids).ether,enemyPotions:0,deployment:true});
    b.itemInventories=Object.fromEntries(ids.map(id=>[id,Object.fromEntries(items.map(item=>[item.id,I.count(s.characters[id].inventory,item.id)]))]));
    const preset=deploymentPreset(ids,j.formation,field!==null);for(const u of b.units.filter(u=>u.side==='ally')){u.pos=preset.units.find(p=>p.id===u.id).pos;u.name=displayName(s,u.id);if(u.id===s.registeredMember?.id)u.voiceKey=s.registeredMember.voiceKey;}
    applyAllyEquipment(s,b);
    const carrier=b.units.find(u=>u.id===s.activeQuest?.cargoOwnerId);
    if(carrier){b.cargoOwnerId=carrier.id;carrier.carriesFreight=true;}
    if(s.activeQuest?.linkupQualityGuard&&!s.activeQuest?.linkupQualityGuardUsed)b.linkupQualityGuard=true;

    Object.assign(b,{difficulty:s.difficulty??'normal',weather:conditions.weather,night:conditions.night,arrival:conditions.arrival});
    b.campaignToken=j.token;b.campaignStage=j.stage;b.commandGauge=0;
    if(j.stage===1&&!j.returning&&!j.banditAmbush&&!patrol&&!fieldQuest(s.activeQuest)&&!reconQuest(s.activeQuest)&&!sluiceEncounter(s,j)&&!crisis){
      const caster=b.units.find(u=>u.side==='enemy'&&u.job==='job_mage')||b.units.find(u=>u.side==='enemy'&&u.rank==='strong');
      if(caster){
        b.roadCaster=caster.id;
        // The southern fork is exposed on one bank. Telegraph the same cells before and after deployment.
        if(j.destination==='south')b.bankVolley=[43,44,45];
      }
    }
    if(rescueQuest(s.activeQuest)){
      // The longer river approach keeps the ranged patrol away from the lower lane.
      if(rescueDetour(s)&&route==='safe')b.units.find(u=>u.id==='enemy-archer').pos=9;
      b.rescue={pickup:27,burden:RESCUE_BURDEN,carried:false};
      b.deploymentHint='ポーターで運び屋（列7・行2）を迎え、左端へ戻ろう。搬送中はWt＋6。';
      b.log=[b.deploymentHint];
    }
    if(bridgeQuest(s.activeQuest)){
      b.defense={anchor:24,turnsLeft:3};
      for(const [id,name,pos] of [['enemy-guard','橋壊しの破城役',35],['enemy-archer','見張りの弓手',16],['enemy-scout','鉤引きの崩し役',36]]){
        Object.assign(b.units.find(u=>u.id===id),{name,pos});
      }
      b.units.find(u=>u.id==='enemy-scout').bridgeHook=true;
      b.deploymentHint='鉤引き役は支柱の右2マスから守り役を引く。引き先を塞ぐか踏み靴で守り、ポーターの3手番をしのごう。';
    }
    if(signalQuest(s.activeQuest)||(reconQuest(s.activeQuest)&&j.stage===0&&route==='short')){
      const medic=b.units.find(u=>u.id==='enemy-mage');
      b.reconMedicId=medic.id;
      Object.assign(medic,{name:'見張りの衛生兵',pos:26,mp:B.skillCost(medic)});
      if(!signalQuest(s.activeQuest))b.units.find(u=>u.id==='enemy-scout').pos=25;
      b.deploymentHint='衛生兵は2マス以内の仲間がHPを30以上失うと、一度だけ最大60回復する。';
      b.log.push(b.deploymentHint);
    }
    if(reconQuest(s.activeQuest)&&j.stage===1&&route==='short'){
      const bearer=b.units.find(u=>u.id==='enemy-archer');
      b.standardBearerId=bearer.id;
      bearer.name='旗持ち（仮）';bearer.pos=35;
      b.deploymentHint='旗持ちが健在なら、上下左右の敵は物理DEF＋4。旗持ちを倒すか、敵を引き離そう。';
      b.log.push(b.deploymentHint);
    }
    if(patrol){
      for(const u of b.units){
        if(u.id==='enemy-archer')u.name='見張りの弓手';
        if(u.id==='enemy-scout')u.name='切り込みの斥候';
      }
    }
    if(patrol&&j.stage===0&&route==='short'){
      b.units.find(u=>u.id==='enemy-scout').pos=26;
      b.deploymentHint='斥候とポーターが同じ横列なら、間に護衛を置くとポーターへの直線奇襲を防げます。';
      b.log.push(b.deploymentHint);
    }
    if(ambush){
      const chief=b.units.find(u=>u.id==='enemy-guard');
      appearances.assign(chief,appearances.candidates(chief,'strong').find(row=>row.portraitKey==='warrior-human-male-e101'));
      chief.name='山賊の頭目ガンザ';
      b.banditChiefId=chief.id;
      b.log.push('ガンザが街道を封鎖した。頭目が立っている間は敵陣最奥に着いても突破できない。');
    }
    applyEnemyLoadouts(b,potionCarrier);
    if(signalQuest(s.activeQuest)){
      const target=b.units.find(u=>u.id==='enemy-archer');
      b.beacon={targetId:target.id,rope:49,turns:0,cut:false};
      // Leave enough opening time for two ordinary bows to overcome the medic's one heal.
      Object.assign(target,{name:'狼煙の合図役',pos:27,next:32});
      b.units.find(u=>u.id===b.reconMedicId).pos=38;
      b.units.find(u=>u.id==='enemy-guard').pos=47;
      b.deploymentHint='合図役の第3手番で着火。合図役を倒すか、吊り索の上下左右から切る。';
      b.log=[b.deploymentHint];
    }
    if(bountyQuest(s.activeQuest)){
      const target=b.units.find(u=>u.side==='enemy');
      b.bounty={targetId:target.id,net:17,exit:8};
      // The open lane passes the rope side of the net; blocking it lets the hammer cover the detour.
      Object.assign(target,{pos:28,name:'逃げ足の印判屋',next:21});
      b.deploymentHint='槌で網へ押すか、鉤縄で網越しに引けば捕縛。出口に着く前なら撃破もできる。';
      b.log=[b.deploymentHint];
    }
    if(sluiceEncounter(s,j)){
      b.sluice={...sluiceLayout(j),open:false};
      const lead=b.units.find(u=>u.side==='enemy');
      const post=route==='short'?16:36;
      const other=b.units.find(u=>u.pos===post && u!==lead);
      if(other)other.pos=lead.pos;
      lead.pos=post;
      lead.name=route==='short'?'離列狙いの射手':'巻上機の番人';
      b.log.push(route==='short'?'峠の射手は陣形マスを離れた守護者を狙う。':'川の番人は巻上機へ向かう。先に押さえたい。');
      if(j.stage===0 && route==='safe')b.log.push('番小屋の見習いを舟ごと引き出した。「次の岸で待ってます！」');
      if(j.stage===1 && j.outboundRoute==='safe'){
        const blocker=b.units.find(u=>u.side==='enemy' && u.pos===b.sluice.exit);
        if(blocker)blocker.pos=9;
        b.log.push('番小屋で助けた見習いが櫂を上げた。手前の岸に舟が着く。');
      }
    }
    if(route==='short'&&westPassWatch(s)){
      const lookout=b.units.find(u=>u.side==='enemy'&&u.pos===36);
      if(lookout&&!b.units.some(u=>u.pos===46)){
        lookout.pos=46;
        b.deploymentHint='下端の列6に見張り。護衛を近くに置くか、内側へ回ろう。';
        b.log.push(b.deploymentHint);
      }
    }
    if(field!==null)Field.install(b,field);
    b.deploymentInitial=b.units.filter(u=>u.side==='ally').map(u=>({id:u.id,pos:u.pos}));
    s.battle=b;j.phase='deployment';s.phase='deployment';note(s,`${j.stage+1}区間目：${route==='short'?'近道':'迂回'}で遭遇。`);return true;
  }
  function deploy(s,id,pos) {return s.phase==='deployment'&&!!s.battle&&B.deploy(s.battle,id,pos);}
  // Membership changes are preparation-only. Build the candidate first; rejected drops
  // must not change inventories, formation, history, or the saved party selection.
  function deployment_assign(s,id,pos) {
    if(s.phase!=='deployment'||!s.battle?.deploying||!s.selected.includes(id))return false;
    const b=s.battle,current=b.units.filter(u=>u.side==='ally'),old=current.find(u=>u.id===id);
    const canDeployEnemySide=uid=>{
      if(b.beacon)return false;
      const deployed=current.find(u=>u.id===uid);
      return deployed?deployed.canDeployEnemySide===true:stats(s.characters[uid]).effects.includes('skill_invasion');
    };
    if(pos!==null&&(!Number.isInteger(pos)||pos<0||pos>=50||B.boardOf(pos)==='enemy'&&!canDeployEnemySide(id)))return false;
    if(old&&pos!==null)return B.deploy(b,id,pos);
    if(!old&&(pos===null||s.characters[id].hp<=0))return false;
    const occupant=pos===null?null:b.units.find(u=>u.hp>0&&u.pos===pos);
    if(occupant&&(occupant.side!=='ally'||B.boardOf(pos)==='enemy'&&!occupant.canDeployEnemySide))return false;
    if(!old&&!occupant&&current.length>=BATTLE_LIMIT)return false;
    const ids=current.filter(u=>u.id!==id&&u.id!==occupant?.id).map(u=>u.id);
    let added=null;
    if(!old){
      const candidate=B.create({ally:[id],enemy:[],deployment:true});applyAllyEquipment(s,candidate);
      added=candidate.units[0];added.pos=pos;ids.push(id);
    }
    const owner=s.activeQuest?.cargoOwnerId;
    if(owner&&current.some(u=>u.id===owner)&&!ids.includes(owner))return false;
    if(added&&id===owner){b.cargoOwnerId=id;added.carriesFreight=true;}
    const preset=deploymentPreset(ids,s.journey.formation,!!b.field);
    b.units=[...current.filter(u=>ids.includes(u.id)),...(added?[added]:[]),...b.units.filter(u=>u.side==='enemy')];
    // The tie breaker includes the member index. A newly created singleton has
    // index zero, so canonicalize every participant after membership edits.
    for(const u of b.units.filter(u=>u.side==='ally'))u.tie=preset.units.find(p=>p.id===u.id).tie;
    s.battleSelected=ids;
    b.itemInventories=Object.fromEntries(ids.map(uid=>[uid,b.itemInventories[uid]??Object.fromEntries(items.map(item=>[item.id,I.count(s.characters[uid].inventory,item.id)]))]));
    b.potions.ally=ids.reduce((n,uid)=>n+b.itemInventories[uid].potion,0);
    b.ethers=ids.reduce((n,uid)=>n+b.itemInventories[uid].ether,0);
    b.deploymentInitial=preset.units.map(u=>({id:u.id,pos:u.pos}));
    return true;
  }
  function chooseFormation(s,kind) {
    if(s.phase!=='deployment'||!s.battle||!['convoy','flank'].includes(kind))return false;
    const preset=deploymentPreset(battleIds(s),kind,!!s.battle.field);
    s.battle.formationVersion=3;s.battle.formationBasis='porter_relative';s.battle.formationKind=kind;s.journey.formation=kind;
    s.battle.deploymentInitial=preset.units.map(u=>({id:u.id,pos:u.pos}));
    return !s.battle.field||deployment_reset(s);
  }
  function deployment_reset(s) {
    if(s.phase!=='deployment'||!s.battle)return false;
    for(const p of s.battle.deploymentInitial)s.battle.units.find(u=>u.id===p.id).pos=p.pos;return true;
  }
  const dispatchFields=new WeakSet();
  function canBegin(s){
    const owner=s.activeQuest?.cargoOwnerId;
    if(owner&&s.selected.includes(owner)&&!s.battle?.units.some(u=>u.id===owner&&u.carriesFreight&&u.hp>0))return false;
    return s.phase==='deployment'&&s.battle?.units.some(u=>u.side==='ally'&&u.hp>0&&(!(s.battle.defense||s.battle.rescue)||u.job==='job_porter'))&&(dispatchFields.has(s)?validField(s):validate(s).ok);
  }
  function begin(s) {if(waiting(s)||!canBegin(s)||!B.begin(s.battle))return false;s.phase='battle';s.journey.phase='battle';return true;}
  function act(s,kind,target,endTurn=false) {
    if(s.phase!=='battle'||!s.battle)return false;
    const accepted=B.act(s.battle,kind,target,Math.random,endTurn);
    if(accepted&&(kind==='action_item'||kind==='action_ether'))recordCrateSupply(s.activeQuest,kind==='action_item'?'potion':'ether',1);
    if(accepted&&!s.battle.defense&&s.battle.resultKind==='annihilation'&&!s.battle.failure)s.battle.result='勝利！ 街道を切り抜けた。';
    return accepted;
  }
  // The first delivery can bring forward part of the protagonist's Lv2–3
  // budget. No bonus EXP, skill points or permanent extra stats.
  const PRACTICE_LIMIT=3;
  function earnedPoints(s,id,level){
    const early=s.openingPractice&&s.playerProfile?.memberId===id;
    return Math.max((level-1)*2,early?PRACTICE_LIMIT:0);
  }
  function practiceOffer(s,id){
    if(s.phase!=='town'||s.location!=='astaris'||s.activeQuest||s.difficulty==='hard'||
        !Context.firstHome(s)||s.openingPractice||
        !s.playerProfile?.firstLife||s.playerProfile.memberId!==id||!s.selected.includes(id))return 0;
    const c=s.characters[id];
    return c.hp>0?Math.max(0,PRACTICE_LIMIT-earnedPoints(s,id,c.level)):0;
  }
  function gainCompletionXp(s,q,amount){
    if(!amount)return null;
    // Only the new completion grant is survivor-only. Keep legacy contracts,
    // dedicated EXP jobs and battle rewards on their original recipient rules.
    const living=s.balanceRevision===1&&completionXp(s,q)>0;
    const recipients=living?s.selected.filter(id=>s.characters[id].hp>0):s.selected;
    gainXp(s,amount,recipients);
    return living?recipients:null;
  }
  function gainXp(s,amount,recipients=s.selected) {
    // Legacy team xp/level fields are retained only for save compatibility.
    // Rewards apply exactly once to the current travelling characters.
    for(const id of recipients){const c=s.characters[id],old=c.level;if(expired(s,c))continue;c.xp+=amount;c.level=1+Math.floor(c.xp/100);c.statPoints+=earnedPoints(s,id,c.level)-earnedPoints(s,id,old);c.skillPoints+=c.level-old;}
  }
  function restoreBeforeTrip(s){
    const old=clone(s.rollback);
    // A local retreat cannot rewind another party or replay its decisions.
    if(s.dispatch){
      old.dispatch=clone(s.dispatch);
      if(s.emmaReceipts)old.emmaReceipts=clone(s.emmaReceipts);
      const others=new Set(s.dispatch.parties.slice(1).flatMap(p=>p.selected));
      if(old.silverLots||s.silverLots){
        old.silverLots=[...(old.silverLots||[]).filter(l=>!others.has(l.ownerId)),
          ...clone((s.silverLots||[]).filter(l=>others.has(l.ownerId)))];
      }
      for(const p of s.dispatch.parties.slice(1)){
        for(const id of p.selected)old.characters[id]=clone(s.characters[id]);
      }
    }
    old.worldTime=s.worldTime;old.standaloneEvents=clone(s.standaloneEvents);
    const fees=s.guildCostsSinceRollback||0;
    if(s.buriedRecruitIds)old.buriedRecruitIds=[...s.buriedRecruitIds];
    // Time and funerals are permanent even when a failed trip restores its cargo and rewards.
    for(const [id,c] of Object.entries(s.characters)){
      const prior=old.characters[id];
      if(c.buried){
        old.characters[id]=clone(c);
        old.selected=old.selected.filter(member=>member!==id);
        if(old.battleSelected)old.battleSelected=old.battleSelected.filter(member=>member!==id);
      }else if(c.rescueUntil!==undefined){
        prior.hp=0;prior.rescueUntil=c.rescueUntil;if(c.rescueExclusive)prior.rescueExclusive=true;
        if(s.selected.includes(id)&&!old.selected.includes(id))old.selected=[...s.selected];
      }else if(prior.rescueUntil!==undefined&&c.hp>0){
        delete prior.rescueUntil;delete prior.rescueExclusive;prior.hp=Math.min(c.hp,stats(prior).max);
      }
    }
    if(!old.selected.length)old.selected=[...s.selected];
    if(s.contractRenewals)old.contractRenewals=Object.fromEntries(Clock.members(old).filter(id=>!isPlayer(old,id)&&!expired(old,old.characters[id])).map(id=>[id,s.contractRenewals[id]??old.worldTime+24]));
    if(old.battleSelected)old.battleSelected=old.battleSelected.filter(id=>old.selected.includes(id));
    if(fees)chargeGuild(old,fees,true);
    for(const key of Object.keys(s))delete s[key];
    Object.assign(s,old);
  }
  function startRescue(c,endHour){
    if(c.rescueUntil===undefined){c.rescueUntil=endHour+24;c.rescueExclusive=true;}
  }
  function recordCasualties(s,endHour){
    for(const ally of s.battle?.units||[]){
      if(ally.side!=='ally'||ally.hp>0)continue;
      const c=s.characters[ally.id];
      c.hp=0;
      startRescue(c,endHour);
    }
  }
  function rollbackFailure(s,reason,ending) {
    recordCasualties(s,s.worldTime);
    const failedQuest=s.activeQuest,freightFailed=s.battle?.freightFailed;
    const failedTrip={origin:s.journey.origin,destination:s.journey.destination,hours:s.journey.hours};
    const crateReport=failedQuest?.id===repairCrateId?{quest:failedQuest.name,hours:(failedQuest.elapsedHours||0)+failedTrip.hours,workDetail:crateTripDetail(s,failedQuest,false)}:null;
    const failedEvent=s.activeQuest?.eventId;
    restoreBeforeTrip(s);
    if(failedEvent&&s.standaloneEvents.events[failedEvent]?.status==='accepted')s.standaloneEvents.events[failedEvent].status='available';syncWorld(s);
    invalidateInventory(s);
    s.phase='result';s.result={outcome:'failed',reason,restored:true,trip:failedTrip,gold:0,xp:0};
    if(freightFailed)Object.assign(s.result,{freightFailed:true,battleWon:false,battleGold:0,battleXp:0});
    if(crateReport)Object.assign(s.result,crateReport);
    if(reconQuest(failedQuest))Object.assign(s.result,{quest:failedQuest.name,scenario:RECON_ID,reason:reason+' 情報を持ち帰れず詰所へ帰還。偵察は再受注できます。'});
    if(fieldQuest(failedQuest))Object.assign(s.result,{quest:failedQuest.name,scenario:failedQuest.id});
    if(failedQuest?.id==='sluice-bell'){
      s.sluiceBellEnded=true;
      Object.assign(s.result,{quest:failedQuest.name},sluiceScene(ending));
    }
    note(s,reason+' 受注／出発前の状態を復元しました。');return true;
  }
  function retreat(s) {
    if(s.phase==='town'&&signalQuest(s.activeQuest)){
      s.activeQuest=null;s.rollback=null;delete s.guildCostsSinceRollback;note(s,'狼煙の依頼を取り下げた。');return true;
    }
    const b=s.battle,j=s.journey;
    if(!['battle','deployment'].includes(s.phase)||!b||b.result||!j||!s.rollback||b.campaignToken!==j.token||b.campaignStage!==j.stage)return false;
    if(s.phase==='deployment'&&s.activeQuest?.id==='sluice-bell')return false;
    return rollbackFailure(s,'戦闘から撤退しました。','retreat');
  }
  function playerLost(s) {
    if(!s.playerProfile?.created||s.battle?.resultKind!=='defeat'||!s.selected.includes(s.playerProfile.memberId))return false;
    const hp=id=>s.battle.units.find(u=>u.side==='ally'&&u.id===id)?.hp??s.characters[id].hp;
    return hp(s.playerProfile.memberId)<=0&&s.selected.every(id=>hp(id)<=0);
  }
  function endPlayerJourney(s){
    if(s.activeQuest?.cargoItemId)delete s.characters[s.activeQuest.cargoOwnerId].inventory[s.activeQuest.cargoItemId];
    invalidateInventory(s);
    s.result={outcome:'failed',firstDeath:true,playerDeath:true,reason:s.playerProfile.name+'は旅の途中で命を落とした。',gold:0,xp:0};
    s.phase='result';s.activeQuest=null;s.rollback=null;s.journey=null;s.battle=null;
    return true;
  }
  function rescueExpiredForPlayer(s){
    return s.playerProfile?.created&&expired(s,s.characters[s.playerProfile.memberId]);
  }
  function settleFreight(s,b){
    const q=s.activeQuest;
    if(!q?.cargoItemId)return;
    if(b.freightHits)q.freightHits=(q.freightHits||0)+b.freightHits;
    if(b.freightRepaired)q.freightRepairs=(q.freightRepairs||0)+1;
    if(b.linkupQualityGuardUsed){
      q.linkupQualityGuard=false;
      q.linkupQualityGuardUsed=true;
    }
    if(b.freightHit){
      if(q.linkupQualityGuard&&!q.linkupQualityGuardUsed){
        q.linkupQualityGuard=false;
        q.linkupQualityGuardUsed=true;
        note(s,'連結の荷守り：荷傷みを1回軽減（品質S保護）。');
      }else{
        q.impacted=true;
      }
    }
  }
  function finishBattle(s) {
    const b=s.battle,j=s.journey;
    if(s.phase!=='battle'||!b?.result||!j||b.campaignToken!==j.token||b.campaignStage!==j.stage)return false;
    if(b.resultKind==='signal_lit'&&B.beaconOutcome(b)==='signal_lit')return rollbackFailure(s,'合図役が狼煙を上げ、避難路を知られた。報酬なし。','escape');
    const allies=b.units.filter(u=>u.side==='ally'),failed=(!b.cargoOwnerId&&allies.some(u=>u.job==='job_porter'&&u.startedAlive!==false&&u.hp<=0))||allies.every(u=>u.hp<=0)||!!b.failure;
    if(failed){
      if(playerLost(s)){
        for(const ally of allies)s.characters[ally.id].hp=ally.hp;
        return endPlayerJourney(s);
      }
      return rollbackFailure(s,b.rescue?b.result:b.failure==='bridge'?'敵が支柱を破壊した。':'ポーター戦闘不能または護送隊敗北。',allies.every(u=>u.hp<=0)?'defeat':'porter');
    }
    const signal=B.beaconOutcome(b);
    if(b.beacon&&(!signal||signal!==b.resultKind))return false;
    const bounty=b.bounty&&B.bountyOutcome(b);
    if(b.bounty&&(!bounty||bounty!==b.resultKind))return false;
    if(bounty==='bounty_escape')return rollbackFailure(s,'印判屋が逃走。賞金は0G。','escape');
    if(b.rescue&&!B.canBreakThrough(b))return false;
    const defended=b.resultKind==='defense'&&b.defense?.turnsLeft===0&&!B.bridgeBreached(b);
    if(!signal&&!bounty&&!defended&&(b.resultKind==='breakthrough'?!B.canBreakThrough(b):b.units.some(u=>u.side==='enemy'&&u.hp>0)))return false;
    const escort=allies.find(u=>u.hp>0&&u.job!=='job_porter'&&u.hp<s.characters[u.id].hp);
    if(!J.finishBattle(j,b))return false;
    settleFreight(s,b);
    appendSquadBonds(s,allies.filter(u=>u.hp>0&&!s.characters[u.id]?.buried&&!s.buriedRecruitIds?.includes(u.id)).map(u=>u.id),'battle:'+j.token+':'+j.stage,s.activeQuest?s.activeQuest.name+'を共に抜けた':'街道の戦いを共に抜けた');
    // Journey recovery and EXP already apply to all travelling members. Reserve
    // characters retain their own HP/MP and items; only actual participants settle.
    if(s.battleSelected!==undefined)j.party=s.selected.map(id=>{
      const unit=allies.find(u=>u.id===id);if(unit)return clone(unit);
      const t=template(id),c=s.characters[id],st=stats(c);
      return {...t,hp:c.hp,mp:c.mp,max:st.max,maxMp:st.maxMp};
    });
    for(const u of allies){s.characters[u.id].hp=u.hp;s.characters[u.id].mp=u.mp;if(u.roadPoison)s.characters[u.id].roadPoison=true;}
    for(const u of allies)for(const item of items){const count=b.itemInventories[u.id][item.id];if(count)s.characters[u.id].inventory[item.id]=count;else delete s.characters[u.id].inventory[item.id];}
    recordCasualties(s,s.worldTime+1);
    s.hours+=1;const battleWages=commitTime(s,1);
    if(rescueExpiredForPlayer(s))return endPlayerJourney(s);
    if(b.freightFailed||allies.some(u=>u.id===b.cargoOwnerId&&u.hp<=0)){
      const quest=s.activeQuest.name;
      if(!Cargo.consume(s))return false;
      const event=s.standaloneEvents.events[s.activeQuest.eventId];
      if(event?.status==='accepted')event.status='available';
      const sluice=s.activeQuest.id==='sluice-bell';
      if(sluice)s.sluiceBellEnded=true;
      gainXp(s,roadBattleReward.xp);s.gold+=roadBattleReward.gold;settleWages(s);
      s.battle=null;s.activeQuest=null;s.journey=null;s.rollback=null;delete s.guildCostsSinceRollback;
      s.phase='result';s.result={outcome:'failed',quest,freightFailed:true,battleWon:true,
        reason:'戦闘勝利。荷担当が倒れたため配送失敗。',gold:0,xp:0,rp:0,
        battleGold:roadBattleReward.gold,battleXp:roadBattleReward.xp};
      if(sluice)Object.assign(s.result,sluiceScene('porter'));
      invalidateInventory(s);note(s,s.result.reason);return true;
    }
    if(reconQuest(s.activeQuest)){
      s.battle=null;j.phase=s.phase='camp';note(s,j.stage===1?'手前の見張り跡を調べた。':'奥の野営跡を調べた。詰所へ報告しよう。');return true;
    }
    if(b.defense||b.rescue||bounty||signal){
      const q=s.activeQuest;
      const reward=bounty==='bounty_kill'?60:q.reward;
      if(signal){
        s.signalCompleted=true;
        if(['rope_cut','signal_stopped'].includes(signal))s.finalBattleWon=true;
      }
      else if(bounty)s.bountyCompleted=true;
      else if(b.rescue)s.northRescueCompleted=true;
      else s.bridgeDefenseCompleted=true;
      s.completed++;s.boardRound++;
      s.gold+=reward;const wagesPaid=battleWages+settleWages(s);s.partyRP=(s.partyRP||0)+q.xp;
      s.location=j.origin;s.phase='result';
      const xp=completionXp(s,q),xpRecipients=gainCompletionXp(s,q,xp);
      s.result={outcome:'success',scenario:q.id,quest:q.name,location:s.location,hours:j.hours,gold:reward,wagesPaid,...(bounty?{bountyOutcome:bounty}:{}),...(signal?{signalOutcome:signal}:{}),rp:q.xp,xp,...(xpRecipients?{xpRecipients}:{}),restored:false};
      note(s,q.name+'に成功。'+getPlace(s.location).name+'へ帰還し、'+reward+'G・'+q.xp+'RPを受け取りました。');
      if(xp)note(s,'同行者EXP＋'+xp);
      s.activeQuest=null;s.rollback=null;s.journey=null;s.battle=null;return true;
    }
    if(escort&&s.activeQuest)s.activeQuest.escortId=escort.id;
    const runner=B.deliveryPorter(b);
    if(b.resultKind==='breakthrough'&&runner?.carriesFreight&&s.activeQuest){
      s.activeQuest.crewLine=escort
        ?displayName(s,runner.id)+'「'+displayName(s,escort.id)+'、傷は平気？　おかげで荷物を通せたよ」'
        :displayName(s,runner.id)+'「向こう側まで抜けたとき、背中の荷がふっと軽くなったよ」';
    }
    const reward=roadBattleReward;gainXp(s,reward.xp);s.gold+=reward.gold;settleWages(s);
    note(s,`戦闘勝利：戦闘EXP＋${reward.xp}・戦利品${reward.gold}G（配達報酬とは別）。`);
    s.battle=null;s.phase=j.phase==='delivery'?'arrival':j.phase;return true;
  }
  const FOCUS_HP=70;
  function campCare(s) {
    if(s.phase!=='camp'||!s.journey)return null;
    const j=s.journey,units=j.party||[];
    const members=units.map(u=>{
      const after=J.restRecovery(u);
      return {id:u.id,name:displayName(s,u.id),hp:u.hp,max:u.max,mp:u.mp,maxMp:u.maxMp,
        restHp:after.hp,restMp:after.mp,focusHp:u.hp>0?Math.min(u.max,u.hp+FOCUS_HP):0,canFocus:u.hp>0&&u.hp<u.max};
    });
    let reason='';
    if(j.rested)reason='この野営での手当ては終了しました';
    else if(reconQuest(s.activeQuest)||!units.length)reason='この野営では休息できません';
    else if(inventoryOverflow(s).length)reason='所持枠からあふれた品があります';
    const healer=units.find(u=>u.hp>0&&stats(s.characters[u.id]).activeSkills.some(id=>id==='skill_heal'||id==='skill_healing_cross'));
    const holderId=s.selected.find(id=>I.count(s.characters[id].inventory,bandage.id)>0);
    const bandages=s.selected.reduce((n,id)=>n+I.count(s.characters[id].inventory,bandage.id),0);
    const focusReason=reason||(!healer?skills.skill_heal+'か'+skills.skill_healing_cross+'を使える隊員が必要です':!holderId?'この隊に包帯がありません':
      !members.some(m=>m.canFocus)?'手当てできる負傷者がいません':'');
    const onward=forecast(s,'short');
    const rescue=s.selected.filter(id=>s.characters[id].hp===0&&s.characters[id].rescueUntil!==undefined&&!expired(s,s.characters[id]))
      .map(id=>({name:displayName(s,id),isPlayer:isPlayer(s,id),until:s.characters[id].rescueUntil,rescueExclusive:!!s.characters[id].rescueExclusive}));
    function remainingAfter(duration,consume){
      function estimates(state){
        const costs=routeCosts(state);
        return {remainingHours:remainingHours(state,costs,'short'),safeHours:remainingHours(state,costs,'safe')};
      }
      if(!consume&&!rescue.some(c=>c.rescueExclusive?s.worldTime+duration>=c.until:s.worldTime+duration>c.until))return estimates(s);
      const draft=clone(s);
      if(consume)draft.characters[holderId].inventory=I.remove(draft.characters[holderId].inventory,bandage.id,1);
      tickWorld(draft,duration);
      return estimates(draft);
    }
    const focusHours=1;
    return {members,hours:s.worldTime,...remainingAfter(0,false),
      deadline:onward?.deadline==null?null:s.worldTime+onward.travelRemaining+onward.deadline-onward.hours,
      rescue,rested:j.rested,record:j.rested&&j.campFocusId?displayName(s,j.campFocusId)+'を重点手当て':'全員休息',
      rest:{ok:!reason,reason,duration:2,...remainingAfter(2,false)},
      focus:{hpLimit:FOCUS_HP,healerName:healer?displayName(s,healer.id):'',ok:!focusReason,reason:focusReason,duration:focusHours,...remainingAfter(focusHours,!!holderId&&!focusReason),holderId:holderId??null,holderName:holderId?displayName(s,holderId):'',bandages}};
  }
  function finishCampCare(s,hours) {
    for(const u of s.journey.party){const c=s.characters[u.id];c.hp=u.hp>0?u.hp:0;c.mp=u.mp;}
    advanceRoadHours(s,hours);
    return true;
  }
  function rest(s) {
    if(waiting(s,2))return false;
    if(!campCare(s)?.rest.ok||!J.rest(s.journey))return false;
    delete s.journey.campFocusId;
    if(!finishCampCare(s,2))return false;
    if(!s.journey)return true;
    note(s,'野営で休息（2時間・HP＋60／MP＋2）。');return true;
  }
  function focusCare(s,targetId) {
    if(waiting(s,1))return false;
    const care=campCare(s);
    const target=care?.members.find(m=>m.id===targetId);
    if(!care?.focus.ok||!target?.canFocus)return false;
    const holder=s.characters[care.focus.holderId];
    holder.inventory=I.remove(holder.inventory,bandage.id,1);
    invalidateInventory(s);
    const j=s.journey,u=j.party.find(member=>member.id===targetId);
    u.hp=target.focusHp;
    j.campFocusId=targetId;
    j.careLine=care.focus.healerName+'「包帯は巻いたよ。痛むようなら、すぐに言って」';
    j.hours+=care.focus.duration;
    j.rested=true;
    j.history.push(displayName(s,targetId)+'を重点手当て（'+care.focus.duration+'時間）。');
    if(!finishCampCare(s,care.focus.duration))return false;
    if(s.journey)note(s,displayName(s,targetId)+'を重点手当て（'+care.focus.duration+'時間・包帯1個）。');
    return true;
  }
  function waitForEvent(s,expected=null){
    if(waiting(s))return false;
    const m=recipientMeeting(s);if(!m?.canWait)return false;
    if(expected!==null&&(!expected||typeof expected!=='object'||Object.keys(m.waitExpected).some(k=>expected[k]!==m.waitExpected[k])))return false;
    const hours=m.waitHours;if(waiting(s,hours))return false;
    s.hours+=hours;tickWorld(s,hours);
    if(rescueExpiredForPlayer(s))return endPlayerJourney(s);
    note(s,`行商人の到着予定まで${hours}時間待ちました。`);return true;
  }
  function onward(s) {
    if(waiting(s))return false;
    if(s.phase!=='camp'||s.journey.stage!==1||inventoryOverflow(s).length||!J.onward(s.journey))return false;
    s.phase='road';
    const guard=crateGuardOnLeg(s);
    if(guard&&!s.activeQuest.crateGuard){
      s.activeQuest.crateGuard=guard;
      const c=s.characters[guard];
      c.hp=Math.max(1,c.hp-30);
      syncCharacter(s,guard);
      note(s,'荷車を支えた'+displayName(s,guard)+'が落石で負傷した。峠道に見張りがいる。');
    }
    return true;
  }
  function canTurnBack(s) {
    const j=s.journey;
    if(reconQuest(s.activeQuest))return !!j&&['road','camp'].includes(s.phase)&&j.stage>=1;
    return !!j&&['camp','road'].includes(s.phase)&&j.stage===1&&!j.returning&&['short','safe'].includes(j.outboundRoute||j.route)&&!inventoryOverflow(s).length;
  }
  function turnBack(s,random=Math.random) {
    if(waiting(s))return false;
    if(!canTurnBack(s))return false;
    if(reconQuest(s.activeQuest)){
      const j=s.journey,hours=reconReturnHours(j,routeCosts(s));
      if(waiting(s,hours))return false;
      if(advanceRoadHours(s,hours))return true;
      const gold=s.activeQuest.reward*j.stage/2,rp=s.activeQuest.xp*j.stage/2;
      s.location=j.origin;s.gold+=gold;settleWages(s);s.partyRP=(s.partyRP||0)+rp;
      const xp=completionXp(s,s.activeQuest)*j.stage/2,xpRecipients=gainCompletionXp(s,s.activeQuest,xp);
      s.result={outcome:'success',scenario:RECON_ID,quest:s.activeQuest.name,location:s.location,hours:j.hours+hours,gold,rp,xp,...(xpRecipients?{xpRecipients}:{}),reports:j.stage};
      if(j.stage===2)s.outpostReconFull=true;
      s.outpostReconCompleted=true;s.completed++;s.phase='result';s.activeQuest=null;s.journey=null;s.rollback=null;
      note(s,`詰所に帰還。偵察情報${j.stage}件を報告し、${gold}G・${rp}RPを獲得。`);return true;
    }
    const j=s.journey,old=clone(j),phase=s.phase;
    j.outboundRoute=j.outboundRoute||j.route;j.outboundDestination=j.destination;j.destination=j.origin;j.returning=true;j.phase='road';s.phase='road';
    if(!travel(s,j.outboundRoute,random)){s.journey=old;s.phase=phase;return false;}
    note(s,getPlace(j.origin).name+'へ、通った道を引き返します。');return true;
  }
  function forecast(s,choice){return routeForecast(s,choice);}
  function routeForecast(s,choice,adjustment=null) {
    if(!s.journey||!['road','camp'].includes(s.phase)||!['short','safe','rest','turnBack'].includes(choice))return null;
    if(reconQuest(s.activeQuest))return null;
    if(fieldQuest(s.activeQuest)&&!['short','safe'].includes(choice))return null;
    if(choice==='turnBack'&&!canTurnBack(s))return null;
    const delta=remainingHours(s,routeCosts(s),choice)+(adjustment??0),q=s.activeQuest;
    const f={hours:s.journey.hours+delta,travelRemaining:delta};
    const odds=choice!=='turnBack'&&!s.journey.returning&&!s.journey.banditAmbush&&Encounters.rates(s,q);
    if(odds&&adjustment===null){
      const n=2-s.journey.stage,total=f.hours+(q?.elapsedHours||0);
      f.encounterPercent=odds[choice==='rest'?'short':choice];
      f.minHours=total-n;f.maxHours=total;
    }
    const arrivalLocation=choice==='turnBack'?s.journey.origin:s.journey.destination;
    if(fieldQuest(q))return {...f,reward:q.reward,rp:q.xp,deadline:null,questless:false};
    if(q?.eventId){
      const age=s.worldTime-(q.eventEpoch??s.standaloneEvents.epoch),delta=Math.max(0,f.hours-s.journey.hours),predicted=age+delta,late=predicted>q.deadline;
      const meeting=recipientMeeting(s,q,{age:predicted,location:arrivalLocation,phase:'town'});
      const handoffStop=meeting?meeting.currentStop:q.to;
      const handoffAvailable=meeting?meeting.handoffAvailable:arrivalLocation===q.to&&!late&&Cargo.aboard(s);
      const reward=handoffAvailable?(q.eventId==='wheel'&&late?q.lateReward:q.reward):0;
      const immediate={hours:predicted,worldTime:s.worldTime+delta,handoffAvailable,reward,late,meeting};
      let afterWait=null;
      if(meeting?.canWait){
        const later=recipientMeeting(s,q,{age:meeting.waitUntilAge,location:arrivalLocation,phase:'town'}),laterLate=later.age>q.deadline;
        afterWait={hours:later.age,worldTime:later.worldTime,handoffAvailable:later.handoffAvailable,reward:later.handoffAvailable?(laterLate?q.lateReward:q.reward):0,late:laterLate,meeting:later};
      }
      return {...f,hours:predicted,late,over:Math.max(0,predicted-q.deadline),remaining:Math.max(0,q.deadline-predicted),deadline:q.deadline,reward,scenario:true,willFail:q.eventId==='wheel'?predicted>q.lateDeadline:arrivalLocation===q.to&&late,handoffStop,handoffPhase:meeting?(meeting.state==='in_transit'?'before_arrival':meeting.state):null,handoffAvailable,arrivalLocation,meeting,immediate,afterWait,waitHours:meeting?.canWait?meeting.waitHours:0,questless:false};
    }
    const hours=f.hours+(q?.elapsedHours||0),late=!!q&&hours>q.deadline;
    const rewards=q&&questRewards(q);
    return {...f,hours,late,deadline:q?.deadline??null,remaining:q?Math.max(0,q.deadline-hours):0,over:q?Math.max(0,hours-q.deadline):0,reward:rewards?rewards.base+(late?0:rewards.bonus):0,rp:rewards?rewards.baseRP+(late?0:rewards.bonusRP):0,questless:!q};
  }
  function arrive(s) {
    const j=s.journey;if(s.phase!=='arrival'||!j||j.stage!==2)return false;
    Context.visit(s,j.destination);
    s.location=j.destination;
    if(s.location==='east'&&s.eastThanks){
      note(s,s.eastThanks);
      delete s.eastThanks;
      if(s.rollback)delete s.rollback.eastThanks;
    }
    if(s.activeQuest){
      if(j.careLine)s.activeQuest.careLine=j.careLine;
      s.activeQuest.elapsedHours=(s.activeQuest.elapsedHours||0)+j.hours;
      if(s.activeQuest.eventId==='wheel')refreshWheelQuest(s,s.activeQuest);
      s.journey=null;s.battle=null;s.result=null;s.phase='town';
      note(s,getPlace(s.location).name+'に到着。依頼は未完了です。');return true;
    }
    s.boardRound++;s.phase='result';s.result={outcome:'travel',gold:0,xp:0,hours:j.hours,location:s.location,quest:null,restored:false};
    note(s,'未受注の移動で到着。配達報酬なし。');s.rollback=null;s.battle=null;j.phase='result';return true;
  }
  function settlementText(bill,xp,type,xpRecipients=null){
    const lines=[];
    if(xp)lines.push((xpRecipients?'生存同行者':'各メンバー')+'EXP＋'+xp);
    if(type!=='experience'||bill.paid)lines.push('契約報酬 '+bill.gross+' G');
    if(bill.paid){
      const balance=bill.net<0?'所持金の増減 −'+(-bill.net)+' G':'手取り '+bill.net+' G';
      lines.push('雇用費 −'+bill.paid+' G',balance,'残債 '+bill.remaining+' G');
    }
    return lines.join(' ／ ');
  }
  function completeQuest(s,expected=null){
    const team=s.dispatch?.parties[0];
    if(waiting(s))return false;
    return settleDelivery(s,team,expected);
  }
  function settleDelivery(s,team,expected=null){
    const q=s.activeQuest;
    if(!deliver(s,expected))return false;
    if(team && !s.activeQuest){
      const {gold,xp=0,rp=0,outcome}=s.result;
      team.settlement={quest:q.id,token:q.token,at:s.worldTime,gold,xp,rp,outcome};
      if(s.result.awardDetail)team.settlement.awardDetail=clone(s.result.awardDetail);
      if(s.result.xpRecipients)team.settlement.xpRecipients=[...s.result.xpRecipients];
      if(s.result.emmaWorkshop)team.settlement.emmaWorkshop=clone(s.result.emmaWorkshop);
      if(s.result.freightDetail)team.settlement.freightDetail={...s.result.freightDetail};
      if(s.result.materialReceipt)team.settlement.materialReceipt={...s.result.materialReceipt};
      const delivery=team.pending.find(e=>e.kind==='delivery');
      if(delivery){
        team.settlement.arrivedAt=delivery.at;
        const quality=East.quality(s,q);
        if(quality||s.result.quality)team.settlement.quality=quality||s.result.quality;
      }
    }
    return true;
  }
  function deliver(s,expected){
    const q=s.activeQuest;
    if(s.phase!=='town'||!q)return false;
    const meeting=recipientMeeting(s,q),overdueWheel=!!meeting?.canSettleFailure;
    // A failed contract restores its snapshot; it is not a cargo handoff.
    // Optional confirmation context rejects stale UI actions without changing legacy callers.
    if(expected!==null&&(!overdueWheel||!record(expected)||expected.questToken!==q.token||expected.location!==s.location||expected.worldTime!==s.worldTime))return false;
    if(!overdueWheel&&!Cargo.aboard(s))return false;
    if(parcelQuest(q)&&!q.firstStop){
      if(!relayTowns.includes(s.location))return false;
      q.firstStop=s.location;
      const noteFirst=s.location==='north';
      q.to=noteFirst?'west':'north';q.weight=noteFirst?8:1;
      q.cargo=noteFirst?'染料箱':'注文札';q.reward=noteFirst?parcels.reward:parcelBoxFirstReward;
      q.text=getPlace(s.location).name+'に'+(noteFirst?'注文札':'染料箱')+'を納品済み。'+questText(q);
      invalidateInventory(s);note(s,q.text);return true;
    }
    const age=meeting?meeting.age:q.eventId?worldAge(s,q.eventId):null;
    const handoffLocation=meeting?meeting.currentStop:q.to;
    if(s.location!==handoffLocation&&!overdueWheel)return false;
    if(q.eventId==='wheel'&&age<10)return false;
    const hours=q.elapsedHours||0,late=q.eventId?age>q.deadline:hours>q.deadline;
    const scenarioFailure=!!q.eventId&&(q.eventId==='wheel'?age>q.lateDeadline:late);
    if(scenarioFailure){
      const currentWorld=s.worldTime;
      restoreBeforeTrip(s);s.standaloneEvents.events[q.eventId].status='failed';syncWorld(s);
      s.phase='result';s.result={outcome:'failed',reason:SCENARIO_DEADLINE_REASON,gold:0,xp:0,hours,worldTime:currentWorld,location:s.location,quest:q.name,scenario:q.eventId,restored:true};note(s,`${q.name}は期限を過ぎ、荷物と受注前の状態を戻しました。報酬はありません。`);s.activeQuest=null;s.rollback=null;s.journey=null;s.battle=null;return true;
    }
    const amount=q.eventId==='wheel'&&late?q.lateReward:q.eventId?q.reward:Math.floor(q.reward*(late?.65:1));
    const rewardType=q.rewardType==='experience'?'experience':'money',gold=rewardType==='money'?amount:0;
    const rp=q.rewardRevision===1?(late?Math.min(60,q.xp):q.xp):0;
    const xp=rewardType==='experience'?amount:q.rewardRevision===1?completionXp(s,q):late?60:q.xp;
    // Check the post-handoff slot before committing either half.
    if(q.id===Emma.id&&!Emma.validJob(s,q))return false;
    const material=Silver.isSilver(q),owner=s.characters[q.cargoOwnerId];
    let received;
    if(material){
      if(!Silver.valid(q,northSilver.price)||!owner||owner.hp<=0||owner.inventory[q.cargoItemId]!==1)return false;
      const freed=I.remove(owner.inventory,q.cargoItemId,1);
      if(!freed||!I.canReceive(freed,northSilver.id,1,inventoryCapacity(s,q.cargoOwnerId)))return false;
      received=I.add(freed,northSilver.id,1);
      if(!received)return false;
    }
    if(!Cargo.consume(s))return false;
    if(material)owner.inventory=received;
    invalidateInventory(s);s.gold+=gold;
    const paid=settleWages(s);
    const settlement={gross:gold,paid,net:gold-paid,remaining:s.unpaidWages||0};
    const xpRecipients=gainCompletionXp(s,q,xp);if(rp)s.partyRP=(s.partyRP||0)+rp;s.completed++;s.boardRound++;
    if(parcelQuest(q))s.relayParcelsDelivered=true;
    if(s.playerProfile?.firstLife && q.id==='astaris-east-0-0' && s.boardRound===1)s.firstBandageDelivered=true;
    note(s,'「荷物」を渡しました。'+q.cargo+'を引き渡しました。');
    note(s,`配達完了：${settlementText(settlement,xp,rewardType,xpRecipients)}・RP＋${rp}${late?'（基本報酬）':'（希望条件達成）'}。`);
    if(q.eventId){s.standaloneEvents.events[q.eventId].status=scenarioFailure?'failed':'completed';}
    const resultStory=q.eventId?(q.eventId==='wheel'&&late?q.lateStory:q.successStory):null;
    s.phase='result';s.result={outcome:late?'late':'success',gold,xp,rp,...(xpRecipients?{xpRecipients}:{}),rewardType,settlement,partyRP:s.partyRP||0,hours,worldTime:s.worldTime,location:s.location,quest:q.name,scenario:q.eventId||null,portrait:q.portrait||null,cast:q.cast||[],story:resultStory||null,restored:false};
    if(q.roadDecision){
      const d=q.roadDecision,option=CycleStory.roadChoiceEvent().choices.find(c=>c.id===d.choice);
      const recipients=d.members.filter(id=>s.selected.includes(id)&&bondParticipant(s,id));
      const pairs=option.bondDelta?appendSquadBonds(s,recipients,d.eventId,'北街道で隊を整えた'):0;
      if(option.xpBonus)gainXp(s,option.xpBonus,recipients);
      s.result.roadDecision={...d,recipients,xpEach:option.xpBonus,bondPairs:pairs,hoursDelta:option.hoursDelta};
      if(option.xpBonus&&recipients.length)note(s,'北街道の育成：'+recipients.map(id=>displayName(s,id)).join('、')+' 各＋'+option.xpBonus+' EXP。'+(pairs?'絆＋1（'+pairs+'組）。':''));
    }
    if(material){
      const prior=townCreditOf(s,q.creditTown);
      if(!late)addTownCredit(s,q.creditTown,q.onTimeCredit);
      const receipt={offerId:q.id,questToken:q.token,ownerId:q.cargoOwnerId,itemId:northSilver.id,count:1,
        creditTown:q.creditTown,creditDelta:townCreditOf(s,q.creditTown)-prior};
      s.result.materialReceipt=receipt;
      (s.silverLots??=[]).push({...receipt});
      note(s,q.name+'：北の銀1個を受取。北の信用＋'+receipt.creditDelta);
    }
    Emma.settle(s,q);
    East.settle(s,q,late,hours);
    // Count the grade actually awarded, independently of the deadline.
    if(East.quality(s,q)){
      s.result.quality=q.impacted?'A':'S';
      if(s.result.quality==='S')s.qualitySCount=(s.qualitySCount||0)+1;
      s.result.freightDetail={
        hits:q.freightHits??(q.impacted?null:0),
        repairs:q.freightRepairs||0,
        protected:!!q.linkupQualityGuardUsed
      };
    }
    // Rule: 最終戦勝利（outpost-beacon）後の初回納品便 locks finalDeliveryCompleted,
    // finalDeliveryId, and finalDeliveryResult ONCE ONLY. Later normal deliveries MUST NOT overwrite them.
    if(s.finalBattleWon===true&&!s.finalDeliveryCompleted&&['success','late'].includes(s.result.outcome)){
      const stableId=`${q.id}:${q.token}`;
      s.finalDeliveryCompleted=true;
      s.finalDeliveryId=stableId;
      s.finalDeliveryResult={id:stableId,quest:q.id,name:q.name,outcome:s.result.outcome,quality:s.result.quality??null,hours,deadline:q.deadline,worldTime:s.worldTime};
    }
    appendSquadBonds(s,s.selected.filter(id=>s.characters[id]?.hp>0&&!s.characters[id]?.buried&&!s.buriedRecruitIds?.includes(id)),'quest:'+q.token,q.name+'を共に届けた');
    if(q.id===repairCrateId)s.result.workDetail=crateTripDetail(s,q,true);
    if(q.escortId)s.lastEscortId=q.escortId;
    else if(q.careLine||q.crewLine)delete s.lastEscortId;
    const carrier=q.cargoOwnerId;
    if(q.careLine||q.crewLine)s.result.crewLine=q.careLine||q.crewLine;
    else if(carrier&&s.selected.includes(carrier))s.result.crewLine=displayName(s,carrier)+'「預かった荷物、ちゃんと渡してきたよ」';
    if(q.id==='sluice-bell'){
      s.sluiceBellEnded=true;
      Object.assign(s.result,sluiceScene(late?'late':'onTime'));
    }
    if(q.dispatchIntro){
      s.dispatch.permit={quest:q.id,token:q.token};
      note(s,'第2隊を開放。アスタリスの隊一覧で編成できます。');
    }
    Context.book(s,q,late);
    // Snapshot the actual split, not a future board quote. Character growth
    // on money contracts is independent of the on-time component.
    const terms=questRewards(q),exp=rewardType==='experience';
    const base={gold:exp?0:Math.min(gold,terms.base),rp:Math.min(rp,terms.baseRP),
      xp:exp?Math.min(xp,terms.base):terms.legacyXP?Math.min(60,xp):xp};
    const extra={gold:gold-base.gold,rp:rp-base.rp,xp:xp-base.xp};
    const recipients=xp?(xpRecipients||s.selected).filter(id=>!expired(s,s.characters[id])):[];
    const items=[];
    if(material)items.push({id:northSilver.id,name:'北の銀',count:1,ownerId:carrier,owner:displayName(s,carrier)});
    if(s.result.registrationReward)items.push({id:'registrationBook',name:'登録書',count:1,ownerId:null,owner:'ギルド'});
    s.result.awardDetail={base,extra,recipients:[...recipients],names:recipients.map(id=>displayName(s,id)),items,bill:{...settlement}};
    s.activeQuest=null;s.rollback=null;s.journey=null;s.battle=null;return true;
  }
  function acknowledge(s) {
    if(s.phase!=='result'||s.result?.firstDeath)return false;
    s.phase='town';s.journey=null;s.battle=null;s.result=null;s.activeQuest=null;s.rollback=null;return true;
  }
  function eligibility(s,charId,gearId) {
    const c=s.characters[charId],g=getGear(gearId);if(!c||!g)return {ok:false,reason:'キャラまたは装備が不明です'};
    const st=stats(c),t=template(charId),m=materials[g.material];
    if(c.race==='elf'&&m.metal&&!['silver'].includes(g.material))return {ok:false,reason:'エルフは金・銀以外の金属装備不可'};
    if(c.race==='dwarf'&&['sword','dagger','greatsword'].includes(g.type))return {ok:false,reason:'ドワーフは刀剣類（短剣を含む）を装備不可'};
    if(g.raceOnly&&g.raceOnly!==c.race||g.excludedRaces?.includes(c.race))return {ok:false,reason:'種族の装備条件を満たしていません'};
    // Legacy characters had no sex field. Keep their existing equipment usable;
    // new roster entries provide a stable explicit sex rather than guessing it.
    const sex=c.sex??t.sex;
    if(g.sexOnly&&sex!==undefined&&g.sexOnly!==sex)return {ok:false,reason:'性別の装備条件を満たしていません'};
    for(const key of ['str','int','agi'])if(st[key]<g[key])return {ok:false,reason:`必要${key.toUpperCase()} ${g[key]}／現在${st[key]}`};
    if(g.jobOnly&&g.jobOnly!==t.job)return {ok:false,reason:`${{job_porter:'ポーター',job_warrior:'戦士',job_scout:'スカウト',job_archer:'スカウト',job_mage:'魔法使い'}[g.jobOnly]||g.jobOnly}専用です`};
    if(g.virtualDefault)return {ok:false,reason:'装備なし時の既定性能です。所持品として装備できません'};
    if(g.starterOnly&&g.id!==bases[buildKey(template(charId))].weapon)return {ok:false,reason:'この職の初期装備ではありません'};
    return {ok:true,reason:t.job==='job_porter'?'手道具を交換しても攻撃・攻撃スキルは使えません':null};
  }
  function shop(s) {
    if(s.phase!=='town')return [];
    if(s.location===outpost.id)return s.bridgeDefenseCompleted===true?outpostStock.filter(id=>id!=='outpost-recon-boots'||s.outpostReconFull).map(id=>displayGear(getGear(id))):[];
    const kind=s.location==='east'?'weapon':s.location==='west'?'armor':s.location==='north'?'accessory':null;
    return kind?gear.filter(g=>!outpostStock.includes(g.id)&&(g.slot===kind||kind==='armor'&&['head','lowerBody','feet'].includes(g.slot)||kind==='accessory'&&['accessory1','accessory2'].includes(g.slot)||kind==='weapon'&&g.slot==='leftHand')&&!g.starterOnly&&g.purchasable!==false&&g.type!=='fist').map(g=>({...displayGear(g),allowedSlots:S.allowed(g)})):s.location==='south'?clone(items):[];
  }
  function quote(s,charId,gearId,slot) {
    const c=s.characters[charId],g=getGear(gearId);if(!c||!g)return null;
    slot=S.canonical(slot||g.slot);if(!Object.hasOwn(S.slots,slot)||!S.allowed(g).includes(slot))return null;
    const eq=equipment(c),old=getGear(eq[slot]),cost=g.price,eligible=eligibility(s,charId,gearId);
    if(old.removable===false&&old.id!==g.id){eligible.ok=false;eligible.reason='この装備は外せません';}
    if(g.hands===2&&!eq.leftHand.startsWith('empty-')){eligible.ok=false;eligible.reason='両手装備には左手の空きが必要です。先に左手装備を外してください';}
    if(slot==='leftHand'&&getGear(eq.rightHand)?.hands===2){eligible.ok=false;eligible.reason='右手の両手装備が左手も使用中です。先に右手を交換してください';}
    if(!g.id.startsWith('empty-')&&Object.entries(eq).some(([k,id])=>k!==slot&&S.identity(id)===S.identity(g.id)&&!separateHandCopies(g,k,slot))){eligible.ok=false;eligible.reason='同じ装備は二つの枠に装備できません';}
    return {characterId:charId,gearId,slot,oldGearId:old.id,price:g.price,tradeIn:0,cost,retained:old.type!=='empty',affordable:s.gold>=cost,
      eligible:eligible.ok,reason:eligible.reason,same:old.id===g.id,available:shop(s).some(item=>item.id===gearId)};
  }
  function buyGear(s,charId,gearId,slot,token=inventoryToken(s)) {
    if(token!==inventoryToken(s)||s.phase!=='town'||!s.selected.includes(charId))return false;
    const q=quote(s,charId,gearId,slot);if(!q||!q.available||!q.eligible||!q.affordable||q.same)return false;
    return commitInventory(s,draft=>{
      const c=draft.characters[charId],g=getGear(gearId);
      if(q.retained){const bag=I.add(c.inventory,q.oldGearId,1);if(!bag)return false;c.inventory=bag;}
      draft.gold-=q.cost;c[S.storage(q.slot)]=gearId;syncCharacter(draft,charId);
      note(draft,`${displayName(draft,charId)}：${g.name}を${q.cost}Gで購入・装備。${q.retained?'外した装備は本人のインベントリへ。':''}`);return true;
    });
  }
  function itemLimit(s,item,uid){
    const owner=s.characters[uid],limit=inventoryCapacity(s,uid),bag=owner.inventory;
    const stock=inventoryTotals(s,Object.keys(s.characters))[item.id]+I.count(s.warehouse,item.id);
    const funds=Math.floor(s.gold/item.price),space=I.canReceive(bag,item.id,1,limit);
    return {stock,funds,space,max:space?Math.min(funds,99-stock):0};
  }
  function buyItem(s,id,count=1,ownerId,token) {
    const item=items.find(i=>i.id===id);
    if(s.phase!=='town'||s.location!=='south'||!item||!I.quantity(count)||!s.selected.includes(ownerId)||token!==inventoryToken(s)||count>itemLimit(s,item,ownerId).max)return false;
    if(!I.canReceive(s.characters[ownerId].inventory,id,count,inventoryCapacity(s,ownerId)))return false;
    return commitInventory(s,draft=>{
      const bag=I.add(draft.characters[ownerId].inventory,id,count);if(!bag)return false;
      draft.characters[ownerId].inventory=bag;draft.gold-=item.price*count;
      note(draft,`${displayName(draft,ownerId)}が${item.name}を${count}個購入。`);return true;
    });
  }
  function innQuote(s) {
    return {price:INN_PRICE,available:s.phase==='town'&&s.location==='astaris',
      affordable:s.gold>=INN_PRICE,needsRecovery:s.selected.some(id=>{
        const c=s.characters[id],st=stats(c);return !expired(s,c)&&(c.hp<st.max||c.mp<st.maxMp||c.roadPoison);
      })};
  }
  function waymarkPotionCarrier(s){
    return s.selected.find(id=>s.characters[id].hp>0&&I.count(s.characters[id].inventory,'potion')>0);
  }
  function inspectWaymarks(s,method){
    if(waiting(s))return false;
    if(s.phase!=='town'||s.location!==relay.id||s.completed<1||s.activeQuest||s.relayWaymarks||
       typeof method!=='string'||!Object.hasOwn(waymarkMethods,method))return false;
    if(waiting(s,waymarkMethods[method].hours))return false;
    if(method==='guide'){
      const id=waymarkPotionCarrier(s);
      if(!id)return false;
      s.characters[id].inventory=I.remove(s.characters[id].inventory,'potion',1);
      invalidateInventory(s);
    }
    const departure=courierDeparture(s);
    const {hours,label}=waymarkMethods[method];
    s.hours+=hours;
    const wages=tickWorld(s,hours);
    if(rescueExpiredForPlayer(s))return endPlayerJourney(s);
    s.relayWaymarks=method;
    s.relayManifestAt=s.worldTime<=departure?departure:null;
    note(s,label+'で道標を立て直した。');
    return settleRelayWork(s,waymarks,hours,wages);
  }
  function checkRelayManifest(s){
    if(waiting(s,manifest.hours))return false;
    if(!manifestAvailable(s))return false;
    s.hours+=manifest.hours;
    const wages=tickWorld(s,manifest.hours);
    if(rescueExpiredForPlayer(s))return endPlayerJourney(s);
    s.relayManifestChecked=true;
    note(s,'点検票と荷札を照合し、荷降ろし先を伝えた。');
    return settleRelayWork(s,manifest,manifest.hours,wages);
  }
  function settleRelayWork(s,job,hours,wages){
    s.completed++;
    s.gold+=job.reward;
    const wagesPaid=wages+settleWages(s);
    s.partyRP=(s.partyRP||0)+job.xp;
    s.phase='result';
    s.result={outcome:'success',scenario:job.id,quest:job.name,location:s.location,
      hours,gold:job.reward,rp:job.xp,xp:0,wagesPaid,restored:false};
    note(s,job.name+'：'+hours+'時間、'+job.reward+'G。');
    return true;
  }
  function relayAidAvailable(s){
    return s.phase==='town'&&s.location===relay.id&&s.gold>=15&&!waiting(s,2)&&s.selected.some(id=>{
      const c=s.characters[id],st=stats(c);return c.hp>0&&(c.hp<st.max||c.mp<st.maxMp);
    });
  }
  function relayAid(s){
    if(!relayAidAvailable(s))return false;
    s.gold-=15;s.hours+=2;tickWorld(s,2);
    if(rescueExpiredForPlayer(s))return endPlayerJourney(s);
    for(const id of s.selected){
      const c=s.characters[id],st=stats(c);
      if(c.hp>0){c.hp=Math.min(st.max,c.hp+60);c.mp=Math.min(st.maxMp,c.mp+2);}
    }
    note(s,'峠で応急手当（15G・2時間）。生存者のHP＋60・MP＋2。');return true;
  }
  function inn(s) {
    const q=innQuote(s);
    if(!q.available||!q.affordable||!q.needsRecovery)return false;
    s.gold-=q.price;
    for(const id of s.selected){const c=s.characters[id],st=stats(c);if(expired(s,c))continue;c.hp=st.max;c.mp=st.maxMp;delete c.roadPoison;delete c.rescueUntil;delete c.rescueExclusive;}
    note(s,`アスタリスの宿屋：${q.price}Gで編成中の生存者のHP・MPを全回復。`);
    return true;
  }
  function syncCharacter(s,id) {
    const c=s.characters[id],st=stats(c);c.hp=Math.min(st.max,c.hp);c.mp=Math.min(st.maxMp,c.mp);
    if(s.journey){
      s.journey.potions=inventoryTotals(s).potion;
      const u=s.journey.party?.find(u=>u.id===id);
      if(u){u.hp=c.hp;u.mp=c.mp;u.max=st.max;u.maxMp=st.maxMp;}
    }
  }
  function commitInventory(s,change) {
    const draft=clone(s);if(!change(draft))return false;
    Silver.reconcile(s,draft);
    if(draft.gold>s.gold)settleWages(draft);
    // Use the actual pretty-printed save representation, including whitespace.
    try{serialize(draft);}catch{return false;}
    // Validation finishes before either participant or any resource is changed.
    for(const [id,c] of Object.entries(draft.characters)){
      const character=s.characters[id];
      for(const key of Object.keys(character))if(!Object.hasOwn(c,key))delete character[key];
      Object.assign(character,c);
    }
    for(const [key,value] of Object.entries(draft))if(key!=='characters')s[key]=value;
    invalidateInventory(s);
    return true;
  }
  // Recovery during deployment is a preparation transaction, not a battle action.
  // Use the root slot for both the single party and the dispatch encounter, so
  // the other party, inventory token and save validation are never projected away.
  function deploymentRecoveryField(s){
    const f=s.dispatch?.encounter?desk.field(s):s;
    return f.phase==='deployment'&&f.battle?.deploying&&f.battle.itemInventories?f:null;
  }
  function deploymentRecoveryToken(s,f){
    return createHash('sha256').update(JSON.stringify([inventoryToken(s),s.dispatch?.encounter?.id,f.selected,f.battle])).digest('hex');
  }
  function deploymentRecoveryQuote(s,owner,id,target,f=deploymentRecoveryField(s),token=null){
    if(!f||!['potion','ether'].includes(id)||!f.selected.includes(owner)||!f.selected.includes(target)||f.characters[owner]?.hp<=0)return null;
    // Existing camp-use definition supplies the exact count, effect and target restrictions.
    const q=inventoryQuote({...f,phase:'camp'},owner,id,'use',target);
    if(!q.ok)return null;
    return {...q,token:token??deploymentRecoveryToken(s,f)};
  }
  function deploymentRecoveryOptions(s){
    const f=deploymentRecoveryField(s);if(!f)return [];
    const token=deploymentRecoveryToken(s,f);
    return f.selected.flatMap(target=>f.selected.flatMap(owner=>['potion','ether'].map(id=>deploymentRecoveryQuote(s,owner,id,target,f,token)).filter(Boolean)));
  }
  function deploymentRecovery(s,owner,id,target,token){
    const q=deploymentRecoveryQuote(s,owner,id,target);
    if(!q||q.token!==token)return false;
    return commitInventory(s,draft=>{
      const f=deploymentRecoveryField(draft);if(!f)return false;
      const a=draft.characters[owner],patient=draft.characters[target],b=f.battle;
      const bag=I.remove(a.inventory,id,1);if(!bag)return false;
      a.inventory=bag;patient[q.resource]=q.after;
      if(q.curesPoison){delete patient.roadPoison;const u=b.units.find(u=>u.side==='ally'&&u.id===target);if(u)delete u.roadPoison;}
      syncCharacter(f,owner);if(target!==owner)syncCharacter(f,target);
      if(b.itemInventories[owner])b.itemInventories[owner][id]=I.count(a.inventory,id);
      b.potions.ally=Object.values(b.itemInventories).reduce((n,v)=>n+(v.potion||0),0);
      b.ethers=Object.values(b.itemInventories).reduce((n,v)=>n+(v.ether||0),0);
      applyAllyEquipment(f,b);
      recordCrateSupply(f.activeQuest,id,1);
      note(draft,`${q.ownerName}の${q.name} 1個：配置中に${q.targetName}に使用。`);
      return true;
    });
  }
  function moveInventoryItem(s,ownerId,id,targetId,count) {
    const owner=s.characters[ownerId],target=s.characters[targetId];
    const moved=I.transfer(owner.inventory,target.inventory,id,count);if(!moved)return false;
    owner.inventory=moved.source;target.inventory=moved.target;
    if(Cargo.isKey(id))s.activeQuest.cargoOwnerId=targetId;
    return true;
  }
  function inventoryQuote(s,ownerId,id,action,targetId=null,count=1,slot=null,includeLoad=false,offerId=null) {
    const owner=template(ownerId)&&s.characters[ownerId],item=carriedItems.find(i=>i.id===id),g=getGear(id),definition=item||g;
    const q={ownerId,itemId:id,action,targetId,count,slot,token:inventoryToken(s),ok:false,reason:'',name:definition?.name||id,ownerName:displayName(s,ownerId),targetName:displayName(s,targetId),available:owner?I.count(owner.inventory,id):0};
    const fail=reason=>({...q,reason});
    const wantsLoad=includeLoad===true&&['transfer','transferEquipped','deposit','depositEquipped'].includes(action);
    if(wantsLoad&&offerId!==null&&offerId!==''&&
       (typeof offerId!=='string'||(s.activeQuest?s.activeQuest.id!==offerId:!board(clone(s)).some(o=>o.id===offerId))))
      return fail('依頼が変わりました。掲示板から選び直してください');
    const loadPreview=()=>wantsLoad?{loadPreview:Context.project({
      state:s,owner:ownerId,id,target:targetId,count,slot:action.endsWith('Equipped')?slot:null,
      offer:offerId,deposit:action.startsWith('deposit')
    },{I,S,move:moveInventoryItem,stats,loads:weightLoads,forecast:tripForecast})}:{};
    if(Cargo.isKey(id)){
      if(action!=='transfer')return fail('クエストの荷物です。使用・売却・廃棄はできません。');
      if(!Cargo.validEntry(s,ownerId,id,count))return fail('荷物の所持者が変わりました。');
      if(!['town','camp','road','arrival'].includes(s.phase)||!s.selected.includes(ownerId)||!s.selected.includes(targetId))return fail('戦闘外で同行中のポーターに渡せます。');
      if(targetId===ownerId||template(targetId)?.job!=='job_porter')return fail('荷物を持てるのはポーターだけです。');
      if(!I.canReceive(s.characters[targetId].inventory,id,count,inventoryCapacity(s,targetId)))return fail('受取人のインベントリ枠が不足しています');
      return {...q,name:'荷物',ok:true,...loadPreview()};
    }
    if(!owner||!definition||g?.type==='empty')return fail('所持品が見つかりません');
    if(!['town','camp'].includes(s.phase)&&!(['road','arrival'].includes(s.phase)&&['transfer','transferEquipped','discard'].includes(action)))return fail('町・野営で操作できます');
    if(!s.selected.includes(ownerId))return fail('編成中の仲間の所持品を操作できます');
    if(!I.quantity(count))return fail('個数は1以上の整数にしてください');
    if(['unequip','transferEquipped','depositEquipped'].includes(action)){
      if(count!==1||!Object.hasOwn(S.slots,slot)||equipment(owner)[slot]!==id)return fail('装備の状態が変わりました');
      if(g?.removable===false)return fail('この装備は外せません');
      if(slot==='leftHand'&&getGear(equipment(owner).rightHand)?.hands===2)return fail('右手の両手装備が使用中です');
    } else if(q.available<count)return fail('所持数が不足しています');
    if(action==='use'){
      if(item?.effect)return fail('戦闘中に使う道具です');
      if(item===bandage)return fail('包帯は野営の重点手当てで使います');
      if(!item)return fail('装備品です。「装備する」から装備枠を選択してください');
      if(count!==1)return fail('使用は1回につき1個です');
      const target=template(targetId)&&s.characters[targetId];
      if(!target||!s.selected.includes(targetId))return fail('編成中の回復対象を選んでください');
      if(target.hp<=0)return fail('戦闘不能の仲間には使用できません');
      const st=stats(target),max=item.resource==='hp'?st.max:st.maxMp;
      const curesPoison=id==='potion'&&target.roadPoison===true;
      if(target[item.resource]>=max&&!curesPoison)return fail('全回復しています');
      q.curesPoison=curesPoison;
      q.resource=item.resource;q.before=target[item.resource];q.after=Math.min(max,q.before+item.amount);q.effect=q.after-q.before;
    } else if(action==='deposit'&&wantsLoad){
      const deposit=warehouseQuote(s,ownerId,id,'deposit',count);
      if(!deposit.ok)return fail(deposit.reason);
      q.previewOnly=true;
    } else if(action==='depositEquipped'){
      const source={...s,characters:{...s.characters,[ownerId]:{...owner,inventory:{[id]:1}}}};
      const deposit=warehouseQuote(source,ownerId,id,'deposit');
      if(!deposit.ok)return fail(deposit.reason);
    } else if(action==='transfer'||action==='transferEquipped'){
      if(g?.transferable===false)return fail('この装備は受け渡しできません');
      if(targetId===ownerId)return fail('別の仲間を選んでください');
      if(!template(targetId)||!s.characters[targetId]||!s.selected.includes(targetId))return fail('編成中の受取人を選んでください');
      if(action==='transfer'&&!I.transfer(owner.inventory,s.characters[targetId].inventory,id,count))return fail('受け渡しできる個数を超えています');
      if(!I.canReceive(s.characters[targetId].inventory,id,count,inventoryCapacity(s,targetId)))return fail('受取人のインベントリ枠が不足しています');
    } else if(action==='equip'){
      if(!g||count!==1)return fail('装備品を1個選んでください');
      const eq=quote(s,ownerId,id,slot);
      if(!eq||!eq.eligible||eq.same)return fail(eq?.reason||'装備枠または装備条件を確認してください');
      q.slot=eq.slot;q.oldGearId=eq.oldGearId;q.retained=eq.retained;
    } else if(!['discard','unequip'].includes(action))return fail('操作を選んでください');
    if(action==='transferEquipped'||action==='depositEquipped'){
      const draft=clone(s);draft.characters[ownerId][S.storage(slot)]=`empty-${slot}`;
      if(I.occupancy(owner.inventory,inventoryCapacity(draft,ownerId)).overflow.length)return fail('装備を外すと持ち主のインベントリ枠が不足します');
    }
    return {...q,ok:true,...loadPreview()};
  }
  // One read per packing panel. Issue the prospective parcel on a copy so
  // the carrier, speed and ETA describe the same load, even with two porters.
  function packingQuotes(s,owner,offerId,token,only=null){
    if(s.phase!=='town'||s.dispatch.parties.length!==1||!s.selected.includes(owner)||
       !offerId||token!==inventoryToken(s))return null;
    const draft=clone(s),member=draft.characters[owner];
    if(s.activeQuest){
      if(s.activeQuest.id!==offerId)return null;
    }else{
      const offer=boardWithTravelEstimates(draft).find(q=>q.id===offerId);
      if(!offer)return null;
      if(member.hp>0&&Object.hasOwn(offer.hoursByPorter||{},owner)){
        draft.activeQuest={...offer,token:s.sequence+1};
        Cargo.issue(draft,owner);
      }
    }
    const rows=[];
    function add(id,slot,count=1){
      const gear=getGear(id);
      if(gear?.type==='empty')return;
      const q=inventoryQuote(draft,owner,id,slot?'depositEquipped':'deposit',null,count,slot,true,offerId);
      rows.push({id,slot,name:q.name,weight:gear?.weight??carriedItems.find(i=>i.id===id)?.weight,
        fixed:gear?.removable===false,reason:q.reason,loadPreview:q.loadPreview??null});
    }
    if(only)add(only.id,only.slot??null,only.count);
    else{
      for(const [slot,id] of Object.entries(equipment(member)))add(id,slot);
      for(const id of Object.keys(s.characters[owner].inventory))if(!Cargo.isKey(id))add(id,null);
    }
    return {token,owner,offerId,withCargo:draft.activeQuest?.cargoOwnerId===owner,rows};
  }
  function inventoryAction(s,ownerId,id,action,targetId,count,slot,token) {
    if(token!==inventoryToken(s))return false;
    const q=inventoryQuote(s,ownerId,id,action,targetId,count,slot);if(!q.ok)return false;
    return commitInventory(s,draft=>{
      const owner=draft.characters[ownerId],item=items.find(i=>i.id===id);
      if(action==='depositEquipped'){
        draft.warehouse=I.add(draft.warehouse||{},id,1);if(!draft.warehouse)return false;
        owner[S.storage(slot)]=`empty-${slot}`;
      } else if(action==='transferEquipped'){
        const bag=I.add(draft.characters[targetId].inventory,id,1);if(!bag)return false;
        owner[S.storage(slot)]=`empty-${slot}`;draft.characters[targetId].inventory=bag;
      } else if(action==='transfer'){
        if(!moveInventoryItem(draft,ownerId,id,targetId,count))return false;
      } else if(action==='unequip'){
        owner.inventory=I.add(owner.inventory,id,1);if(!owner.inventory)return false;
        owner[S.storage(slot)]=`empty-${slot}`;
      } else {
        owner.inventory=I.remove(owner.inventory,id,count);if(!owner.inventory)return false;
        if(action==='use'){
          draft.characters[targetId][item.resource]=q.after;
          if(id==='potion')delete draft.characters[targetId].roadPoison;
          recordCrateSupply(draft.activeQuest,id,count);
        }
        if(action==='equip'){
          if(q.retained){owner.inventory=I.add(owner.inventory,q.oldGearId,1);if(!owner.inventory)return false;}
          owner[S.storage(q.slot)]=id;
        }
      }
      syncCharacter(draft,ownerId);if(targetId&&draft.characters[targetId])syncCharacter(draft,targetId);
      const text={use:`${q.targetName}に使用`,transfer:`${q.targetName}へ渡した`,transferEquipped:`装備を外して${q.targetName}へ渡した`,depositEquipped:'装備を外して倉庫に預けた',discard:'捨てた',equip:'装備した',unequip:'装備から外した'}[action];
      note(draft,`${q.ownerName}の${q.name} ${count}個：${text}。`);return true;
    });
  }
  function useItem(s,id,targetId,ownerId,token) {
    return inventoryAction(s,ownerId,id,'use',targetId,1,null,token);
  }
  function inventoryView(s,ownerId) {
    const owner=s.characters[ownerId];
    const capacity=I.occupancy(owner.inventory,inventoryCapacity(s,ownerId));
    const carried={...owner.inventory};for(const id of Object.values(equipment(owner)))if(getGear(id)?.type!=='empty')carried[id]=(carried[id]||0)+1;
    const weight=carriedWeight(s,ownerId,true),statsValue=stats(owner);
    const burialItems=[];
    if(expired(s,owner)&&!owner.buried){
      const counts=new Map();
      for(const [id,count] of Object.entries(carried)){
        const name=(carriedItems.find(i=>i.id===id)||getGear(id)||Cargo.definition(s,id))?.name||id;
        counts.set(name,(counts.get(name)||0)+count);
      }
      for(const [name,count] of counts)burialItems.push({name,count});
    }
    return {ownerId,capacity,weight,...(expired(s,owner)?{burialItems}:{}),weightLimit:statsValue.str,overburdened:weight.total!==null&&weight.total>statsValue.str,token:inventoryToken(s),entries:Object.entries(owner.inventory).map(([id,count])=>{
      const cargo=Cargo.definition(s,id);
      if(cargo)return {overCapacity:capacity.overflow.includes(id),sale:saleQuote(s,ownerId,id),id,name:'荷物',count,kind:'quest',definition:clone(cargo),useTargets:[],transferTargets:s.selected.filter(target=>target!==ownerId).map(target=>inventoryQuote(s,ownerId,id,'transfer',target)),discard:inventoryQuote(s,ownerId,id,'discard'),equipSlots:[]};
      const item=carriedItems.find(i=>i.id===id),g=getGear(id);
      return {overCapacity:capacity.overflow.includes(id),sale:saleQuote(s,ownerId,id),id,name:(item||g).name,count,kind:item?'consumable':'equipment',definition:item?clone(item):displayGear(g),
        useTargets:s.selected.map(target=>inventoryQuote(s,ownerId,id,'use',target)),
        transferTargets:s.selected.filter(target=>target!==ownerId).map(target=>inventoryQuote(s,ownerId,id,'transfer',target)),
        discard:inventoryQuote(s,ownerId,id,'discard'),
        equipSlots:g?S.allowed(g).map(slot=>inventoryQuote(s,ownerId,id,'equip',null,1,slot)):[]};
    })};
  }
  // R07: session-only state identity prevents stale allocation after load/new game.
  const allocationStates=new WeakMap();let allocationSerial=0;
  function allocationToken(s,id) {
    if(!allocationStates.has(s))allocationStates.set(s,++allocationSerial);
    const c=s.characters[id];if(!c)return '';
    return JSON.stringify([allocationStates.get(s),id,s.sequence,s.boardRound,s.phase,s.location,s.selected,c.xp,c.statPoints,c.allocations.str,c.allocations.int,c.allocations.agi]);
  }
  function tripEstimate(s,offerId){return tripForecast(s,offerId).hours;}
  function tripForecast(s,offerId){
    if(offerId&&!s.activeQuest&&s.phase==='town'){
      const offer=boardWithTravelEstimates(clone(s)).find(q=>q.id===offerId);
      const times=Object.entries(offer?.hoursByPorter||{}).filter(([id])=>s.characters[id].hp>0);
      const [porter,hours]=times.sort((a,b)=>a[1]-b[1])[0]||[null,null];
      const opening=offer?.openingByPorter?.[porter];
      return opening?{hours,opening,deadline:offer.deadline}:{hours};
    }
    if(!s.journey&&(!s.activeQuest||s.location===s.activeQuest.to))return {hours:null};
    return {hours:remainingHours(s,routeCosts(s))};
  }
  function growthPreview(s,id,delta,token,offerId){
    if(!s.selected.includes(id)||token!==allocationToken(s,id)||s.phase!=='town')return null;
    const draft=clone(s);
    if(!allocateBatch(draft,id,delta,allocationToken(draft,id),true))return null;
    const before=stats(s.characters[id]),after=stats(draft.characters[id]);
    const changes=[];
    for(const [key,label] of [['max','HP'],['maxMp','MP'],['atk','攻撃'],['speed','SPD'],['str','Wt上限']]){
      if(before[key]!==after[key])changes.push({label,before:before[key],after:after[key]});
    }
    const rescue=rescueQuest(s.activeQuest)||board(draft).some(rescueQuest);
    const gearUnlock=gear.filter(g=>g.type!=='empty'&&!g.virtualDefault&&!g.starterOnly&&!eligibility(s,id,g.id).ok&&eligibility(draft,id,g.id).ok);
    return {changes,hours:tripEstimate(s,offerId),nextHours:tripEstimate(draft,offerId),
      gear:gearUnlock.slice(0,2).map(g=>g.name),
      transport:rescue?rescueLoads(draft).find(row=>row.id===id):undefined};
  }
  function allocateBatch(s,charId,delta,expectedToken,usePractice=false) {
    const c=s.characters[charId],keys=['str','int','agi'];
    if(s.phase!=='town'||!c||!s.selected.includes(charId)||expectedToken!==allocationToken(s,charId)||!record(delta)||Object.keys(delta).length!==3||!keys.every(k=>Number.isSafeInteger(delta[k])&&delta[k]>=0))return false;
    const total=keys.reduce((n,k)=>n+delta[k],0);
    const advance=usePractice===true&&total>c.statPoints?practiceOffer(s,charId):0;
    if(!Number.isSafeInteger(total)||total<1||total>c.statPoints+advance)return false;
    const old=stats(c),next={...c,allocations:{...c.allocations},statPoints:c.statPoints+advance-total};
    for(const key of keys)next.allocations[key]+=delta[key];
    const after=stats(next);if(next.hp>0)next.hp+=after.max-old.max;next.mp+=after.maxMp-old.maxMp;
    if(advance){
      s.openingPractice=true;
      note(s,`${displayName(s,charId)}：初便を振り返り、能力${advance}点を前倒し。Lv3で通常の累計4点に合流。`);
    }
    s.characters[charId]=next;
    note(s,`${displayName(s,charId)}：${keys.filter(k=>delta[k]).map(k=>`${k.toUpperCase()}＋${delta[k]}`).join(' / ')}（${total}点を確定、残り${next.statPoints}点）。`);
    return true;
  }
  function allocate(s,charId,key,count=1) {
    const c=s.characters[charId];
    if(s.phase!=='town'||!c||!s.selected.includes(charId)||!['str','int','agi'].includes(key)||!Number.isInteger(count)||count<1||count>c.statPoints)return false;
    const old=stats(c);c.allocations[key]+=count;c.statPoints-=count;const after=stats(c);if(c.hp>0)c.hp+=after.max-old.max;c.mp+=after.maxMp-old.maxMp;
    note(s,`${displayName(s,charId)}：${key.toUpperCase()}＋${count}。`);return true;
  }
  function purchaseLoad(s,id) {
    const load=weightLoads(s)[id],limit=stats(s.characters[id]).str;
    return {total:load.total,own:load.own.total,fallenShare:load.fallenShare,limit,over:s.characters[id].hp>0&&load.total>limit};
  }
  function previewPurchaseLoad(s,id,apply) {
    const draft=clone(s);
    return apply(draft)?{before:purchaseLoad(s,id),after:purchaseLoad(draft,id)}:null;
  }
  function inventoryPurchasePreview(s,id,owner=null,count=1) {
    const q=purchaseQuote(s,id,owner,count);
    if(!q.ok)return q;
    q.loads={};
    for(const uid of owner===null?s.selected:[owner]){
      const load=previewPurchaseLoad(s,uid,draft=>buyInventory(draft,uid,id,purchaseQuote(draft,id,uid,count).token,count));
      if(load)q.loads[uid]=load;
    }
    if(owner!==null&&!q.loads[owner])return {...q,ok:false,reason:'この購入は確定できません'};
    return q;
  }
  function previewGear(s,charId,gearId,slot,forPurchase=false,offerId=null) {
    const q=quote(s,charId,gearId,slot);if(!q)return null;
    if(!forPurchase&&q.eligible&&!q.same&&(s.activeQuest||offerId)){
      const draft=clone(s);
      if(inventoryAction(draft,charId,gearId,'equip',null,1,q.slot,inventoryToken(draft))){
        q.hours=tripEstimate(s,offerId);q.nextHours=tripEstimate(draft,offerId);
        if(rescueQuest(s.activeQuest)||offerId===RESCUE_ID)q.transport=rescueLoads(draft).find(row=>row.id===charId);
      }
    }
    if(forPurchase&&q.eligible&&q.available&&q.affordable&&!q.same)
      q.load=previewPurchaseLoad(s,charId,draft=>buyGear(draft,charId,gearId,slot));
    return {...q,ok:q.eligible,gear:displayGear(getGear(gearId)),current:displayGear(getGear(q.oldGearId)),afterGold:s.gold-q.cost,before:stats(s.characters[charId]),after:stats(s.characters[charId],{...getGear(gearId),targetSlot:q.slot}),skillName:stats(s.characters[charId],{...getGear(gearId),targetSlot:q.slot}).activeSkills.map(id=>skills[id]).join(' / '),effectDescription:getGear(gearId).note||'',
      warning:'試着は資金・装備・HP/MP・消耗品・EXP・旅に影響しません。'};
  }
  function trial(s,charId,gearId,slot) {
    const preview=previewGear(s,charId,gearId,slot);
    if(s.phase!=='town'||!s.selected.includes(charId)||expired(s,s.characters[charId])||!preview?.eligible||!preview.available)return null;
    const friends=[...new Set(['guard','archer','mage',...s.selected])].filter(id=>id!==charId&&s.selected.includes(id)&&!expired(s,s.characters[id])).slice(0,2);
    const b=B.create({apTrial:false,ally:[charId,...friends],enemy:['guard','archer','mage'],enemyPotions:0,potions:3,deployment:true,formationVersion:3,formationBasis:'porter_relative',formation:'convoy'});
    const copy=clone(s);for(const id of [charId,...friends]){const st=stats(copy.characters[id]);copy.characters[id].hp=st.max;copy.characters[id].mp=st.maxMp;}
    applyAllyEquipment(copy,b,{characterId:charId,gearId,slot:preview.slot});
    applyEnemyLoadouts(b);
    const hero=b.units.find(u=>u.id===charId);if(hero.activeSkills.includes(getGear(gearId).skill))hero.selectedSkill=getGear(gearId).skill;hero.hp=hero.max;hero.mp=hero.maxMp;hero.pos=24;hero.next=0;
    for(const [i,u] of b.units.filter(u=>u.side==='ally'&&u.id!==charId).entries()){u.pos=(hero.job==='job_porter'?[13,33]:[23,33])[i];u.hp=Math.max(1,u.max-60);u.next=1000000;}
    for(const [i,u] of b.units.filter(u=>u.side==='enemy').entries()){u.name=`木人${i+1}`;u.role='木人';u.hp=u.max=9999;u.pos=[25,15,35][i];u.next=1000000;u.atk=0;}
    for(const [i,u] of b.units.filter(u=>u.side==='ally'&&u.id!==charId).entries()){u.pos=(hero.job==='job_porter'?[13,33]:[14,34])[i];u.mp=Math.max(0,u.maxMp-3);}
    // R04: porter trials demonstrate the new basic condition, without changing campaign spawns.
    if(hero.job==='job_porter'){hero.pos=23;b.units.filter(u=>u.side==='ally'&&u.id!==charId).forEach((u,i)=>u.pos=[12,32][i]);}
    // Passive trials need a reachable dummy even for reach-1 non-invaders.
    let supportActorId=null;
    if(B.hasEffect(hero,'skill_lone_wolf'))b.units.filter(u=>u.side==='ally'&&u.id!==charId).forEach((u,i)=>u.pos=[12,32][i]);
    if(B.hasEffect(hero,'skill_victory_breath')){
      const dummy=b.units.find(u=>u.side==='enemy');
      b.units=b.units.filter(u=>u.side==='ally'||u===dummy);
      if(hero.job==='job_porter'){
        // Training only: porters retain their attack ban; a real ally finishes.
        const helper=b.units.find(u=>u.side==='ally'&&u.id!==charId&&u.atk>0);
        if(helper){hero.pos=23;helper.pos=24;helper.next=1;supportActorId=helper.id;}
      }
    }
    B.begin(b);
    if(B.activeSkill(hero)==='skill_pincer'){
      b.units.find(u=>u.side==='enemy').pos=23;
      b.units.filter(u=>u.side==='ally'&&u.id!==charId).forEach((u,i)=>u.pos=[13,33][i]);
    }
    if(B.activeSkill(hero)==='skill_defense_line'){
      const dummy=b.units.find(u=>u.side==='enemy'),friend=b.units.find(u=>u.side==='ally'&&u.id!==charId);
      dummy.pos=15;const overlap=b.units.find(u=>u.id!==dummy.id&&u.side==='enemy'&&u.pos===15);if(overlap)overlap.pos=25;
      dummy.atk=12;dummy.reach=1;dummy.next=1;dummy.activeSkills=[];dummy.equippedSkill=null;dummy.pos=friend.pos+1;
    }
    if(B.hasEffect(hero,'skill_victory_breath')){hero.mp=Math.max(0,hero.maxMp-2);for(const u of b.units.filter(u=>u.side==='enemy'))u.hp=1;}
    b.log=['木人試用：資金・装備・HP/MP・EXPに影響しない独立戦闘。'];
    const notice=B.hasEffect(hero,'skill_lone_wolf')?(hero.job==='job_porter'?'ポーターは攻撃禁止のため、孤軍の与ダメージ補正は発動しません。':'孤軍確認用：仲間から離れた初期位置で木人を攻撃できます。'):supportActorId?'一息の木人はHP1・1体。防御などの行動後に仲間が倒し、本人の勝利回復を確認。':B.activeSkill(hero)==='skill_defense_line'?'防衛線の木人は初回に基礎12の試験打撃。':B.hasEffect(hero,'skill_victory_breath')?'一息の木人はHP1。倒して勝利回復を確認。':B.activeSkill(hero)==='skill_pincer'?'挟撃確認用：味方陣内の木人に仲間を隣接配置。':'木人は反撃しません。';
    const trialNotice=hero.job==='job_porter'&&B.hasEffect(hero,'skill_victory_breath')&&!supportActorId?'ポーターだけでは木人を倒せません。一息の勝利回復を確認するには、攻撃できる仲間を編成してください。':notice;
    b.log.push(trialNotice);
    return {battle:b,metadata:{characterId:charId,gearId,name:getGear(gearId).name,isolated:true,notice:trialNotice+'試着終了で元の状態へ戻ります。'},characterId:charId,gearId,preview,actions:0,lastAction:null,isolated:true,supportActorId};
  }
  function trialAct(t,kind,target,endTurn=false) {
    if(!t?.isolated||t.actions>=100||!t.battle||t.battle.actor!==t.characterId)return false;
    const before=clone(t.battle.units),logAt=t.battle.log.length+(t.battle.logDropped||0);
    if(!B.act(t.battle,kind,target,Math.random,endTurn))return false;
    if(t.supportActorId&&t.battle.actor===t.supportActorId&&!t.battle.result){
      const dummy=t.battle.units.find(u=>u.side==='enemy'&&u.hp>0);
      if(dummy&&B.legal(t.battle,'action_attack',dummy.id))B.act(t.battle,'action_attack',dummy.id);
    }
    t.actions++;t.lastAction={kind,target,messages:t.battle.log.slice(Math.max(0,logAt-(t.battle.logDropped||0))),changes:t.battle.units.map(u=>({id:u.id,name:u.name,hp:u.hp-(before.find(v=>v.id===u.id)?.hp||0),mp:u.mp-(before.find(v=>v.id===u.id)?.mp||0)})).filter(d=>d.hp||d.mp)};
    return true;
  }
  function equipmentSheet(equipped,character){
    const rightHand = getGear(equipped.rightHand);
    const equipmentDetails = {};
    const equipmentSlots = [];
    for (const [slot, label] of Object.entries(S.slots)) {
      const id=equipped[slot]||'empty-'+slot;
      const occupied = slot === 'leftHand' && rightHand?.hands === 2;
      const gear = occupied ? rightHand : (character ? effectiveGear(character, slot, id, equipped) : getGear(id));
      equipmentDetails[slot] = displayGear(gear);
      equipmentSlots.push({
        slot, label, id,
        name: occupied ? gear.name + '（両手装備で使用中）' : gear.name,
        occupiedBy: occupied ? 'rightHand' : null
      });
    }
    return {equipmentSlots,equipmentDetails};
  }
  function rosterMemberView(s, member, load) {
    const character = s.characters[member.id];
    const current = stats(character);
    const {equipmentSlots,equipmentDetails}=equipmentSheet(current.equipment,character);
    const activeSkillNames = current.activeSkills.map(id => skills[id]);
    return {
      ...member, ...clone(character),
      ...(load?.own.total!=null&&character.hp>0?{battleSpeed:battleSpeed(character,current,load)}:{}),
      ...(member.id===s.registeredMember?.id?{voiceKey:s.registeredMember.voiceKey,registered:true}:{}), dead:expired(s,character), corpseWeight:expired(s,character)?CORPSE_WEIGHT:0, rescueHours:character.hp===0&&(character.rescueUntil!==undefined||member.job!=='job_porter')?Math.max(0,(character.rescueUntil??s.worldTime+12)-s.worldTime):null, dailyFee:dailyFee(s,member.id), burialFee:burialFee(s,member.id), name: displayName(s, member.id), isPlayer: Boolean(s.playerProfile?.created && s.playerProfile.memberId === member.id), allocationToken: allocationToken(s, member.id),
      ...(s.growthTrial?{nextLevelXp:100-character.xp%100}:{}),
      practicePoints: practiceOffer(s,member.id), practiceAdvanced: !!s.openingPractice && s.playerProfile?.memberId===member.id,
      max: current.max, maxMp: current.maxMp, atk: current.atk, agi: current.speed,
      reach: current.reach, stats: current, equipmentDetails, equipmentSlots, activeSkillNames,
      weaponName: getGear(character.weapon).name, armorName: getGear(character.armor).name,
      accessoryNames: ['accessory1','accessory2'].map(slot => getGear(character[slot] || defaultAccessory(character, slot)).name),
      skillName: activeSkillNames.join(' / '), effectNames: current.effects.map(id => skills[id] || '侵入'),
      trained: character.trained ? { str: character.trained.str || 0, int: character.trained.int || 0, agi: character.trained.agi || 0 } : { str: 0, int: 0, agi: 0 },
      busy: Workshop.isMemberBusy(s, member.id)
    };
  }
  function view(s) {
    syncWorld(s);
    // Older standalone deadline results omitted the reason. Present it without rewriting the save.
    const shown=clone(s),result=shown.result;
    shown.emmaWorkshop=Emma.view(s);
    shown.battleMvp=Context.highlights(s.battle);
    shown.memorial=Object.keys(s.characters).filter(id=>{
      const c=s.characters[id];
      return c.buried||(c.hp===0&&expired(s,c));
    }).map(id=>({id,name:displayName(s,id)}));
    // Display pre-fix delivery logs without rewriting their saved text.
    shown.history=shown.history.map(line=>line.startsWith('配達完了：')
      ?line.replace(/ ／ 手取り -(\d+) G ／ 残債 /,' ／ 所持金の増減 −$1 G ／ 残債 '):line);
    if(result?.settlement)result.settlementText=settlementText(result.settlement,result.xp,result.rewardType,result.xpRecipients);
    if(s.relayWaymarks&&s.relayManifestAt!==undefined){
      shown.inspectionNotice=s.relayManifestAt===null?'点検完了・当日便は出発済み':
        s.relayManifestChecked?'点検・荷札照合とも達成':'点検達成。10:00以降、ウエスで受注中の依頼がない時に掲示板を確認。';
    }
    if(result?.scenario===waymarks.id){
      result.workDetail=waymarkMethods[s.relayWaymarks].label+' ／ '+(s.relayWaymarks==='guide'?'ポーション1個消費':'消費品なし');
      if(s.relayManifestAt!==undefined)result.workDetail+='　'+(shown.inspectionNotice);
    }
    // A standalone hard deadline is a delivery requirement, not a preference.
    if(result&&['success','late'].includes(result.outcome)&&(!result.scenario||SCENARIO_BY_ID[result.scenario]?.lateDeadline!=null)){
      result.preferredMet=result.outcome==='success';
    }
    if(result?.quest==='水門の鐘' && !result.story && ['success','late'].includes(result.outcome)){
      Object.assign(result,sluiceScene(result.outcome==='late'?'late':'onTime'));
    }
    if(result?.outcome==='failed'&&SCENARIO_BY_ID[result.scenario]&&!result.reason)result.reason=SCENARIO_DEADLINE_REASON;
    if(s.phase==='result'&&s.location==='east'&&s.completed===1&&s.firstBandageDelivered&&
        ['success','late'].includes(result?.outcome)&&!s.northRescueCompleted){
      shown.nextRescue={burden:RESCUE_BURDEN,transport:rescueLoads(s)};
    }
    const ids=battleIds(s),deployed=s.battle?s.battle.units.filter(u=>u.side==='ally').map(u=>u.id):[...ids];
    const packing=s.phase==='town'&&firstDelivery(s)?{}:null;
    const costs=routeCosts(s,packing),canReturn=canTurnBack(s);
    const q=s.activeQuest,j=s.journey;
    if(j && ['road','camp'].includes(s.phase) && !j.returning && q?.deadline>0 &&
       (j.destination===q.to || q.eventId==='wheel') && !parcelQuest(q)){
      const short=forecast(s,'short'),safe=forecast(s,'safe');
      if(short?.encounterPercent!==undefined)shown.roadForecast={short,safe};
      if(short && safe)shown.arrivalWindow={short:short.hours,safe:safe.hours,deadline:q.deadline,
        hard:!!q.eventId && q.lateDeadline==null,lateDeadline:q.lateDeadline??null,posted:!!q.eventId};
    }
    const crateRoutes=crateRouteComparison(s,costs);
    if(crateRoutes)shown.crateRoutes=crateRoutes;
    const crisis=crateCrisisQuote(s,costs);
    if(crisis)shown.crateCrisis=crisis;
    if(s.phase==='road'){
      const j=s.journey;
      shown.roadPassage=roadPassage(s,costs,j.destination,j.stage);
      shown.roadConditions={short:roadConditions(s,costs.short,'short'),safe:roadConditions(s,costs.safe,'safe')};
      if(crisis)shown.roadConditions.treat=roadConditions(s,crisis.treatMove,'short');
      if(shown.roadPassage)shown.roadConditions[shown.roadPassage.id]=roadConditions(s,shown.roadPassage.hours,'safe');
      if(rescueDetour(s))shown.rescueDetour=true;
      if(westPassWatch(s))shown.westPassWatch=true;
      shown.routeEnemies=Object.fromEntries(['short','safe'].map(route=>{
        const count=patrolSize(j.returning?0:j.stage,route);
        const enemies=sluiceEncounter(s,j)?count:(fixedPatrol(s,j,route,crisis)?.length??count);
        return [route,skipsBattle(s,j.stage,route)?0:enemies];
      }));
    }
    if(reconQuest(s.activeQuest)&&s.journey.stage<2)shown.reconEnemyCounts=Object.fromEntries(Object.entries(reconPatrols[s.journey.stage]).map(([route,enemies])=>[route,enemies.length]));
    if(s.phase==='town'&&s.location==='south'){
      shown.shopLoads=Object.fromEntries(s.selected.map(uid=>[uid,purchaseLoad(s,uid)]));
      shown.itemLimits=Object.fromEntries(s.selected.map(uid=>[uid,Object.fromEntries(
        items.map(item=>[item.id,itemLimit(s,item,uid)]))]));
    }
    if(s.phase==='town'&&s.location==='north'){
      shown.northSilverOffer=northSilverOffer(s);
    }
    if(s.phase==='town'){
      shown.logisticsComparison=logisticsComparison(s,{targetItemId:'armor-silver-1'});
    }
    if(s.phase==='result'&&s.result&&['success','late'].includes(s.result.outcome)){
      shown.postDeliveryChoice=postDeliveryChoice(s);
    }
    const places=[...locations];
    if(s.bridgeDefenseCompleted===true)places.push(outpost);
    if(s.completed>=1){
      places.push(relay);
      if(s.phase==='town'&&(relayTowns.includes(s.location)||s.location===relay.id))
        shown.relayTravel={hours:relayLegHours(costs),directHours:shortestTripHours(costs),aidAvailable:relayAidAvailable(s)};
    }
    if(s.phase==='town'){
      if(!q)shown.departurePassages=Object.fromEntries(destinations(s).map(place=>[place.id,roadPassage(s,costs,place.id,0)]));
      if(s.bridgeDefenseCompleted===true && !signalQuest(s.activeQuest) && ['south',outpost.id].includes(s.location)){
        shown.bridgeCrossing={to:s.location==='south'?outpost.id:'south',hours:costs.short/2};
      }
      if(rescueQuest(s.activeQuest)){
        shown.rescueBurden=RESCUE_BURDEN;
        shown.rescuePorters=rescueLoads(s).map(({name,weight,limit,speed,returnSpeed})=>({name,weight,limit,currentSpeed:speed,carryingSpeed:returnSpeed}));
      }
      shown.departureHours=parcelQuest(s.activeQuest)?relayLegHours(costs):fieldQuest(s.activeQuest)?costs.short+1:shortestTripHours(costs);
      if(s.activeQuest?.id===repairCrateId && s.location===s.activeQuest.from){
        shown.cratePacking=Cargo.aboard(s)?cratePacking(s,s.activeQuest.cargoOwnerId,costs):null;
      }
      if(packing){
        shown.firstDelivery=true;
        if(costs.overloaded)shown.packingLoads=packing;
      }
    }
    if(s.phase==='road'&&!s.journey.returning&&(s.journey.banditAmbush||sluiceEncounter(s,s.journey))){
      const key=s.journey.banditAmbush?'banditRoutes':'sluiceRoutes';
      shown[key]={short:forecast(s,'short'),safe:forecast(s,'safe')};
    }
    if(s.phase==='deployment'&&s.rollback&&s.activeQuest?.id!=='sluice-bell'){
      shown.deploymentRetreat={town:s.rollback.location,
        canReaccept:s.activeQuest?(!s.activeQuest.eventId||!postingExpired(s,s.activeQuest.eventId)):null};
    }
    if(rescueQuest(shown.activeQuest))shown.activeQuest.transport=rescueLoads(s);
    const fork=northFork(s);
    if(fork)shown.roadChoiceEvent=fork;
    if(shown.dispatch&&Array.isArray(shown.dispatch.parties)&&shown.dispatch.parties.length>=2){
      const talkParties=shown.dispatch.parties.map(p=>p.id===Clock.first?{id:p.id,order:p.order,phase:s.phase,location:s.location,selected:s.selected}:{id:p.id,order:p.order,phase:p.phase||'town',location:p.location,selected:p.selected});
      const talkChars=Object.fromEntries(Object.keys(s.characters||{}).map(id=>[id,{...s.characters[id],id}]));
      shown.dispatch.innTalkPair=CycleStory.innTalkPair({paused:!!s.dispatch.encounter,parties:talkParties,characters:talkChars,buriedIds:s.buriedRecruitIds||[]});
    }
    const battleLoads=weightLoads(s);
    const payload={...shown,workshop:s.workshop?clone(s.workshop):Workshop.initial(),reserveTraining:s.reserveTraining?clone(s.reserveTraining):{},bonds:s.bonds?clone(s.bonds):{},clearRecords:Array.isArray(s.clearRecords)?clone(s.clearRecords):[],finalBattleWon:s.finalBattleWon===true,finalDeliveryCompleted:s.finalDeliveryCompleted===true,finalDeliveryId:s.finalDeliveryId??(s.finalDeliveryResult?.id||s.finalDeliveryResult?.quest||null),finalDeliveryResult:s.finalDeliveryResult?clone(s.finalDeliveryResult):null,clearRecordId:s.finalDeliveryCompleted===true?CycleStory.clearRecordIdFor(s):null,endgameSummary:endgameSummary(s),townCredit:s.townCredit?clone(s.townCredit):{astaris:0,east:0,north:0},aspiration:s.playerProfile?.aspiration??null,qualitySCount:s.qualitySCount??0,difficulty:s.difficulty??'normal',travelTiming:{...costs,remaining:remainingHours(s,costs)},partyRP:s.partyRP||0,canTurnBack:canReturn,returnHours:canReturn?remainingHours(s,costs,'turnBack'):0,activeQuest:displayQuest(s.activeQuest,s),partyLimit:PARTY_LIMIT,battleLimit:BATTLE_LIMIT,battleSelected:[...ids],deploymentRoster:{deployed,reserves:s.selected.filter(id=>!deployed.includes(id)),remaining:BATTLE_LIMIT-deployed.length,minimum:1,canBegin:!!canBegin(s)},cargoAboard:Cargo.aboard(s),cargoCarriers:Cargo.carriers(s),inventory:inventoryTotals(s),inventoryTotals:inventoryTotals(s,Object.keys(s.characters)),inventoryToken:inventoryToken(s),saleAvailable:saleAvailable(s),inventoryByCharacter:Object.fromEntries(Object.keys(s.characters).map(id=>[id,inventoryView(s,id)])),inn:innQuote(s),town:s.location,towns:clone(places),locations:clone(places),routes:clone(mapRoutes(s)),destinations:clone(destinations(s)),board:boardWithTravelEstimates(s),scenarioAftermath:scenarioAftermath(s),scenarioStages:scenarioStages(s),shop:shop(s),itemDefinitions:clone(items),provisional:[...provisional],
      slots:S.slots,skillNames:{...skills,skill_invasion:'敵陣初期配置'},skillDefinitions:clone(E.definitions),roster:rosterFor(s).map(member=>rosterMemberView(s, member, battleLoads[member.id])),
      campCare:campCare(s),inventoryOverflow:inventoryOverflow(s),warehouseView:warehouseView(s),guildAvailable:s.phase==='town'&&s.location==='astaris',hasPorter:hasPorter(s),cargoCandidates:s.selected.filter(id=>canCarryNewQuest(s,id)),
      registrationBook:s.registrationBook===true,
      registeredMember:s.registeredMember?{...s.registeredMember,lostEquipment:Object.keys(registeredBelongings(s.characters[s.registeredMember.id])).filter(id=>lostOnDeletion.has(id)).map(id=>getGear(id).name)}:null,
      playerProfile:s.playerProfile?clone(s.playerProfile):{created:false},
      playerDeath:playerLost(s)||Boolean(s.result?.playerDeath||s.result?.firstDeath),
      tutorial:s.tutorial?clone(s.tutorial):{active:false,completed:false,skipped:false,introShown:false}};
    payload.guidance=openingGuidance(s,payload,{...dispatchStatus(s,payload.board),
      canRegister:registrationAvailable(s),firstHome:Context.firstHome(s),
      projected:dispatchFields.has(s),canTakeCargo});
    return payload;
  }
  function validate(state) {
    try {validateState(state,0);return {ok:true,error:null};}catch(e){return {ok:false,error:e.message};}
  }
  function demand(test,message) {if(!test)throw new Error('セーブデータが不正です：'+message);}
  const integer=(v,min=0,max=100000000)=>Number.isSafeInteger(v)&&v>=min&&v<=max;
  const record=v=>v!==null&&typeof v==='object'&&!Array.isArray(v)&&Object.getPrototypeOf(v)===Object.prototype;
  function safeTree(v,depth=0) {
    demand(depth<=35,'深すぎるデータ');
    if(v===null||typeof v==='boolean')return;
    if(typeof v==='number'){demand(Number.isFinite(v)&&Math.abs(v)<=1e10,'数値範囲');return;}
    if(typeof v==='string'){demand(v.length<=4000,'文字列が長すぎます');return;}
    demand(typeof v==='object','JSON以外の値');
    if(Array.isArray(v)){demand(v.length<=2000,'配列が長すぎます');for(const item of v)safeTree(item,depth+1);return;}
    demand(record(v),'オブジェクト形式');demand(Object.keys(v).length<=100,'項目数');
    for(const key of Object.keys(v)){demand(!['__proto__','constructor','prototype'].includes(key),'禁止されたキー');if(v[key]!==undefined)safeTree(v[key],depth+1);}
  }
  function validSelection(ids) {return Array.isArray(ids)&&ids.length>0&&ids.length<=PARTY_LIMIT&&new Set(ids).size===ids.length&&ids.every(id=>!!template(id));}

  function validateWarehouseAndCargo(s) {
    demand(s.inventoryRevision===undefined||s.inventoryRevision===1,'未対応のインベントリ形式');
    if(s.warehouse!==undefined){
      demand(record(s.warehouse),'倉庫の形式');
      demand(Object.entries(s.warehouse).every(([id,count])=>{
        const g=getGear(id);
        return integer(count,1,1e10)&&(carriedItems.some(item=>item.id===id)||g&&g.type!=='empty'&&g.type!=='fist'&&!g.virtualDefault&&g.transferable!==false);
      }),'倉庫の品物または個数');
    }
    demand(!Object.hasOwn(s,'cargoRevision')||s.cargoRevision===1,'未対応の荷物形式');
    if(s.rollback)demand((s.cargoRevision===1)===(s.rollback.cargoRevision===1),'荷物形式と復元スナップショット');
  }

  function validateCampaignProgress(s) {
    demand(s.balanceRevision===undefined||s.balanceRevision===1&&s.roadTrial&&s.growthTrial,'標準配送条件');
    demand(s.roadChoiceTrial===undefined||s.roadChoiceTrial==='north-v1','道中選択試験条件');
    demand(s.growthTrial===undefined||[40,60].includes(s.growthTrial),'成長試験条件');
    demand(Encounters.valid(s.roadTrial),'街道試験条件');
    demand(Emma.validReceipts(s),'エマの工房の納品記録');
    demand(s.packingAnswered===undefined||(s.packingAnswered===true&&s.firstBandageDelivered===true&&
      s.playerProfile?.firstLife===true&&s.difficulty!=='hard'&&s.completed>=1),'控えの荷造り');
    demand(s.openingPractice===undefined||(s.openingPractice===true&&s.firstBandageDelivered===true&&
      s.playerProfile?.firstLife===true&&s.difficulty!=='hard'&&s.completed>=1),'初便の振り返り');
    demand(s.firstBandageDelivered===undefined||s.firstBandageDelivered===true,'初回包帯の配達記録');
    demand(s.relayWaymarks===undefined||(typeof s.relayWaymarks==='string'&&Object.hasOwn(waymarkMethods,s.relayWaymarks)),'峠の道標点検記録');
    demand(s.relayManifestAt===undefined||s.relayWaymarks&&(s.relayManifestAt===null||integer(s.relayManifestAt,0)&&s.relayManifestAt%24===courierHour),'当日便の記録');
    demand(s.relayParcelsDelivered===undefined||s.relayParcelsDelivered===true&&s.relayWaymarks,'峠の染料便完了');
    demand(s.relayManifestChecked===undefined||s.relayManifestChecked===true&&Number.isSafeInteger(s.relayManifestAt)&&s.worldTime>=s.relayManifestAt,'荷札照合の記録');
    demand(s.outpostReconFull===undefined||(s.outpostReconFull===true&&s.outpostReconCompleted===true),'対岸の偵察全報告');
    demand(s.outpostReconCompleted===undefined||(s.outpostReconCompleted===true&&s.bridgeDefenseCompleted===true),'対岸の偵察完了');
    demand(s.signalCompleted===undefined||(s.signalCompleted===true&&s.outpostReconCompleted&&s.northRescueCompleted),'狼煙の依頼完了');
    demand(s.finalBattleWon===undefined||(s.finalBattleWon===true&&s.signalCompleted===true),'最終戦勝利記録');
    demand(s.finalDeliveryCompleted===undefined||(s.finalDeliveryCompleted===true&&s.finalBattleWon===true&&s.completed>=1),'最終納品完了記録');
    demand(s.finalDeliveryId===undefined||(s.finalDeliveryCompleted===true&&typeof s.finalDeliveryId==='string'&&s.finalDeliveryId.length>0&&s.finalDeliveryId.length<=120),'最終納品固定ID');
    demand(s.finalDeliveryResult===undefined||(record(s.finalDeliveryResult)&&typeof s.finalDeliveryResult.quest==='string'&&['success','late'].includes(s.finalDeliveryResult.outcome)&&integer(s.finalDeliveryResult.worldTime)),'最終納品結果');
    demand(s.bountyCompleted===undefined||s.bountyCompleted===true,'印判屋の依頼完了');
    demand(s.northRescueCompleted===undefined||s.northRescueCompleted===true,'雪道の救出完了');
    demand(s.bridgeDefenseCompleted===undefined||s.bridgeDefenseCompleted===true,'古橋の防衛完了');
    demand(s.sluiceBellEnded===undefined||s.sluiceBellEnded===true,'水門の鐘の終了記録');
    demand(['town','road','deployment','battle','camp','arrival','result'].includes(s.phase),'進行段階');
    demand(!!mapRoutes(s)[s.location]&&!!getPlace(s.location),'拠点');
    for(const key of ['gold','xp','hours','sequence','boardRound','completed'])demand(integer(s[key]),key);
    demand(s.contractRenewals===undefined||(record(s.contractRenewals)&&Object.entries(s.contractRenewals).every(([id,hour])=>s.characters?.[id]&&integer(hour))),'雇用更新時刻');
    demand(s.guildCostsSinceRollback===undefined||integer(s.guildCostsSinceRollback),'旅のギルド費用');
    demand(s.unpaidWages===undefined||integer(s.unpaidWages),'未払い雇用費');
    if(s.silverLots!==undefined){
      demand(Array.isArray(s.silverLots),'素材履歴');
      const used=new Set(),counts=new Map();
      for(const lot of s.silverLots){
        demand(record(lot)&&Silver.isSilver({id:lot.offerId})&&lot.itemId===northSilver.id&&lot.count===1&&!used.has(lot.offerId),'素材便の履歴');
        demand((integer(lot.questToken)||/^party-2:\d+$/.test(lot.questToken))&&lot.creditTown==='north'&&[0,1].includes(lot.creditDelta),'素材便の精算');
        used.add(lot.offerId);
        const id=lot.ownerId,bag=id==='warehouse'?s.warehouse:s.characters[id]?.inventory;
        counts.set(id,(counts.get(id)||0)+1);
        demand(bag&&counts.get(id)<=I.count(bag,northSilver.id),'素材の所在');
      }
    }
    if(s.townCredit!==undefined){
      demand(record(s.townCredit)&&CREDIT_TOWNS.every(k=>s.townCredit[k]===undefined||integer(s.townCredit[k],0,1000)),'地域信用');
    }
    if(s.workshop!==undefined||s.reserveTraining!==undefined||s.playerProfile?.aspiration!==undefined){
      const wsCheck=Workshop.validateWorkshopState(s);
      demand(wsCheck.ok,wsCheck.errors.join(' / '));
    }
    if(s.workshop!==undefined){
      demand(integer(s.workshop.seq),'工房連番');
      demand(s.workshop.completed.every(e=>record(e)&&typeof e.id==='string'&&typeof e.recipeId==='string'&&typeof e.itemId==='string'&&typeof e.claimed==='boolean'&&integer(e.finishedAt)),'工房完成一覧');
      if(s.workshop.active!==null&&s.workshop.active!==undefined){
        demand(record(s.workshop.active)&&Object.hasOwn(s.characters||{},s.workshop.active.assistantId)&&integer(s.workshop.active.startedAt)&&integer(s.workshop.active.finishAt)&&integer(s.workshop.active.costPaid),'工房制作中');
      }
    }
    if(s.reserveTraining!==undefined){
      demand(Object.entries(s.reserveTraining).every(([id,e])=>Object.hasOwn(s.characters||{},id)&&record(e)&&e.memberId===id&&integer(e.startedAt)&&integer(e.finishAt)&&integer(e.cost)&&integer(e.delta,1,10)),'短期訓練記録');
    }
    demand(s.trainingSeq===undefined||integer(s.trainingSeq),'訓練連番');
    demand(s.trainingDoneTokens===undefined||(Array.isArray(s.trainingDoneTokens)&&s.trainingDoneTokens.length<=500&&new Set(s.trainingDoneTokens).size===s.trainingDoneTokens.length&&s.trainingDoneTokens.every(t=>typeof t==='string'&&t.length>0&&t.length<=120)),'訓練完了記録');
    if(s.bonds!==undefined){
      demand(record(s.bonds)&&Object.entries(s.bonds).every(([k,row])=>k.includes('|')&&record(row)&&integer(row.count)&&Array.isArray(row.events)&&row.events.every(e=>record(e)&&typeof e.eventId==='string'&&typeof e.label==='string'&&integer(e.at))),'絆記録');
    }
    if(s.clearRecords!==undefined){
      demand(Array.isArray(s.clearRecords)&&s.clearRecords.length<=100&&s.clearRecords.every(r=>record(r)&&typeof r.recordId==='string'&&integer(r.at)&&record(r.summary)&&r.summary.phase==='cleared'),'クリア記録');
    }
    for(const k of ['freightHits','freightRepairs'])if(s.activeQuest?.[k]!==undefined)demand(integer(s.activeQuest[k]),'荷物の履歴');
    demand(s.qualitySCount===undefined||integer(s.qualitySCount),'品質S達成数');
    demand(s.partyRP===undefined||integer(s.partyRP),'パーティRP');
    demand(integer(s.level,1),'旧隊レベル');demand(validSelection(s.selected)||(s.dispatch?.rescue?.lost===Clock.first&&Array.isArray(s.selected)&&!s.selected.length),'編成');
    demand(s.difficulty===undefined||['normal','hard'].includes(s.difficulty),'旅の難易度');
    demand(s.worldTime===undefined||integer(s.worldTime),'世界時刻');
    if(s.standaloneEvents!==undefined){demand(record(s.standaloneEvents)&&integer(s.standaloneEvents.epoch)&&record(s.standaloneEvents.events),'単発依頼予定');for(const q of STANDALONE_QUESTS){const event=s.standaloneEvents.events[q.eventId];demand(record(event)&&['available','accepted','completed','failed','missed'].includes(event.status),'単発依頼状態');}}
    demand(s.battleSelected===undefined?s.selected.length<=BATTLE_LIMIT:Array.isArray(s.battleSelected)&&s.battleSelected.length<=BATTLE_LIMIT&&new Set(s.battleSelected).size===s.battleSelected.length&&s.battleSelected.every(id=>s.selected.includes(id)),'戦闘出場者');
    if(s.playerProfile!==undefined){
      const p=s.playerProfile;
      demand(p?.returningPlayer===undefined||typeof p.returningPlayer==='boolean','初回作成の履歴');
      demand(p?.firstLife===undefined||typeof p.firstLife==='boolean'&&(!p.firstLife||p.created&&p.job==='job_porter'),'初代の主人公');
      demand(record(p)&&typeof p.created==='boolean'&&(!p.created||(typeof p.memberId==='string'&&Object.hasOwn(s.characters||{},p.memberId)&&typeof p.name==='string'&&p.name.length>=1&&p.name.length<=16&&['human','elf','dwarf'].includes(p.race)&&['job_warrior','job_scout','job_mage','job_porter'].includes(p.job)&&['female','male'].includes(p.sex))),'主人公設定');
    }
    if(s.tutorial!==undefined){
      const tu=s.tutorial;
      demand(record(tu)&&typeof tu.active==='boolean'&&typeof tu.completed==='boolean'&&typeof tu.skipped==='boolean'&&typeof tu.introShown==='boolean','チュートリアル状態');
    }
  }

  function validateInventoryVersion(s,version) {
    if(version===1)demand(record(s.inventory)&&Object.keys(s.inventory).length===2&&integer(s.inventory.potion,0,99)&&integer(s.inventory.ether,0,99),'アイテム');
    else demand(!Object.hasOwn(s,'inventory'),'旧共通在庫と個人所持の重複');
  }

  function validateBuriedIds(ids,registeredId){
    demand(Array.isArray(ids)&&new Set(ids).size===ids.length&&ids.every(id=>id===registeredId||B.roster.some(t=>t.id===id)),'埋葬済みの候補者');
  }
  function validatePredecessor(p){
    demand(record(p)&&B.recruitRoster.some(t=>t.id===p.memberId)&&typeof p.name==='string'&&p.name.trim().length>0&&p.name.length<=16&&typeof p.hire==='boolean','初代の人物情報');
  }
  function validateRoster(s,version) {
    demand(Array.isArray(s.history)&&s.history.length<=200&&s.history.every(x=>typeof x==='string'),'履歴');
    demand(s.updatePlanRevision===undefined||s.updatePlanRevision===1,'未対応の候補者形式');
    const expected=s.updatePlanRevision===1?[...B.recruitRoster,...(B.legacyRoster.some(t=>Object.hasOwn(s.characters||{},t.id))?B.legacyRoster:[])]:B.legacyRoster;
    demand(s.practiceVisit===undefined||s.firstBandageDelivered&&['home','left','away'].includes(s.practiceVisit),'初帰還');
    demand(s.bookUsed===undefined||(s.bookUsed===true&&!s.registrationBook&&!s.missedBook),'登録書使用済み');
    demand(s.missedBook===undefined||(s.missedBook===true&&!s.registrationBook&&!s.registeredMember),'登録書未取得');
    demand(s.registrationBook===undefined||s.registrationBook===true&&!s.registeredMember,'隊員登録書');
    if(s.registeredMember!==undefined){
      const m=s.registeredMember;
      demand(record(m)&&registrationTemplate(m.id)&&registrationVoiceKeys.includes(m.voiceKey)&&typeof m.name==='string'&&m.name.length>=1&&m.name.length<=16&&m.name===m.name.trim()&&!/[\u0000-\u001f]/.test(m.name),'登録隊員');
      expected.push(template(m.id));
    }
    if(s.buriedRecruitIds!==undefined)validateBuriedIds(s.buriedRecruitIds,s.registeredMember?.id);
    if(s.predecessor!==undefined)validatePredecessor(s.predecessor);
    const playerId=s.playerProfile?.memberId;
    if(playerId?.endsWith('_successor')){
      const base=playerId.slice(0,-'_successor'.length);
      demand(template(playerId)&&(formerPlayer(s,base)||s.buriedRecruitIds?.includes(base)),'後継者');
      expected.push(template(playerId));
    }
    demand(s.selected.every(id=>availableMember(s,id)),'ギルドの人物');
    demand(record(s.characters)&&Object.keys(s.characters).length===expected.length&&expected.every(t=>Object.hasOwn(s.characters,t.id)),'キャラ一覧');
    demand(s.selected.every(id=>Object.hasOwn(s.characters,id)),'編成の人物');
    for(const t of expected) {
      const c=s.characters[t.id];demand(record(c)&&c.id===t.id&&c.race===(t.race??bases[buildKey(t)].race)&&((c.element===undefined)||['fire','water','earth','none'].includes(c.element))&&(t.sex===undefined?c.sex===undefined:c.sex===t.sex)&&Object.keys(c).every(k=>['id','equipmentRevision','combatRevision','element','race','sex','weapon','armor','accessory1','accessory2','leftHand','head','lowerBody','feet','hp','mp','def','xp','level','statPoints','skillPoints','allocations','trained','rescueExclusive','rescueUntil','buried','roadPoison',...(version>=2?['inventory']:[])].includes(k)),'キャラ情報');
      demand(c.trained===undefined||(record(c.trained)&&['str','int','agi'].every(k=>integer(c.trained[k]))),'短期訓練ボーナス');
      demand(c.rescueExclusive===undefined||(c.rescueExclusive===true&&c.hp===0),'救命期限方式');
      demand(c.rescueUntil===undefined||(integer(c.rescueUntil)&&c.hp===0&&(t.job!=='job_porter'||c.buried===true||c.rescueExclusive===true)),'救命期限');
      demand(c.buried===undefined||(c.buried===true&&expired(s,c)&&!s.selected.includes(t.id)),'埋葬記録');
      demand(c.def===undefined||integer(c.def),'キャラDEF');
      if(version>=2){
        demand(record(c.inventory),'個人の所持品');
        demand(!Object.keys(c.inventory).some(id=>(getGear(id)?.type==='empty'||getGear(id)?.virtualDefault)),'所持品に空の装備枠が含まれています。元セーブと現在の進行は変更していません。正常な別セーブを選んでください');
        demand(c.roadPoison===undefined||c.roadPoison===true,'街道の毒');
        demand(Object.entries(c.inventory).every(([id,count])=>Cargo.isKey(id)?Cargo.validEntry(s,t.id,id,count):(carriedItems.some(item=>item.id===id)||getGear(id)&&getGear(id).type!=='empty')&&integer(count,1,1e10)),'個人の所持品');
      }
      demand(c.equipmentRevision===undefined||c.equipmentRevision===2,'装備移行版');
      demand(c.combatRevision===undefined||c.combatRevision===1,'戦闘スキル移行版');
      demand(record(c.allocations)&&Object.keys(c.allocations).length===3&&['str','int','agi'].every(k=>integer(c.allocations[k])),'能力配分');
      demand(integer(c.xp)&&c.level===1+Math.floor(c.xp/100)&&integer(c.statPoints)&&integer(c.skillPoints),'キャラ成長');
      demand(c.statPoints+Object.values(c.allocations).reduce((a,b)=>a+b,0)===earnedPoints(s,c.id,c.level)&&c.skillPoints===c.level-1,'獲得ポイント');
      if(getGear(c.weapon)?.type==='bow')demand(!c.leftHand||c.leftHand==='empty-leftHand',`弓は両手装備です。${c.id} の左手 ${c.leftHand} と競合しています。元セーブと現在の進行は変更していません。旧版で左手を空けて別名保存してから読み込んでください`);
      demand(getGear(c.leftHand)?.type!=='bow',`弓は右手に装備して両手を占有します。${c.id} の左手 ${c.leftHand} は自動移動・破棄しません。元セーブを保持し、旧版で右手へ移して左手を空け、別名保存してください`);
      for(const slot of Object.keys(S.slots)){const id=c[S.storage(slot)];demand(id===undefined||typeof id==='string'&&!!getGear(id)&&S.allowed(getGear(id)).includes(slot),'保存された装備枠');}
      const eq=equipment(c),used=[];demand(getGear(eq.rightHand)?.hands!==2||eq.leftHand==='empty-leftHand','両手装備の占有競合');for(const [slot,id] of Object.entries(eq)){const g=getGear(id);demand(!!g&&S.allowed(g).includes(slot),'装備枠');demand(eligibility(s,c.id,id).ok,'装備条件');if(!id.startsWith('empty-')){demand(!used.some(old=>old.id===S.identity(id)&&!separateHandCopies(g,old.slot,slot)),'装備の二重使用');used.push({id:S.identity(id),slot});}}
      demand(eligibility(s,c.id,c.weapon).ok&&eligibility(s,c.id,c.armor).ok,'装備条件');
      const st=stats(c);demand(integer(c.hp,0,st.max)&&integer(c.mp,0,st.maxMp),'HP/MP');
    }
  }

  function validateQuest(s) {
    demand(s.activeQuest===null||record(s.activeQuest),'依頼');
    if(s.activeQuest) {
      const q=s.activeQuest;demand(typeof q.id==='string'&&typeof q.name==='string'&&typeof q.client==='string'&&typeof q.cargo==='string'&&typeof q.text==='string','依頼内容');
      if(Object.hasOwn(q,'cargoItemId')||Object.hasOwn(q,'cargoOwnerId'))demand(q.cargoItemId===Cargo.key(q.token)&&template(q.cargoOwnerId)?.job==='job_porter'&&Cargo.carriers(s).length===1&&Cargo.carriers(s)[0]===q.cargoOwnerId,'依頼荷物と所持者');
      if(q.id===Emma.id)demand(Emma.validJob(s,q),'エマの工房の依頼条件');
      if(Silver.isSilver(q)||q.materialReward!==undefined)demand(Silver.isSilver(q)&&q.cargoItemId&&Silver.valid(q,northSilver.price),'素材便の契約');
      if(parcelQuest(q)){
        demand(s.relayWaymarks&&!s.relayParcelsDelivered&&q.from===relay.id&&q.deadline===parcels.deadline&&q.xp===parcels.xp,'峠の染料便');
        const first=q.firstStop;
        demand((first===undefined||relayTowns.includes(first))&&q.to===(first==='north'?'west':'north')&&q.weight===(first==='north'?8:first==='west'?1:9)&&q.reward===(first==='west'?parcelBoxFirstReward:parcels.reward),'峠の染料便の残荷と報酬');
      }
      demand((parcelQuest(q)?relayTowns.includes(q.to):signalQuest(q)?signalAvailable(s)&&q.from===outpost.id&&q.to==='south':reconQuest(q)?s.bridgeDefenseCompleted&&!s.outpostReconCompleted&&q.from===outpost.id&&q.to===outpost.id:s.cargoRevision===1?getPlace(q.from)&&getPlace(q.to)&&routes[q.from]?.includes(q.to):q.from===s.location&&destinations(s).some(p=>p.id===q.to))&&integer(q.reward,0,10000)&&integer(q.xp,0,1000)&&q.token===s.sequence,'依頼条件');
      if(reconQuest(q))demand(q.weight===0&&q.deadline===0&&q.reward===180&&q.xp===120&&s.journey,'偵察条件');
      else if(signalQuest(q))demand(q.weight===0&&q.deadline===0&&q.reward===300&&q.xp===120,'狼煙の依頼条件');
      else if(bountyQuest(q))demand(s.completed>=1&&!s.bountyCompleted&&q.from==='east'&&q.to==='astaris'&&q.weight===0&&q.deadline===0&&q.reward===120&&q.xp===0,'印判屋の依頼条件');
      else if(rescueQuest(q))demand(s.completed>=1&&!s.northRescueCompleted&&q.from==='astaris'&&q.to==='north'&&q.weight===0&&q.deadline===0&&q.reward===180&&q.xp===100,'雪道の救出条件');
      else if(bridgeQuest(q)){
        demand(s.completed>=1&&!s.bridgeDefenseCompleted&&q.from==='astaris'&&q.to==='south'&&q.weight===0&&q.deadline===0&&q.reward===180&&q.xp===100,'古橋の依頼条件');
      }else demand(integer(q.deadline,1,100)&&integer(q.weight,1,100),'配達の依頼条件');
      demand(q.legacyBalance===undefined||q.legacyBalance===true&&s.balanceRevision===1,'旧便の条件');
      demand(q.rewardRevision===undefined||q.rewardRevision===1,'依頼報酬形式');
      demand(q.rewardType===undefined||['money','experience'].includes(q.rewardType),'依頼報酬種別');
      if(q.usedSupplies!==undefined)demand(q.id===repairCrateId&&record(q.usedSupplies)&&Object.entries(q.usedSupplies).every(([id,n])=>items.some(i=>i.id===id)&&integer(n,1,1e10)),'部品箱の使用品記録');
      if(q.roadDecision!==undefined){
        const d=q.roadDecision;
        demand(northJob(s,q)&&record(d)&&d.eventId===forkId(q)&&d.questToken===q.token&&d.partyId===Clock.first&&d.stage===1&&
          ['speed','growth'].includes(d.choice)&&['short','safe'].includes(d.route)&&Array.isArray(d.members)&&d.members.length>=2&&
          new Set(d.members).size===d.members.length&&d.members.every(id=>typeof id==='string'&&Object.hasOwn(s.characters,id)),'北街道の選択');
      }
      if(q.crateGuard!==undefined)demand(q.id===repairCrateId&&typeof q.crateGuard==='string'&&Object.hasOwn(s.characters,q.crateGuard)&&template(q.crateGuard).job!=='job_porter','部品箱の負傷護衛');
      if(q.crateChoice!==undefined)demand(q.crateGuard&&['short','treat','safe'].includes(q.crateChoice),'部品箱の街道選択');
      if(q.elapsedHours!==undefined)demand(integer(q.elapsedHours),'依頼経過時間');
      demand(q.linkupQualityGuard===undefined||typeof q.linkupQualityGuard==='boolean','連結荷守り状態');
      demand(q.linkupQualityGuardUsed===undefined||typeof q.linkupQualityGuardUsed==='boolean','連結荷守り消費状態');
      if(fieldQuest(q)||reconQuest(q))demand(q.cargoItemId===undefined&&q.cargoOwnerId===undefined,'防衛・偵察依頼は荷物なし');
      else if(s.cargoRevision===1)demand(q.cargoItemId===Cargo.key(q.token)&&Cargo.carriers(s).length===1,'荷物形式');
      demand(s.phase!=='result','報酬の二重取得');
    }
  }

  function validateConsumables(s,version) {
    if(version>=2)demand(Object.entries(inventoryTotals(s,Object.keys(s.characters))).every(([id,count])=>integer(count+I.count(s.warehouse,id),0,99)),'消耗品合計（従来の99個上限）');
  }

  function validateJourney(s) {
    const tripPhases=['road','deployment','battle','camp','arrival'];
    if(tripPhases.includes(s.phase))demand(record(s.journey)&&s.rollback!==null,'進行中の旅');
    if(s.phase==='town')demand(s.journey===null&&s.battle===null&&s.result===null&&!!s.rollback===!!s.activeQuest,'街の状態');
    if(s.result?.scenario===SIGNAL_ID&&s.result.outcome==='success')demand(s.signalCompleted&&s.result.gold===300&&s.result.rp===120&&['rope_cut','signal_stopped'].includes(s.result.signalOutcome),'狼煙の報酬');
    if(s.result?.scenario===BOUNTY_ID&&s.result.outcome==='success'){
      const captured=s.result.bountyOutcome==='bounty_capture';
      demand(s.bountyCompleted&&(captured||s.result.bountyOutcome==='bounty_kill')&&s.result.gold===(captured?120:60),'印判屋の賞金精算');
    }
    if(s.result?.scenario===waymarks.id)demand(s.relayWaymarks&&s.result.outcome==='success'&&s.result.location===relay.id&&s.result.hours===waymarkMethods[s.relayWaymarks].hours&&s.result.gold===waymarks.reward&&s.result.rp===waymarks.xp,'道標点検の精算');
    if(s.result?.scenario===manifest.id)demand(s.relayManifestChecked&&s.result.outcome==='success'&&s.result.location==='west'&&s.result.hours===manifest.hours&&s.result.gold===manifest.reward&&s.result.rp===manifest.xp,'荷札照合の精算');
    if(s.result?.settlement!==undefined){
      const b=s.result.settlement;
      demand(record(b)&&['late','success'].includes(s.result.outcome)&&['experience','money'].includes(s.result.rewardType)&&
        integer(b.gross)&&b.gross===s.result.gold&&integer(b.paid)&&integer(b.remaining)&&
        b.net===b.gross-b.paid&&integer(s.result.xp),'配達精算の明細');
    }
    if(s.result?.wagesPaid!==undefined)demand([BRIDGE_ID,RESCUE_ID,BOUNTY_ID,SIGNAL_ID,waymarks.id,manifest.id].includes(s.result.scenario)&&s.result.outcome==='success'&&integer(s.result.wagesPaid),'防衛精算の雇用費');
    if(s.phase==='result')demand(record(s.result)&&['success','late','travel','failed'].includes(s.result.outcome)&&s.activeQuest===null&&s.rollback===null&&s.battle===null,'結果');
    if(s.journey!==null) {
      const j=s.journey;demand(record(j)&&getPlace(j.origin)&&getPlace(j.destination)&&(signalQuest(s.activeQuest)?j.origin===outpost.id&&j.destination==='south'&&j.stage===0&&!j.returning:reconQuest(s.activeQuest)?j.origin===outpost.id&&j.destination===outpost.id&&!j.returning:j.returning===true?j.destination===j.origin&&routes[j.origin]?.includes(j.outboundDestination)&&['short','safe'].includes(j.outboundRoute)&&j.stage>=1:j.origin!==j.destination&&routes[j.origin]?.includes(j.destination)),'旅の経路');
      demand(j.returning===undefined||typeof j.returning==='boolean','帰路状態');
      demand(j.outboundRoute===undefined||['short','safe'].includes(j.outboundRoute),'通過経路');
      demand(Array.isArray(j.history)&&j.history.every(x=>typeof x==='string')&&validSelection(j.selected)&&JSON.stringify(j.selected)===JSON.stringify(s.selected),'旅の編成');
      demand(j.legacyBalance===undefined||j.legacyBalance===true&&j.questless&&s.balanceRevision===1,'旧回送の条件');
      demand(integer(j.hours)&&integer(j.stage,0,2)&&j.token===s.sequence&&['convoy','flank'].includes(j.formation)&&typeof j.questless==='boolean','旅の条件');
      demand(s.phase==='result'||j.questless===!s.activeQuest,'依頼の有無');
      demand(s.phase==='result'||s.location===j.origin,'出発地点');
      demand(j.phase===(s.phase==='arrival'?'delivery':s.phase),'旅の段階');
      demand(integer(j.potions,0,99)&&record(j.job)&&typeof j.job.name==='string'&&integer(j.job.deadline,fieldQuest(s.activeQuest)||reconQuest(s.activeQuest)?0:1,100000000)&&integer(j.job.reward),'旅の荷物');
      if(s.activeQuest)demand(j.job.id===s.activeQuest.id&&j.job.name===s.activeQuest.name&&j.job.deadline===s.activeQuest.deadline&&j.job.reward===s.activeQuest.reward&&(s.cargoRevision===1||j.destination===s.activeQuest.to),'旅と依頼の一致');
      if(j.questless)demand(j.job.name==='未受注の移動'&&j.job.deadline===100000000&&j.job.reward===0&&Object.keys(j.job).length===3,'未受注の旅情報');
      if(j.banditAmbush!==undefined)demand(j.banditAmbush===true&&j.origin==='astaris'&&j.job.id==='astaris-east-0-0','初配達の待ち伏せ');
      demand(typeof j.rested==='boolean','休息状態');
      if(j.campFocusId!==undefined)demand(j.selected.includes(j.campFocusId),'重点手当ての対象');
      if(j.campCareTrial!==undefined)demand(j.campCareTrial===true&&j.stage>=1&&j.job.id==='standalone-kiln','野営試遊の行程');
      if(j.party!==null){
        demand(Array.isArray(j.party)&&j.party.length===s.selected.length&&JSON.stringify(j.party.map(u=>u.id))===JSON.stringify(s.selected),'旅のHP記録');
        for(const u of j.party){const st=stats(s.characters[u.id]);demand(['name','role','icon','image'].every(k=>typeof u[k]==='string'&&u[k].length>0),'旅のキャラ表示');demand(u.job===template(u.id).job&&u.max===st.max&&u.maxMp===st.maxMp&&integer(u.hp,0,st.max)&&integer(u.mp,0,st.maxMp),'旅のHP/MP');}
      }
      if(reconQuest(s.activeQuest)){
        demand(s.phase!=='arrival'&&(j.stage<2||s.phase==='camp')&&!j.rested&&(!j.stage||['short','safe'].includes(j.outboundRoute)),'偵察の進行');
        if(s.phase==='camp')demand([1,2].includes(j.stage)&&['short','safe'].includes(j.route),'偵察情報');
      }else if(['camp','arrival'].includes(s.phase))demand(Array.isArray(j.party)&&j.party.length===s.selected.length&&j.stage===(s.phase==='arrival'?2:1),'野営・到着');
      if(s.phase==='road')demand(j.stage<2,'街道の区間');
    } else demand(['town','result'].includes(s.phase),'旅情報なし');
  }

  function validField(s){
    try{validateBattle(s,VERSION);return true;}catch{return false;}
  }
  function validateBattle(s,version) {
    if(s.battle!==null) {
      const b=s.battle,j=s.journey,ids=battleIds(s);demand(record(b)&&['deployment','battle'].includes(s.phase)&&b.campaignToken===j.token&&b.campaignStage===j.stage,'戦闘の対応');
      if(b.freightHits!==undefined)demand(integer(b.freightHits),'荷物被弾数');
      if(rescueQuest(s.activeQuest)){
        demand(j.destination==='north'&&j.stage===0&&!j.returning&&b.rescue?.pickup===27&&b.rescue.burden===RESCUE_BURDEN&&typeof b.rescue.carried==='boolean'&&(!b.deploying||!b.rescue.carried),'雪道の救出状態');
        if(b.rescue.carried){
          const carrier=b.units.find(u=>u.side==='ally'&&u.job==='job_porter'&&u.id===b.rescue.carrierId);
          demand(carrier&&carrier.carriedWeight===carriedWeight(s,carrier.id).total+b.rescue.burden,'運び屋の搬送荷重');
        }
      }else demand(b.rescue===undefined,'依頼外の救出戦');
      if(signalQuest(s.activeQuest)){
        const f=b.beacon;
        // In-progress battles keep the rope they started with.
        demand([46,49].includes(f?.rope)&&f.targetId==='enemy-archer'&&typeof f.cut==='boolean'&&integer(f.turns,0,3)&&!(f.cut&&f.turns===3),'狼煙の火床');
        demand(!b.deploying||(!f.cut&&f.turns===0&&b.units.every(u=>u.side!=='ally'||B.boardOf(u.pos)==='ally')),'狼煙の初期配置');
        demand(['enemy-archer','enemy-guard','enemy-mage'].every(id=>b.units.some(u=>u.id===id&&u.side==='enemy'))&&b.reconMedicId==='enemy-mage','狼煙の敵編成');
        demand(B.beaconOutcome(b)=== (['rope_cut','signal_stopped','signal_lit'].includes(b.resultKind)?b.resultKind:null),'狼煙の終了判定');
      }else demand(b.beacon===undefined,'依頼外の狼煙');
      if(bountyQuest(s.activeQuest)){
        // An encounter saved on the previous layout still uses exit 29.
        demand(j.stage===0&&!j.returning&&b.bounty?.net===17&&[8,29].includes(b.bounty.exit)&&b.bounty.targetId==='enemy-scout'&&b.units.filter(u=>u.side==='enemy').length===1&&b.units.some(u=>u.id===b.bounty.targetId&&u.side==='enemy'),'印判屋の戦場');
        demand(B.bountyOutcome(b)===(b.resultKind?.startsWith('bounty_')?b.resultKind:null),'印判屋の終了判定');
      }else demand(b.bounty===undefined,'依頼外の印判屋');
      if(bridgeQuest(s.activeQuest))demand(j.destination==='south'&&j.stage===0&&!j.returning&&b.defense?.anchor===24&&integer(b.defense.turnsLeft,0,3)&&(!b.deploying||b.defense.turnsLeft===3),'古橋の防衛状態');
      else demand(b.defense===undefined,'依頼外の防衛戦');
      if(sluiceEncounter(s,j)){
        const plan=sluiceLayout(j),gate=b.sluice;
        demand(record(gate) && gate.lever===plan.lever && gate.exit===plan.exit && gate.route===plan.route &&
          (gate.relayUsed===undefined || (gate.relayUsed===true && !b.deploying)) &&
          typeof gate.open==='boolean' && (!gate.open || (!b.deploying && b.units.some(u=>B.operatesSluiceLever(u, gate)))),'水門の状態');
      }else demand(b.sluice===undefined,'依頼外の水門');
      demand(b.formationVersion===undefined||[1,2,3].includes(b.formationVersion)&&['convoy','flank'].includes(b.formationKind)&&b.formationKind===j.formation&&(b.formationVersion!==1||s.phase==='battle'),'陣形条件の版');
      demand(b.formationVersion!==undefined||b.formationKind===undefined,'陣形条件の版なし');
      demand(version<3||b.formationVersion===3&&b.formationBasis==='porter_relative','陣形基準');
      demand(Array.isArray(b.units)&&b.units.length>=(s.phase==='deployment'?1:2)&&b.units.length<=10&&new Set(b.units.map(u=>u.id)).size===b.units.length,'戦闘人数');
      demand(JSON.stringify(b.units.filter(u=>u.side==='ally').map(u=>u.id))===JSON.stringify(ids),'味方の一致');
      demand(b.units.some(u=>u.side==='enemy')&&b.units.every(u=>['ally','enemy'].includes(u.side)),'敵味方');
      if(b.freightFailed!==undefined)demand(b.freightFailed===true&&b.cargoOwnerId&&b.units.some(u=>u.id===b.cargoOwnerId&&u.hp===0),'荷担当戦闘不能');
      if(b.cargoOwnerId!==undefined){
        demand(b.cargoOwnerId===s.activeQuest?.cargoOwnerId&&s.selected.includes(b.cargoOwnerId)&&
          b.units.every(u=>!!u.carriesFreight===(u.id===b.cargoOwnerId)),'配置と荷物の所有者');
      }
      demand(b.playerId===undefined||(s.playerProfile?.created&&b.playerId===s.playerProfile.memberId),'戦闘中の主人公');
      if(b.reconMedicId!==undefined)demand((signalQuest(s.activeQuest)||reconQuest(s.activeQuest)&&j.stage===0&&j.route==='short')&&b.reconMedicId==='enemy-mage'&&b.units.some(u=>u.id===b.reconMedicId&&u.side==='enemy'&&integer(u.mp,0,B.skillCost(u))),'偵察の衛生兵');
      if(b.standardBearerId!==undefined)demand(reconQuest(s.activeQuest)&&j.stage===1&&j.route==='short'&&b.standardBearerId==='enemy-archer'&&b.units.some(u=>u.id===b.standardBearerId&&u.side==='enemy'),'偵察の旗持ち');
      if(j.banditAmbush&&!j.returning&&j.stage===1)demand(b.banditChiefId==='enemy-guard'&&b.units.some(u=>u.id===b.banditChiefId&&u.side==='enemy'&&u.rank==='strong'),'初配達の頭目');
      else demand(b.banditChiefId===undefined,'待ち伏せ以外の頭目');
      demand(b.commandGauge===undefined||integer(b.commandGauge,-1,3),'号令ゲージ');
      if(b.field!==undefined)demand(record(b.field)&&b.field.index===Field.select(s,j)&&Field.valid(b),'街道盤面');
      else demand(b.units.every(u=>u.focus===undefined&&u.roadRole===undefined),'街道限定効果');
      if(b.roadCaster!==undefined)demand(j.stage===1&&!j.returning&&b.units.some(u=>u.side==='enemy'&&u.id===b.roadCaster),'詠唱者');
      if(b.bankVolley!==undefined)demand(j.destination==='south'&&b.roadCaster&&Array.isArray(b.bankVolley)&&b.bankVolley.join(',')==='43,44,45','南の街道の予兆');
      if(b.hardThreat!==undefined){
        const t=b.hardThreat;
        demand(record(t)&&t.campaign===true&&b.roadCaster!==undefined&&t.caster===b.roadCaster&&typeof t.active==='boolean'&&
          Array.isArray(t.cells)&&t.cells.length>=2&&t.cells.length<=3&&new Set(t.cells).size===t.cells.length&&t.cells.every(p=>integer(p,0,49))&&
          t.interrupts===0&&t.delayUsed===false&&[null,'interrupted','caster_defeated','landed'].includes(t.resolved),'街道の詠唱状態');
      }
      for(const u of b.units){
        for(const key of ['roadPoison','marchOrder','assaultOrder','guardOrder'])demand(u[key]===undefined||u[key]===true,'戦闘の状態効果');
        for(const [key,max] of [['slowTurns',3],['hawkTurns',[1,2].includes(b.apVersion)&&u.id===b.actor&&b.apTurn?.used?.includes('tool')?3:2],['blindTurns',2]])demand(u[key]===undefined||integer(u[key],1,max),'戦闘の効果残り手数');
      }
      demand(require('./battle-ap.cjs').valid(b),'戦闘AP');
      demand(integer(b.actions)&&record(b.potions)&&integer(b.potions.ally,0,99)&&integer(b.potions.enemy,0,99)&&Array.isArray(b.log)&&b.log.every(line=>typeof line==='string')&&Array.isArray(b.recentEnemies)&&b.recentEnemies.every(e=>record(e)&&typeof e.name==='string'&&typeof e.action==='string'),'戦闘資源');
      demand(b.ethers===undefined||integer(b.ethers,0,99),'戦闘エーテル');
      if(version>=2){
        demand(record(b.itemInventories)&&Object.keys(b.itemInventories).length===ids.length&&ids.every(id=>record(b.itemInventories[id])&&Object.keys(b.itemInventories[id]).every(key=>items.some(item=>item.id===key))&&items.every(item=>item.effect&&b.itemInventories[id][item.id]===undefined||integer(b.itemInventories[id][item.id],0,99)&&b.itemInventories[id][item.id]<=I.count(s.characters[id].inventory,item.id))),'戦闘の個人所持品');
        const remaining=id=>ids.reduce((n,uid)=>n+b.itemInventories[uid][id],0);
        demand(remaining('potion')===b.potions.ally&&remaining('ether')===b.ethers,'戦闘残数と個人所持の一致');
      }
      demand(b.logDropped===undefined||integer(b.logDropped,0,Number.MAX_SAFE_INTEGER),'省略ログ件数');
      demand(b.freightRepaired===undefined||typeof b.freightRepaired==='boolean','荷守り補修状態');
      demand(b.linkupQualityGuard===undefined||typeof b.linkupQualityGuard==='boolean','連結荷守り状態');
      demand(b.linkupQualityGuardUsed===undefined||typeof b.linkupQualityGuardUsed==='boolean','連結荷守り消費状態');
      demand(b.victoryEffectsApplied===undefined||typeof b.victoryEffectsApplied==='boolean','勝利効果状態');
      demand(b.skillCooldownVersion===undefined||b.skillCooldownVersion===1,'スキルクールタイム形式');
      demand(b.weightRevision===undefined||[1,2].includes(b.weightRevision),'戦闘重量形式');
      demand(b.damageRevision===undefined||b.damageRevision===1,'戦闘属性ダメージ形式');
      demand(b.enemyEquipmentRevision===undefined||[1,2].includes(b.enemyEquipmentRevision),'敵装備形式');
      demand(b.skillEventSequence===undefined||integer(b.skillEventSequence,0,Number.MAX_SAFE_INTEGER),'発動連番');
      if(b.skillEvents!==undefined){
        demand(Array.isArray(b.skillEvents)&&b.skillEvents.length<=100,'発動履歴');
        let prior=0;
        for(const e of b.skillEvents){demand(record(e)&&integer(e.sequence,1,b.skillEventSequence||0)&&e.sequence>prior&&e.type==='skill.activated'&&Object.hasOwn(E.definitions,e.skillId)&&(e.classification===E.definitions[e.skillId].classification||s.updatePlanRevision===undefined&&e.skillId==='skill_item_use'&&e.classification==='active')&&b.units.some(u=>u.id===e.actorId),'発動情報');prior=e.sequence;}
      }
      demand((s.phase==='deployment')===!!b.deploying,'配置段階');
      demand(b.result===null||typeof b.result==='string','戦闘結果');
      const alivePositions=[];
      for(const u of b.units) {
        const base=template(u.side==='enemy'?u.id.replace(/^enemy-/, ''):u.id);demand(!!base,'戦闘キャラ');
        if(u.side==='enemy' && u.portraitKey!==undefined){
          const match=appearances.candidates(base,u.rank).find(row=>row.portraitKey===u.portraitKey);
          demand(match && u.job===match.job && u.sex===match.sex && u.race===match.race && u.image==='enemy/'+match.portraitKey+'.png','敵の人物設定');
        }else demand(u.job===base.job && (u.side!=='enemy'||u.rank===undefined),'戦闘職業');
        demand(['id','name','role','icon','image'].every(key=>typeof u[key]==='string'&&u[key].length>0),'戦闘表示情報');
        demand(integer(u.max,1,100000000)&&integer(u.hp,0,u.max)&&integer(u.maxMp,0,100000000)&&integer(u.mp,0,u.maxMp)&&integer(u.pos,0,49),'戦闘能力');
        demand(integer(u.atk,0,100000000)&&integer(u.reach,0,10)&&typeof u.agi==='number'&&Number.isFinite(u.agi)&&u.agi>0&&u.agi<=100000000&&typeof u.next==='number'&&u.next>0&&typeof u.tie==='number','戦闘順');
        demand(integer(u.atkFire??0,0,100000000)&&integer(u.atkWater??0,0,100000000)&&integer(u.atkEarth??0,0,100000000),'戦闘属性ATK');
        demand(u.equippedSkill===undefined||u.equippedSkill===null||Object.hasOwn(skills,u.equippedSkill),'装備スキル');
        demand(u.canInvade===undefined||typeof u.canInvade==='boolean','旧侵入能力');
        demand(u.canDeployEnemySide===undefined||typeof u.canDeployEnemySide==='boolean','敵陣初期配置能力');
        demand(u.side!=='enemy'||u.canDeployEnemySide===undefined,'敵の初期配置能力');
        demand(u.skipNextTurn===undefined||typeof u.skipNextTurn==='boolean','足払いの次回スキップ状態');
        const skillOptions=B.activeSkillOptions(u),optionKeys=new Set(skillOptions.map(option=>option.key));
        if(u.pendingStamp!==undefined){
          const pending=u.pendingStamp;
          demand(record(pending)&&Object.keys(pending).every(key=>['key','center','origin','cells'].includes(key))&&integer(pending.origin,0,49)&&integer(pending.center,0,49)&&skillOptions.some(option=>option.key===pending.key&&option.id==='skill_stamp')&&isDeepStrictEqual(pending.cells,B.stampCells({pos:pending.origin},pending.center))&&pending.cells.length>0,'スタンプの予約');
          demand(!b.result,'終了後の予約');
        }
        demand(u.selectedSkillKey===undefined||typeof u.selectedSkillKey==='string'&&skillOptions.some(option=>option.key===u.selectedSkillKey&&option.id===u.selectedSkill),'選択スキルの付与元');
        demand(u.skillCooldowns===undefined||record(u.skillCooldowns)&&Object.entries(u.skillCooldowns).every(([key,value])=>optionKeys.has(key)&&(value===1||value===2&&[1,2].includes(b.apVersion)&&u.id===b.actor&&b.apTurn?.used?.includes('skill'))),'スキルのクールタイム');
        demand(!b.result||u.skillCooldowns===undefined||Object.keys(u.skillCooldowns).length===0,'終了後のクールタイム');
        for(const key of ['firstMoveUsed','returnUsed'])demand(u[key]===undefined||typeof u[key]==='boolean','一戦の使用状態');
        const returnOptions=B.returnSkillOptions(u),returnKeys=new Set(returnOptions.map(option=>option.key));
        demand(u.selectedReturnSkillKey===undefined||typeof u.selectedReturnSkillKey==='string'&&returnKeys.has(u.selectedReturnSkillKey),'選択した帰還の付与元');
        demand(u.returnUsedGrants===undefined||record(u.returnUsedGrants)&&Object.entries(u.returnUsedGrants).every(([key,value])=>returnKeys.has(key)&&value===true),'帰還の使用済み付与元');
        demand(!u.returnUsed||u.returnUsedGrants===undefined||returnOptions.every(option=>u.returnUsedGrants[option.key]===true),'旧帰還使用状態の整合');
        demand(u.effects===undefined||Array.isArray(u.effects)&&new Set(u.effects).size===u.effects.length&&u.effects.every(id=>(id==='skill_invasion'||id==='skill_return_home'||E.definitions[id]?.classification==='passive')),'装飾効果');
        demand(u.covers===undefined||Array.isArray(u.covers)&&u.covers.length<=2&&new Set(u.covers).size===u.covers.length&&u.covers.every(id=>id!==u.id&&b.units.some(t=>t.id===id&&t.side===u.side)),'防衛線');
        demand(u.skillStage===undefined||integer(u.skillStage,1,100000000),'旧スキル段階');
        demand(integer(u.def??0)&&integer(u.defFire??0)&&integer(u.defWater??0)&&integer(u.defEarth??0)&&['fire','water','earth','none',undefined].includes(u.element),'戦闘DEF・属性');
        demand(typeof u.guard==='boolean'&&(u.cover===null||typeof u.cover==='string'&&b.units.some(t=>t.id===u.cover&&t.side===u.side))&&(u.boost===undefined||typeof u.boost==='boolean'),'戦闘支援状態');
        if(version<3&&u.intent!==undefined){
          const intent=u.intent;demand(record(intent)&&['action_move','action_attack','action_skill','action_item','action_defend'].includes(intent.kind)&&Array.isArray(intent.cells)&&intent.cells.every(p=>integer(p,0,49)),'行動予告');
          demand(typeof intent.name==='string'&&typeof intent.reason==='string','行動予告の表示');
          demand(intent.target===null||typeof intent.target==='string'||integer(intent.target,0,49),'行動予告対象');
          demand(intent.path===undefined||Array.isArray(intent.path)&&intent.path.every(p=>integer(p,0,49)),'予告経路');
          demand(intent.destination===undefined||intent.destination===null||integer(intent.destination,0,49),'予告移動先');
          const skill=B.activeSkill(u),target=b.units.find(t=>t.id===intent.target);
          if(intent.kind==='action_defend')demand(intent.target===null&&intent.cells.length===0,'防御予告');
          else if(intent.kind==='action_move')demand(integer(intent.target,0,49)&&intent.destination===intent.target&&intent.cells.length===0,'移動予告');
          else if(intent.kind==='action_skill'&&skill==='skill_stamp')demand(integer(intent.target,0,49)&&intent.cells.length>=1&&intent.cells.length<=3,'スタンプ予告');
          else {
            demand(!!target,'予告のキャラ対象');
            const offensive=intent.kind==='action_attack'||intent.kind==='action_skill'&&['skill_snipe','skill_ambush'].includes(skill);
            demand(offensive?target.side!==u.side&&intent.cells.length===1:target.side===u.side&&intent.cells.length===0,'予告の対象陣営');
            if(intent.kind==='action_skill'&&skill==='skill_ambush')demand(Array.isArray(intent.path)&&integer(intent.destination,0,49),'奇襲の経路と着地先');
          }
        }
        if(version<3&&s.phase==='battle'&&u.side==='enemy'&&u.hp>0)demand(record(u.intent),'敵の予告なし');
        demand(version<3||u.intent===undefined,'旧敵行動予告');
        if(u.hp>0)alivePositions.push(u.pos);
        if(u.bridgeHook!==undefined)demand(u.bridgeHook===true&&bridgeQuest(s.activeQuest)&&u.side==='enemy'&&u.id==='enemy-scout'&&B.activeSkill(u)==='skill_grapple','鉤引き役の戦場');
        if(u.side==='enemy'){
          if(b.enemyEquipmentRevision>=1){const loadout=loadoutFor(u),weapon=getGear(loadout.weapon),shield=loadout.shield?getGear(loadout.shield):null,gearList=[weapon,...(shield?[shield]:[])],expectedEquipment={rightHand:weapon.id,...(shield?{leftHand:shield.id}:{})},expectedInventory=Object.fromEntries(Object.entries(loadout.inventory).map(([id,count])=>[id,integer(u.inventory?.[id],0,count)]));
            const gearSum=key=>gearList.reduce((n,g)=>n+(g[key]||0),0),weaponRecord=u.attackWeapons?.[0];
            let speed=base.agi;
            if(b.enemyEquipmentRevision===2){
              const wt=enemyWeight(u),limit=bases[buildKey(u)].str,over=wt>limit;
              demand(u.carriedWeight===wt&&u.weightLimit===limit&&u.str===limit&&u.baseAgi===speed&&u.overburdened===over,'敵の装備重量');
              if(over)speed*=0.5;
            }
            demand(u.thrownWeapons===undefined&&u.max===base.max&&u.maxMp===base.mp&&u.atk===weapon.atk&&u.atkFire===weapon.atkFire&&u.atkWater===weapon.atkWater&&u.atkEarth===weapon.atkEarth&&u.agi===speed&&u.reach===weapon.reach&&u.weapon===weapon.type&&u.element===(elements[base.job]||'none')&&isDeepStrictEqual(u.equipment,expectedEquipment)&&Object.keys(u.inventory||{}).length===Object.keys(loadout.inventory).length&&Object.entries(expectedInventory).every(([id,valid])=>valid)&&Array.isArray(u.attackWeapons)&&u.attackWeapons.length===1&&weaponRecord?.itemId===weapon.id&&['atk','atkFire','atkWater','atkEarth','reach'].every(key=>weaponRecord[key]===(key==='reach'?weapon.reach:weapon[key]||0))&&['def','defFire','defWater','defEarth'].every(key=>u[key]===gearSum(key))&&u.equippedSkill===undefined&&u.effects===undefined&&u.activeSkills===undefined&&u.selectedSkill===undefined&&(u.skillSources===undefined||isDeepStrictEqual(normalizedSkillSources(u.skillSources),enemySkillSources(u))),'敵の装備・能力');
          }else demand(u.thrownWeapons===undefined&&u.max===base.max&&u.maxMp===base.mp&&u.atk===base.atk&&u.agi===base.agi&&u.reach===base.reach&&u.equippedSkill===undefined&&u.weapon===base.weapon&&u.effects===undefined&&u.activeSkills===undefined&&u.selectedSkill===undefined&&(u.skillSources===undefined||isDeepStrictEqual(normalizedSkillSources(u.skillSources),enemySkillSources(u)))&&u.attackWeapons===undefined&&u.attackBonus===undefined,'敵の基本能力');
        }
        if(u.side==='ally'){
          const equippedCharacter=clone(s.characters[u.id]);
          if(u.thrownWeapons!==undefined){
            demand(record(u.thrownWeapons)&&Object.keys(u.thrownWeapons).length>0&&Object.entries(u.thrownWeapons).every(([slot,id])=>['rightHand','leftHand'].includes(slot)&&id==='javelin-wood'&&equipment(equippedCharacter)[slot]===id),'投げ槍の回収状態');
            for(const slot of Object.keys(u.thrownWeapons))equippedCharacter[S.storage(slot)]='empty-'+slot;
          }
          const st=stats(equippedCharacter);
          // Validate the old thrown-spear definition before the one-time town
          // migration. This is limited to unmarked saves with the old reach and
          // no spearThrow grant; current saves must match the current master.
          if(s.updatePlanRevision===undefined&&u.attackWeapons?.some(w=>w.itemId==='javelin-wood'&&w.reach===3)&&!u.skillSources?.some(source=>source.id==='skill_spear_throw')){
            st.attackWeapons=st.attackWeapons.map(w=>w.itemId==='javelin-wood'?{...w,reach:3,skill:null}:w);
            st.skillSources=st.skillSources.filter(source=>source.itemId!=='javelin-wood');
            st.activeSkills=st.activeSkills.filter(id=>id!=='skill_spear_throw');st.skill=st.activeSkills[0]||null;
            if(st.attackWeapons[0]?.itemId==='javelin-wood')st.reach=3;
          }
          // Pre-update snapshots used an active item-use grant. Validate that old
          // snapshot contract before the one-time migration discards the battle.
          if(s.updatePlanRevision===undefined&&u.activeSkills?.includes('skill_item_use')){
            st.skillSources=st.skillSources.map(source=>source.id==='skill_item_use'?{...source,classification:'active'}:source);
            const supplied=[...new Set(st.skillSources.filter(source=>source.classification==='active'&&source.id!=='skill_return_home').map(source=>source.id))];
            st.activeSkills=u.job==='job_porter'?['skill_formation_boost',...supplied.filter(id=>['skill_item_use','skill_leg_sweep','skill_grapple','skill_pole_vault'].includes(id))]:supplied;
            st.effects=st.effects.filter(id=>id!=='skill_item_use');st.skill=st.activeSkills[0]||null;
          }
          if(s.updatePlanRevision===undefined&&s.characters[u.id].lowerBody==='cloth-lowerBody'&&!u.skillSources?.some(source=>source.id==='skill_secret_pouch')){
            st.skillSources=st.skillSources.filter(source=>!(source.id==='skill_secret_pouch'&&source.itemId==='cloth-lowerBody'));
            st.effects=st.effects.filter(id=>id!=='skill_secret_pouch');
          }
          const downNow=b.units.filter(other=>other.side==='ally'&&other.startedAlive&&other.hp<=0),survivors=b.partyAliveInitial-downNow.length;
          const share=b.weightRevision===2?(b.partyAliveInitial?b.initialDownWeight/b.partyAliveInitial:0):survivors>0?(b.initialDownWeight+downNow.reduce((n,other)=>n+(other.carriedWeight||0),0))/survivors:0;
          const over=(b.weightRevision===2?u.startedAlive:u.hp>0)&&(u.carriedWeight+share>st.str),weightPenalty=over?0.5:1;
          if(b.weightRevision>=1)demand(typeof b.partyAliveInitial==='number'&&typeof b.initialDownWeight==='number'&&typeof u.carriedWeight==='number'&&typeof u.weightLimit==='number'&&typeof u.fallenWeightShare==='number'&&typeof u.overburdened==='boolean'&&typeof u.baseAgi==='number'&&typeof u.startedAlive==='boolean','戦闘重量情報');
          const savedSpeed=b.weightRevision>=1?u.agi===st.speed*weightPenalty:u.agi===st.speed;
          demand(u.max===st.max&&u.maxMp===st.maxMp&&u.atk===st.atk&&savedSpeed&&(!b.weightRevision||u.baseAgi===st.speed&&u.overburdened===over&&u.weightLimit===st.str)&&u.reach===st.reach&&u.equippedSkill===st.skill,'装備能力の一致');
          demand(b.damageRevision!==1||u.atkFire===st.atkFire&&u.atkWater===st.atkWater&&u.atkEarth===st.atkEarth&&u.def===st.def&&u.defFire===st.defFire&&u.defWater===st.defWater&&u.defEarth===st.defEarth&&u.element===st.element,'属性能力の一致');
          demand(s.characters[u.id].equipmentRevision!==2||Array.isArray(u.attackWeapons)&&Array.isArray(u.skillSources)&&Array.isArray(u.activeSkills),'装備計算情報なし');
          const snapshotEquipment=s.characters[u.id].equipmentRevision===2?st.equipment:{weapon:st.equipment.rightHand,armor:st.equipment.upperBody,accessory1:st.equipment.accessory1,accessory2:st.equipment.accessory2};
          demand(u.equipment===undefined||isDeepStrictEqual(u.equipment,snapshotEquipment),'戦闘中の装備枠');
          const savedWeapons=u.attackWeapons?.map(({name,...w})=>w);
          const oldWeapons=st.attackWeapons.map(({name,...w})=>({slot:w.slot,itemId:w.itemId,atk:w.atk,reach:w.reach,skill:w.skill}));
          demand(u.attackWeapons===undefined||isDeepStrictEqual(savedWeapons,b.damageRevision===1?st.attackWeapons.map(({name,...w})=>w):oldWeapons),'通常攻撃武器');
          demand(u.attackBonus===undefined||u.attackBonus===st.attackBonus,'通常攻撃補正');
          demand((u.attackWeapons===undefined)===(u.attackBonus===undefined),'通常攻撃情報');
          demand(u.activeSkills===undefined||JSON.stringify(u.activeSkills)===JSON.stringify(st.activeSkills),'アクティブ一覧');
          demand(u.skillSources===undefined||isDeepStrictEqual(normalizedSkillSources(u.skillSources),st.skillSources),'スキル装備源');
          demand((u.def??0)===(b.damageRevision===1?st.def:(s.characters[u.id].def??0)),'装備DEFの一致');
          demand(u.selectedSkill===undefined||st.activeSkills.includes(u.selectedSkill),'選択スキル');
          demand(u.effects===undefined||JSON.stringify(u.effects)===JSON.stringify(st.effects),'装飾能力の一致');
          demand(version<3?u.canInvade===undefined||u.canInvade===(u.job!=='job_porter'&&st.effects.includes('skill_invasion')):u.canDeployEnemySide===st.effects.includes('skill_invasion'),'侵入権限の一致');
          demand(!s.characters[u.id].accessory1&&!s.characters[u.id].accessory2||u.effects!==undefined,'装飾効果なし');
          demand(!u.firstMoveUsed||st.effects.includes('skill_first_stride'),'先駆けの装備');demand(!u.returnUsed||st.effects.includes('skill_return_home'),'帰還の装備');
          demand(!u.covers?.length||st.activeSkills.includes('skill_defense_line'),'防衛線の装備');
        }
      }
      demand(new Set(alivePositions).size===alivePositions.length,'配置重複');
      demand(b.actor===null||b.units.some(u=>u.id===b.actor&&u.side==='ally'&&u.hp>0),'行動者');
      if(s.phase==='battle'&&!b.result)demand(b.actor!==null,'行動者なし');
      if(b.defense&&!b.result)demand(b.defense.turnsLeft>0&&!B.bridgeBreached(b),'防衛戦の終了判定');
      if(b.result){
        const allies=b.units.filter(u=>u.side==='ally'),porter=allies.find(u=>u.job==='job_porter');
        let valid=false;
        switch(b.resultKind){
          case 'rope_cut': case 'signal_stopped': case 'signal_lit': valid=B.beaconOutcome(b)===b.resultKind;break;
          case 'bounty_kill': case 'bounty_capture': case 'bounty_escape': valid=B.bountyOutcome(b)===b.resultKind;break;
          case 'defense': valid=b.defense?.turnsLeft===0&&porter?.hp>0&&!B.bridgeBreached(b);break;
          case 'breakthrough': valid=B.canBreakThrough(b);break;
          case 'annihilation': valid=!b.rescue&&b.units.filter(u=>u.side==='enemy').every(u=>u.hp===0);break;
          case 'defeat': valid=B.bridgeBreached(b)||(b.rescue&&allies.some(u=>u.id===b.rescue.carrierId&&u.hp===0))||porter?.hp===0||allies.every(u=>u.hp===0);break;
        }
        demand(b.actor===null&&valid,'戦闘結果の不一致');
      }
      demand(Array.isArray(b.deploymentInitial)&&b.deploymentInitial.length===ids.length&&b.deploymentInitial.every(p=>{const u=b.units.find(unit=>unit.id===p.id);return ids.includes(p.id)&&integer(p.pos,0,49)&&(B.boardOf(p.pos)==='ally'||version<3&&u?.canInvade===true||u?.canDeployEnemySide===true);})&&new Set(b.deploymentInitial.map(p=>p.pos)).size===ids.length&&new Set(b.deploymentInitial.map(p=>p.id)).size===ids.length,'初期配置');
    } else demand(!['deployment','battle'].includes(s.phase),'戦闘情報なし');
  }
  // The first failing check determines the error shown when loading a save.
  function validateState(s,depth,version=VERSION) {
    if(depth===0)safeTree(s);
    demand(record(s)&&s.version===version,'バージョン');
    validateWarehouseAndCargo(s);
    validateCampaignProgress(s);
    validateInventoryVersion(s,version);
    validateRoster(s,version);
    validateQuest(s);
    Clock.validate(s,demand,getPlace,validateQuest);
    const permit=s.dispatch?.permit;
    if(permit!==undefined)demand(record(permit)&&integer(permit.token,1)&&permit.token<=s.sequence&&
      /^astaris-(east|west|north|south)-[0-9]+-0$/.test(permit.quest)&&s.completed>=2,'第2隊の開放記録');
    if(s.activeQuest?.dispatchIntro!==undefined)demand(s.activeQuest.dispatchIntro===true&&!permit&&
      s.dispatch?.parties.length===1&&s.completed>=1&&s.activeQuest.from==='astaris'&&
      /^astaris-(east|west|north|south)-[0-9]+-0$/.test(s.activeQuest.id),'第2隊の導入便');
    if(s.dispatch)desk.validate(s,demand,validField);
    validateConsumables(s,version);
    demand(s.rollback===null||record(s.rollback),'復元情報');
    if(s.rollback){demand(depth===0&&s.rollback.rollback===null&&s.rollback.phase==='town'&&s.rollback.activeQuest===null,'復元スナップショット');validateState(s.rollback,1,version);}
    validateJourney(s);
    validateBattle(s,version);
  }
  function serialize(s) {
    demand(s.cargoRevision===1,'保存前に旧形式の読込・移行が必要です');
    const checked=validate(s);if(!checked.ok)throw new Error(checked.error);
    const data=JSON.stringify({format:'5525-native-campaign',version:VERSION,cargoRevision:1,state:s},null,2);
    demand(Buffer.byteLength(data,'utf8')<=MAX_SAVE_BYTES,'保存サイズ');return data;
  }
  function migrateEquipment(s) {
    if(s.rollback)migrateEquipment(s.rollback);
    let changed=false;
    for(const c of Object.values(s.characters)) {
      if(c.equipmentRevision===2)continue;
      const setIds=['sword-wood','sword-iron-1'];
      if(setIds.includes(c.weapon)) {
        demand(!c.leftHand||c.leftHand==='empty-leftHand',`旧剣盾セットの分割先（左手）が ${c.leftHand} と競合しています。元セーブと現在の進行は変更していません。旧版で左手を空けて別名保存してから読み込んでください`);
        c.leftHand=c.weapon==='sword-wood'?'guard-shield-wood':'guard-shield-iron-1';
      } else demand(!setIds.includes(c.leftHand),'左手の旧剣盾セットは分割先が競合しています。元セーブを保持し、旧版で右手へ移して左手を空け、別名保存してください');
      c.equipmentRevision=2;changed=true;
    }
    if(changed&&s.battle)for(const u of s.battle.units.filter(u=>u.side==='ally')) {
      const st=stats(s.characters[u.id]);
      u.equippedSkill=st.skill;u.activeSkills=st.activeSkills;u.skillSources=st.skillSources;
      u.attackWeapons=st.attackWeapons;u.attackBonus=st.attackBonus;u.equipment=st.equipment;
    }
  }
  function migrateInventory(s) {
    // UI party portraits use this explicit saved order, never object-key order.
    const first=s.selected[0];
    demand(typeof first==='string'&&template(first)&&Object.hasOwn(s.characters,first),'旧在庫の受取人（編成の1キャラ目）が不在です。元セーブは変更していません');
    for(const c of Object.values(s.characters)){
      demand(!Object.hasOwn(c,'inventory'),'旧形式に個人在庫が混在しています');
      c.inventory={};
    }
    for(const item of items)if(s.inventory[item.id]>0)s.characters[first].inventory[item.id]=s.inventory[item.id];
    if(s.battle){
      const b=s.battle;b.ethers=b.ethers??s.inventory.ether;
      demand(b.potions.ally<=s.inventory.potion&&b.ethers<=s.inventory.ether,'戦闘残数が旧所持品を超えています');
      b.itemInventories=Object.fromEntries(s.selected.map(id=>[id,{potion:0,ether:0}]));
      b.itemInventories[first]={potion:b.potions.ally,ether:b.ethers};
    }
    delete s.inventory;s.version=VERSION;
    if(s.rollback)migrateInventory(s.rollback);
  }
  function migrateWorldEvents(s){
    if(!Number.isSafeInteger(s.worldTime))s.worldTime=s.hours;
    if(!s.standaloneEvents)s.standaloneEvents=freshWorldEvents(s.worldTime);
    if(s.playerProfile?.firstLife && s.boardRound===1 && s.completed===1 &&
       s.history?.includes('「荷物」を渡しました。鍛冶場の包帯を引き渡しました。'))s.firstBandageDelivered=true;
    // A legacy book may already have been consumed and its member dismissed.
    // Only a verifiable late opening, never mere absence, authorizes another award.
    if(s.firstBandageDelivered&&!s.registrationBook&&!s.registeredMember&&!s.bookUsed&&!s.missedBook){
      const pos=s.history?.indexOf('「荷物」を渡しました。鍛冶場の包帯を引き渡しました。')??-1;
      if(pos>=0&&s.history[pos+1]?.includes('（基本報酬）'))s.missedBook=true;
    }
    // Older saves identify a concluded bell contract by its result or unique delivered cargo.
    if(s.sluiceBellEnded===undefined && (s.result?.quest==='水門の鐘'||s.result?.storyId==='sluice-bell'||
      s.history?.includes('「荷物」を渡しました。警鐘の鐘舌を引き渡しました。')))s.sluiceBellEnded=true;
    if(s.outpostReconCompleted&&!s.outpostReconFull && ((s.result?.scenario===RECON_ID&&s.result.outcome==='success'&&s.result.reports===2)||
      s.history.includes('詰所に帰還。偵察情報2件を報告し、180G・120RPを獲得。')))s.outpostReconFull=true;
    if(s.rollback){
      migrateWorldEvents(s.rollback);
      if(s.rollback.outpostReconFull&&s.outpostReconCompleted)s.outpostReconFull=true;
      if(s.rollback.sluiceBellEnded)s.sluiceBellEnded=true;
    }
    syncWorld(s);
  }
  function deserialize(input) {
    let envelope;
    if(typeof input==='string'){demand(Buffer.byteLength(input,'utf8')<=MAX_SAVE_BYTES,'保存サイズ');try{envelope=JSON.parse(input);}catch(e){throw new Error('セーブJSONを読み取れません');}}
    else {safeTree(input);demand(Buffer.byteLength(JSON.stringify(input),'utf8')<=MAX_SAVE_BYTES,'保存サイズ');envelope=clone(input);}
    safeTree(envelope);
    if(envelope.cargoRevision!==undefined)demand(envelope.cargoRevision===1&&envelope.state?.cargoRevision===1,'荷物移行マーカー');
    demand(record(envelope)&&envelope.format==='5525-native-campaign'&&[1,2,VERSION].includes(envelope.version),'保存形式');
    // Normalize only known typed ID fields on the detached input before strict
    // validation. Names, item IDs, dialogue, asset paths and unknown IDs survive.
    require('./semantic-ids.cjs').state(envelope.state);
    validateState(envelope.state,0,envelope.version);
    // Only normalize an already-valid older save; never truncate before validation.
    const loaded=clone(envelope.state);
    loaded.difficulty??='normal';
    migrateEquipment(loaded);
    if(envelope.version===1)migrateInventory(loaded);
    // A rollback is an alternative snapshot, never additional owned stock.
    // Refund each snapshot independently; removal makes migration idempotent.
    // Only the validated clone is touched, so source files/objects remain intact.
    function retirePaidFists(s) {
      if(s.rollback)retirePaidFists(s.rollback);
      let count=0;
      for(const c of Object.values(s.characters)) {
        count+=c.inventory['fist-1']||0;
        delete c.inventory['fist-1'];
        for(const slot of Object.keys(S.slots)) {
          const field=S.storage(slot);
          if(c[field]==='fist-1'){count++;c[field]=`empty-${slot}`;}
        }
      }
      if(!count)return;
      const refund=count*100;
      demand(integer(s.gold+refund),'旧拳＋1の返金後に所持金上限を超えます。元セーブは変更していません。所持金を調整して別名保存してください');
      s.gold+=refund;
      note(s,`旧拳＋1を${count}個、仮想拳へ移行。${refund}Gを返金。`);
    }
    retirePaidFists(loaded);
    if(envelope.cargoRevision===undefined&&loaded.cargoRevision===undefined){
      function upgradeCargo(s){
        if(s.rollback)upgradeCargo(s.rollback);
        if(s.activeQuest&&!s.activeQuest.cargoItemId){
          const owner=B.roster.filter(t=>t.job==='job_porter'&&s.characters[t.id]).sort((a,b)=>(a.id==='porter'?1:Number(a.id.split('-').pop()))-(b.id==='porter'?1:Number(b.id.split('-').pop())))[0];
          demand(owner,'旧依頼の荷物を持つポーターが存在しません。元セーブは変更していません。');
          Cargo.issue(s,owner.id);
        }
        s.cargoRevision=1;
      }
      upgradeCargo(loaded);
    }
    if(envelope.version<3&&loaded.battle&&loaded.battle.formationVersion===undefined){loaded.battle.formationVersion=loaded.phase==='battle'?1:2;loaded.battle.formationKind=loaded.journey.formation;}
    function migrateCombatMetadata(s) {
      if(s.battle)s.battle.skillCooldownVersion=1;
      for(const c of Object.values(s.characters))c.def=c.def??0;
      if(s.rollback)migrateCombatMetadata(s.rollback);
      if(s.battle)for(const u of s.battle.units){
        u.def=u.def??0;
        if(u.side==='ally'){
          const nextSources=stats(battleCharacter(s.characters[u.id],u)).skillSources;
          // Retired real fists become virtual empty hands. Keep the same used grant
          // on that hand instead of clearing its wait or retaining an obsolete key.
          for(const old of normalizedSkillSources(u.skillSources)||[]){
            if(old.id!=='skill_item_use'||!/^fist(?:-[12])?$/.test(old.itemId||''))continue;
            const next=nextSources.find(source=>source.id===old.id&&source.slot===old.slot&&source.grantSlot===old.grantSlot&&source.itemId===`empty-${old.slot}`);
            if(!next)continue;
            const oldKey=JSON.stringify([old.slot,old.itemId,old.grantSlot]),newKey=JSON.stringify([next.slot,next.itemId,next.grantSlot]);
            if(u.selectedSkillKey===oldKey)u.selectedSkillKey=newKey;
            if(u.skillCooldowns&&Object.hasOwn(u.skillCooldowns,oldKey)){u.skillCooldowns[newKey]=u.skillCooldowns[oldKey];delete u.skillCooldowns[oldKey];}
          }
          u.skillSources=nextSources;
        }
        else if(buildKey(u)==='job_scout')u.skillSources=enemySkillSources(u);
      }
    }
    migrateCombatMetadata(loaded);
    const oldBattle=envelope.version<3&&['deployment','battle'].includes(loaded.phase);
    if(oldBattle){
      const rollback=clone(loaded.rollback);
      demand(record(rollback)&&rollback.phase==='town'&&rollback.activeQuest===null,'旧戦闘の復帰先');
      // An accepted delivery remains active when an old battle is discarded.
      // Preserve its cargo, clock, and already-spent combat resources while
      // returning to Astaris; the original pre-quest snapshot stays available
      // if the player later abandons the delivery.
      const returned=loaded.activeQuest?clone(loaded):rollback;
      if(loaded.activeQuest&&loaded.phase==='battle'&&loaded.battle)for(const u of loaded.battle.units.filter(u=>u.side==='ally')){
        const c=returned.characters[u.id];c.hp=u.hp;c.mp=u.mp;
        for(const item of items){const amount=loaded.battle.itemInventories?.[u.id]?.[item.id];if(amount!==undefined){if(amount)c.inventory[item.id]=amount;else delete c.inventory[item.id];}}
      }
      returned.location='astaris';returned.phase='town';returned.version=VERSION;returned.journey=null;returned.battle=null;returned.result=null;
      returned.rollback=loaded.activeQuest?rollback:null;
      if(returned.rollback)returned.rollback.version=VERSION;
      loaded.version=VERSION;
      Object.keys(loaded).forEach(key=>delete loaded[key]);Object.assign(loaded,returned);
    }else loaded.version=VERSION;
    function upgradeCombat(s) {
      if(s.rollback)upgradeCombat(s.rollback);
      for(const c of Object.values(s.characters)){
        c.combatRevision=1;
        // Preserve explicit no-element characters, while older saves inherit
        // the same provisional job element as newly created characters.
        if(c.element===undefined)c.element=elements[template(c.id)?.job]||'none';
      }
      const hadFixedWeight=s.battle?.weightRevision===2,hadWeightState=[1,2].includes(s.battle?.weightRevision),hadEnemyLoadouts=[1,2].includes(s.battle?.enemyEquipmentRevision),hadEnemyWeight=s.battle?.enemyEquipmentRevision===2;
      if(s.battle){
        s.battle.weightRevision=2;s.battle.damageRevision=1;s.battle.enemyEquipmentRevision=2;
        for(const u of s.battle.units.filter(unit=>unit.side==='enemy' && !unit.portraitKey)){
          const pool=appearances.candidates(template(u.id.slice('enemy-'.length)),'normal');
          if(pool.length)appearances.assign(u,pool[0]);
        }
        if(!hadWeightState){
          const b=s.battle,active=new Set(b.units.filter(u=>u.side==='ally').map(u=>u.id));
          b.partyAliveInitial=s.selected.filter(id=>(b.units.find(u=>u.side==='ally'&&u.id===id)?.hp??s.characters[id].hp)>0).length;
          b.initialDownWeight=s.selected.filter(id=>(b.units.find(u=>u.side==='ally'&&u.id===id)?.hp??s.characters[id].hp)<=0).reduce((n,id)=>n+transportWeight(s,id),0);
          b.reserveDownWeight=s.selected.filter(id=>!active.has(id)&&s.characters[id].hp<=0).reduce((n,id)=>n+transportWeight(s,id),0);
        }
      }
      if(s.battle)for(const u of s.battle.units.filter(u=>u.side==='ally')) {
        const st=stats(battleCharacter(s.characters[u.id],u));u.element=st.element;
        if(!hadWeightState){const load=carriedWeight(s,u.id);u.carriedWeight=load.total??0;u.weightLimit=st.str;u.baseAgi=st.speed;u.startedAlive=u.hp>0;}
        u.atk=st.atk;u.atkFire=st.atkFire;u.atkWater=st.atkWater;u.atkEarth=st.atkEarth;u.def=st.def;u.defFire=st.defFire;u.defWater=st.defWater;u.defEarth=st.defEarth;u.reach=st.reach;
        u.equippedSkill=st.skill;u.activeSkills=st.activeSkills;u.skillSources=st.skillSources;
        u.attackWeapons=st.attackWeapons;u.attackBonus=st.attackBonus;u.equipment=st.equipment;
        if(u.selectedSkill!==undefined&&!st.activeSkills.includes(u.selectedSkill))delete u.selectedSkill;
      }
      if(s.battle&&!hadEnemyLoadouts)applyEnemyLoadouts(s.battle);
      else if(s.battle&&!hadEnemyWeight)for(const u of s.battle.units.filter(u=>u.side==='enemy'))setEnemyWeight(u,s.battle.deploying);
      if(s.battle&&!hadFixedWeight){
        const b=s.battle,share=b.partyAliveInitial?b.initialDownWeight/b.partyAliveInitial:0;
        for(const u of b.units.filter(u=>u.side==='ally')){
          u.fallenWeightShare=u.startedAlive?share:0;
          u.overburdened=u.startedAlive&&u.carriedWeight+u.fallenWeightShare>u.weightLimit;
          u.agi=u.baseAgi*(u.overburdened?0.5:1);
        }
      }
    }
    upgradeCombat(loaded);
    function upgradeReturnGrants(s) {
      if(s.rollback)upgradeReturnGrants(s.rollback);
      for(const u of s.battle?.units||[]){
        // Old returnUsed exhausted the actor-wide allowance, so all old grants
        // remain exhausted. Migration never grants a fresh use in that battle.
        if(u.returnUsed===true&&u.returnUsedGrants===undefined)u.returnUsedGrants=Object.fromEntries(B.returnSkillOptions(u).map(option=>[option.key,true]));
      }
    }
    upgradeReturnGrants(loaded);
    if(loaded.updatePlanRevision===undefined){
      // Preserve already spent battle resources without completing the battle,
      // granting rewards or restoring the pre-quest rollback snapshot.
      if(loaded.phase==='battle'&&loaded.battle)for(const u of loaded.battle.units.filter(u=>u.side==='ally')){
        const c=loaded.characters[u.id];c.hp=u.hp;c.mp=u.mp;
        for(const item of items){const amount=loaded.battle.itemInventories?.[u.id]?.[item.id];if(amount!==undefined){if(amount)c.inventory[item.id]=amount;else delete c.inventory[item.id];}}
      }
      for(const c of Object.values(loaded.characters))for(const id of Object.keys(c.inventory))if(Cargo.isKey(id))delete c.inventory[id];
      for(const t of B.recruitRoster){demand(!Object.hasOwn(loaded.characters,t.id),'候補者IDの競合');loaded.characters[t.id]=character(t.id);}
      loaded.location='astaris';loaded.phase='town';loaded.activeQuest=null;loaded.journey=null;loaded.battle=null;loaded.rollback=null;loaded.result=null;
      loaded.warehouse??={};loaded.updatePlanRevision=1;loaded.inventoryRevision=1;
      note(loaded,'アスタリスに戻りました。受注中の依頼と荷物を解除し、ギルドに新たな候補者が加わりました。');
    }
    migrateWorldEvents(loaded);
    loaded.dispatch??=Clock.initial();
    // Old deployments could remove and re-add the carrier without its marker.
    const field=loaded.dispatch.encounter?desk.field(loaded):loaded;
    if(field.battle&&!field.battle.result&&field.activeQuest?.cargoOwnerId){
      const owner=field.activeQuest.cargoOwnerId;
      const carrier=field.battle.units.find(u=>u.side==='ally'&&u.id===owner);
      if(carrier){carrier.carriesFreight=true;if(carrier.hp<=0)field.battle.freightFailed=true;}
      // A legacy battle may already have begun without its travelling carrier.
      // Keep the roster intact; no substitute can claim a delivery breakthrough.
      if(field.selected.includes(owner))field.battle.cargoOwnerId=owner;
    }
    Balance.migrate(loaded,envelope.state);
    const checked=validate(loaded);if(!checked.ok)throw new Error(checked.error);
    Clock.restoreNotices(loaded);
    if(loaded.battle)B.trimLog(loaded.battle);return loaded;
  }
  // Internal Gate 1 adapter. Only ordinary deliveries use this projection.
  // No second campaign, wallet, inventory, battle scene or clock is created.
  function partyContext(s,p){
    return {...s,phase:'town',location:p.location,selected:p.selected,battleSelected:p.selected.slice(0,5),
      activeQuest:p.activeQuest,journey:null,battle:null,result:null,rollback:null};
  }
  function splitParty(s,ids){
    const d=s.dispatch;
    if(s.phase!=='town'||s.location!=='astaris'||s.activeQuest||d.parties.length!==1||
       d.parties[0].order||d.parties[0].pending.length||!Array.isArray(ids)||!ids.length||
       new Set(ids).size!==ids.length||ids.length>=s.selected.length||
       ids.some(id=>!s.selected.includes(id)||id===s.playerProfile?.memberId||s.characters[id].hp<=0))return false;
    s.selected=s.selected.filter(id=>!ids.includes(id));
    if(s.battleSelected)s.battleSelected=s.selected.slice(0,BATTLE_LIMIT);
    d.parties.push({...Clock.entry('party-'+(d.parties.length+1)),selected:[...ids],
      location:s.location,activeQuest:null,revision:0});
    invalidateInventory(s);
    return true;
  }
  function assignDelivery(s,id,questId,owner){
    const p=s.dispatch.parties.slice(1).find(t=>t.id===id);
    if(!p||p.activeQuest||p.order||Clock.blocked(p)||s.activeQuest?.id===questId||
       !p.selected.includes(owner)||template(owner)?.job!=='job_porter'||s.characters[owner].hp<=0)return false;
    const context=partyContext(s,p);
    const q=board(context).find(o=>o.id===questId && o.id.startsWith(p.location+'-') && !o.eventId && o.weight>0);
    if(!q)return false;
    const token=p.id+':'+(p.revision+1);
    if(!I.canReceive(s.characters[owner].inventory,Cargo.key(token),1,inventoryCapacity(context,owner)))return false;
    p.revision++;
    p.activeQuest={...q,token,elapsedHours:0};
    Cargo.issue(partyContext(s,p),owner);
    invalidateInventory(s);
    return true;
  }
  function settleParty(s,p){
    if(p.id===Clock.first)return settleDelivery(s,p);
    const context=partyContext(s,p);
    if(!settleDelivery(context,p))return false;
    p.activeQuest=context.activeQuest;
    // A's rollback only cancels A. Carry B's earned guild credit into the
    // fallback snapshot before guild costs since departure are replayed.
    if(s.rollback){
      const old=s.rollback;
      old.gold+=context.result.gold;
      old.partyRP=(old.partyRP||0)+(context.result.rp||0);
      old.completed++;
      if(context.result.quality==='S')old.qualitySCount=(old.qualitySCount||0)+1;
      old.boardRound++;
      if(context.result.materialReceipt){
        const receipt=context.result.materialReceipt;
        // Restore B's lots together with B's real bag in restoreBeforeTrip.
        // The pre-trip snapshot still holds the old bag until then.
        if(receipt.creditDelta)addTownCredit(old,receipt.creditTown,receipt.creditDelta);
      }
      if(context.result.registrationReward){old.registrationBook=true;delete old.missedBook;}
    }
    if(context.registrationBook)delete s.missedBook;
    for(const key of ['emmaReceipts','silverLots','townCredit','gold','unpaidWages','partyRP','completed','boardRound','registrationBook','bonds','qualitySCount','finalDeliveryCompleted','finalDeliveryId','finalDeliveryResult']){
      if(context[key]!==undefined)s[key]=context[key];
    }
    invalidateInventory(s);
    return true;
  }
  const dispatch={splitParty,assignDelivery,...Clock.controls({
    town:getPlace,tick:commitTime,settle:settleParty,moveLimit:poisonLimit,
    loads:(s,t)=>{
      const loads=weightLoads(s===t?s:partyContext(s,t),s===t?s.battle:null);
      for(const [id,load] of Object.entries(loads)){
        load.limit=stats(s.characters[id]).str;
        load.overloaded=load.total>load.limit;
      }
      return loads;
    },
    canMove:(s,t,to)=>{
      const c=s===t?s:partyContext(s,t);
      return destinations(c).some(dest=>dest.id===to) && c.selected.some(id=>c.characters[id].hp>0&&(template(id).job==='job_porter'||(!c.activeQuest&&to==='astaris'))) && (!c.activeQuest||Cargo.aboard(c));
    }
  })};
  const {purchaseQuote,buyInventory,saleQuote,sellInventory,saleAvailable}=require('./shop-transactions.js')({I,clone,integer,getGear,template,shop,inventoryToken,inventoryCapacity,commitInventory,note,createHash});
  const {warehouseQuote,warehouseAction,warehouseView}=require('./warehouse.js')({I,getGear,displayGear,items:carriedItems,template,inventoryToken,commitInventory,inventoryCapacity,note});
  const desk=require('./dispatch-desk.cjs')({
    warehouseQuote,warehouseAction,inventoryQuote,inventoryAction,quote,buyGear,getGear,
    D:dispatch,context:partyContext,board,displayQuest,accept,acknowledge,select,canHire:availableMember,fee:dailyFee,
    porter:id=>template(id)?.job==='job_porter',token:inventoryToken,commit:commitInventory,
    move:moveInventoryItem,capacity:inventoryCapacity,items:carriedItems,equipment,name:displayName,stats,
    costs:routeCosts,shortest:shortestTripHours,destinations,overflow:inventoryOverflow,
    townName:id=>getPlace(id)?.name||id,roleOf:id=>template(id)?.role||id,logistics:logisticsComparison,
    startJourney,travel,dispatchFields,playerLost,endPlayerJourney,recordCasualties,itemsUsed:items,
    settleFreight,appendSquadBonds,roadBattleReward,gainXp,settleWages,inn,innPrice:INN_PRICE,slots:S,burden:RESCUE_BURDEN
  });
  function replaceDraft(draft,next){
    for(const key of Object.keys(draft))if(!Object.hasOwn(next,key))delete draft[key];
    Object.assign(draft,next);
  }
  function commitWorkshop(s,fn){
    let outcome=null;
    const ok=commitInventory(s,draft=>{
      const r=fn(draft);
      outcome=r;
      if(!r?.ok)return false;
      replaceDraft(draft,r.state);
      return true;
    });
    if(!ok)return outcome?.ok?{...outcome,ok:false,reason:'セーブ検証に失敗しました'}:(outcome||{ok:false,reason:'実行できません'});
    return outcome;
  }
  function workshopPreview(s,options={}){
    return Workshop.previewCraft(s,{...options,gearCatalog:gear,statsOf:c=>stats(c),eligible:(st,id,itemId)=>eligibility(st,id,itemId).ok});
  }
  function startCraft(s,options={}){
    return commitWorkshop(s,draft=>Workshop.startCraft(draft,{...options,gearCatalog:gear,statsOf:c=>stats(c),eligible:(st,id,itemId)=>eligibility(st,id,itemId).ok}));
  }
  function claimCraft(s,craftId){
    return commitWorkshop(s,draft=>Workshop.claimCraft(draft,craftId));
  }
  function startTraining(s,options={}){
    return commitWorkshop(s,draft=>Workshop.startTraining(draft,options));
  }
  function cancelTraining(s,memberId){
    return commitWorkshop(s,draft=>Workshop.cancelTraining(draft,memberId));
  }
  function deliverStock(s,options={}){
    const town=options.town||s.location;
    if(!CREDIT_TOWNS.includes(town))return {ok:false,reason:'この町は在庫納品に対応していません',creditGain:0};
    return commitWorkshop(s,draft=>Workshop.deliverStock(draft,{...options,town}));
  }
  function chooseAspiration(s,aspirationId){
    return commitWorkshop(s,draft=>Workshop.chooseAspiration(draft,aspirationId));
  }
  function bondParticipant(s,id){
    return availableMember(s,id)&&s.characters[id].hp>0&&!Workshop.isMemberBusy(s,id).busy;
  }
  function appendSquadBonds(s,aliveIds,eventId,label){
    aliveIds=aliveIds.filter(id=>bondParticipant(s,id));
    if(aliveIds.length<2||!eventId||!label)return 0;
    let added=0;
    for(let i=0;i<aliveIds.length;i++){
      for(let j=i+1;j<aliveIds.length;j++){
        const key=CycleStory.pairKey(aliveIds[i],aliveIds[j]);
        if(!key)continue;
        s.bonds??={};
        const row=s.bonds[key]||{count:0,events:[]};
        if(row.events.some(e=>e.eventId===eventId))continue;
        row.count+=1;
        row.events.push({eventId,label,at:s.worldTime??0});
        s.bonds[key]=row;
        added++;
      }
    }
    return added;
  }
  // Only native producers may originate a new event. The bridge can acknowledge
  // a matching pair in the current tick, never mint an event from supplied text.
  function recordBondEvent(s,payload={},fromBridge=false){
    const {idA,idB,eventId,label,at=s.worldTime}=payload||{};
    const invalid={ok:false,added:false,reason:'参加者または出来事を確認できません'};
    if(!bondParticipant(s,idA)||!bondParticipant(s,idB)||at!==s.worldTime)return invalid;
    if(fromBridge||/^(quest|battle):/.test(eventId)){
      const row=s.bonds?.[CycleStory.pairKey(idA,idB)];
      if(!row?.events.some(e=>e.eventId===eventId&&e.at===at&&e.label===label))return invalid;
      return {ok:true,added:false,key:CycleStory.pairKey(idA,idB)};
    }
    return commitWorkshop(s,draft=>CycleStory.recordBondEvent(draft,payload));
  }
  function commitClearRecord(s,_payload={}){
    if(s.finalDeliveryCompleted!==true){
      return {ok:false,added:false,reason:'final_delivery_incomplete',state:clone(s)};
    }
    const recordId=CycleStory.clearRecordIdFor(s);
    if(!recordId){
      return {ok:false,added:false,reason:'missing_final_delivery_id',state:clone(s)};
    }
    return commitWorkshop(s,draft=>{
      const derived=endgameSummary(draft);
      return CycleStory.commitClearRecord(draft,{recordId,summary:derived});
    });
  }
  function endgameSummary(s){
    const chars=Object.fromEntries(Object.entries(s.characters||{}).map(([id,c])=>[id,{...c,id,name:displayName(s,id)}]));
    const facilitiesUnlocked=[
      ...(s.workshop?['workshop']:[]),
      ...(s.dispatch?.permit?['dispatch']:[]),
      ...(s.bridgeDefenseCompleted?['outpost']:[]),
      ...(s.relayWaymarks?['relay']:[]),
    ];
    const rescuedCount=(s.northRescueCompleted?1:0)+(Array.isArray(s.dispatch?.rescue?.people)?s.dispatch.rescue.people.filter(p=>p.status==='rescued').length:0);
    const finalBattleWon=s.finalBattleWon===true;
    const finalDeliveryId=s.finalDeliveryId||(s.finalDeliveryResult?.id||s.finalDeliveryResult?.quest||null);
    const finalDelivery=s.finalDeliveryCompleted===true?(s.finalDeliveryResult?{...s.finalDeliveryResult,id:finalDeliveryId}:{id:finalDeliveryId,outcome:'success',quality:null,hours:null,deadline:null}):null;
    return CycleStory.buildEndgameSummary(s,{
      finalBattleWon,
      finalDelivery,
      facilitiesUnlocked,
      rescuedCount,
      townCredit:s.townCredit?clone(s.townCredit):{astaris:0,east:0,north:0},
      characters:chars,
      buriedIds:s.buriedRecruitIds||[],
    });
  }
  function roadChoiceEvent(s,options={}){
    const ids=Array.isArray(options.squadMemberIds)?options.squadMemberIds:s.selected;
    const chars=Object.fromEntries(ids.filter(id=>s.characters?.[id]).map(id=>[id,{...s.characters[id],id,job:template(id)?.job}]));
    return CycleStory.roadChoiceEvent({...options,squadMemberIds:ids,characters:chars,buriedIds:s.buriedRecruitIds||[]});
  }
  function postDeliveryChoice(s,options={}){
    const result=s?.result&&typeof s.result==='object'?s.result:null;
    if(!result||!['success','late'].includes(result.outcome)){
      return {ok:false,reason:'確定済みの納品結果が必要です'};
    }
    const costs=routeCosts(s);
    const returnHours=shortestTripHours(costs);
    const detour=s.phase==='result'?board(s).find(q=>!q.eventId&&q.from===s.location):null;
    const inferredQuality=result.quality??(typeof result.workDetail==='string'&&result.workDetail.includes('品質S')?'S':typeof result.workDetail==='string'&&result.workDetail.includes('品質A')?'A':null);
    return CycleStory.postDeliveryChoice({
      result:{
        outcome:result.outcome,
        quality:inferredQuality,
        gold:result.gold??0,
        rp:result.rp??0,
      },
      returnHours:Number.isSafeInteger(options.returnHours)?options.returnHours:returnHours,
      detourOffer:detour?.id??null,
      detourExtraHours:detour?2:0,
      detourRisk:detour?'low':'none',
    });
  }
  return {travelWithChoice,desk,dispatch,dispatchAccess,deploymentRecoveryOptions,deploymentRecovery,acceptIntro,inspectWaymarks,checkRelayManifest,relayAid,equipmentSheet,warehouseQuote,warehouseAction,inventoryCapacity,VERSION,MAX_SAVE_BYTES,equipment,slots:S.slots,locations,gear,items,materials,northSilver,townCreditOf,addTownCredit,northSilverLimit,buyNorthSilver,logisticsComparison,workshopPreview,startCraft,claimCraft,startTraining,cancelTraining,deliverStock,chooseAspiration,recordBondEvent,commitClearRecord,endgameSummary,roadChoiceEvent,postDeliveryChoice,provisional,create,createLegacy,createPlayer,registerMember,editRegisteredMember,deleteRegisteredMember,tutorialAction,view,board,scenarioAftermath,scenarioStages,destinations,hasPorter,stats,
    recipientMeeting,questRewards,routeCosts,remainingHours,tickWorld,canTurnBack,turnBack,select,bury,accept,depart,travel,deploy,deployment_assign,chooseFormation,deployment_reset,begin,act,retreat,finishBattle,rest,focusCare,waitForEvent,onward,forecast,arrive,acknowledge,
    completeQuest,packingQuotes,answerPacking,eligibility,shop,quote,buyGear,buyItem,inn,useItem,inventoryTotals,inventoryToken,inventoryQuote,inventoryAction,inventoryView,purchaseQuote,inventoryPurchasePreview,buyInventory,saleQuote,sellInventory,saleAvailable,allocate,allocateBatch,allocationToken,growthPreview,previewGear,trial,trialAct,validate,serialize,deserialize};
})();
module.exports = Campaign;
