'use strict';
// Offline, paired logic-only comparison. One seed, no point allocation, no manual or FHD claims.
// First delivery short, then one fixed route. Use the inn at home if needed.
// Each JSON line is a scenario, not an independent player or a win-rate sample.
const C=require('../campaign.js'),B=require('../campaign-battle.js'),assert=require('node:assert/strict');
function run(roadTrial,growthTrial,difficulty,route,series){
  let seed=series,draw=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
  Math.random=draw;
  let s=C.create({returningPlayer:false,roadTrial,growthTrial});
  if(roadTrial)s.roadTrial.seed=String(series).padStart(36,'0');
  const hero='character_yuno',ids=[hero,'character_mirei','character_rio','character_merina','character_shion'];
  let actions=0,battles=0,late=0,damaged=0,ko=0,inn=0,legs=0;
  function cmd(name,...args){actions++;assert(C[name](s,...args),[name,s.phase,...args]);}
  cmd('createPlayer',{job:'job_porter',difficulty});cmd('tutorialAction','intro_done');cmd('select',ids);
  const data=[];
  for(let i=0;i<10;i++){
    if(i&&s.location==='astaris'&&C.view(s).inn.needsRecovery&&s.gold>=30){cmd('inn');inn++;}
    const q=C.board(s).find(q=>q.rewardType==='money'&&/^\w+-\w+-\d+-\d+$/.test(q.id)&&(!i?q.to==='east':s.location==='astaris'||q.to==='astaris'));
    if(!q)throw Error('offer '+s.location);
    cmd('accept',q.id,hero);cmd('depart',q.to);
    for(let j=0;j<2;j++){
      legs++;
      cmd('travel',i?route:'short',draw);
      if(s.phase==='result')return {data,stop:s.result.reason,legs,battles};
      if(s.phase==='deployment'){
        battles++;cmd('begin');const b=s.battle;
        for(let k=0;k<150&&!b.result;k++){
          const a=b.units.find(u=>u.id===b.actor);
          let action;
          if(a.job==='job_porter'){
            const cells=[...B.paths(b,a,B.moveReach(a,b)).keys()].filter(p=>p%10>a.pos%10&&p!==b.field?.trap&&B.legal(b,'action_move',p)).sort((a,b)=>b%10-a%10);
            action=cells.length?{kind:'action_move',target:cells[0]}:{kind:'action_defend',target:null};
          }else action=B.chooseAction(b,a);
          cmd('act',action.kind,action.target);
        }
        if(!b.result)return {data,stop:'limit',legs,battles};
        cmd('finishBattle');
        if(s.result?.outcome==='failed')return {data,stop:'loss',reason:s.result.reason,battleWon:!!s.result.battleWon,legs,battles};
      }
      if(!j){if(!i)cmd('tutorialAction','camp_seen');cmd('onward');}
    }
    cmd('arrive');cmd('completeQuest');
    assert(s.result);if(s.result.outcome==='late')late++;if(s.result.quality==='A')damaged++;
    s=C.deserialize(C.serialize(s));
    const u=s.characters[hero];
    ko=ids.filter(id=>s.characters[id].hp<=0).length;
    data.push({i:i+1,xp:u.xp,lv:u.level,points:u.statPoints,skillPoints:u.skillPoints,battles,h:s.worldTime,actions,late,g:s.gold,rp:s.partyRP,damaged,ko,inn});
    cmd('acknowledge');if(!i)cmd('tutorialAction','complete');
  }
  return {data,stop:'done',legs,battles};
}
if(require.main===module)for(const difficulty of ['normal','hard'])for(const route of ['short','safe'])for(const road of ['60/20',null,'80/40','40/10'])for(const xp of ['40',null,'60']){
  try{const result=run(road,xp,difficulty,route,5525);console.log(JSON.stringify({difficulty,route,road,xp,...result}));}
  catch(e){console.error(difficulty,route,road,xp,e.stack);process.exit(1);}
}
