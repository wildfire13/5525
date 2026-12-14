"""Real Node-process campaign boundaries. These are not GUI tests."""
from test_current_fixture import current_campaign
import copy
import os
import json
import subprocess
import unittest
from bridge_test_session import Session, BASE
POLICY = """
const B=require('./campaign-battle.js'),fs=require('node:fs'),s=JSON.parse(fs.readFileSync(0,'utf8'));
const a=s.units.find(u=>u.id===s.actor);let {kind,target}=B.chooseAction(s,a);
if(a.job==='job_porter'){
 const moves=[...B.paths(s,a).keys()].filter(p=>p!==a.pos&&p%10>a.pos%10&&B.legalFor(s,a,'action_move',p)).sort((l,r)=>r%10-l%10||l-r);
 if(moves.length){kind='action_move';target=moves[0];}else{kind=B.legal(s,'action_skill',a.id)?'action_skill':'action_defend';target=kind==='action_skill'?a.id:null;}
}
console.log(JSON.stringify({kind,target:target??null}));
"""
class CampaignBridgeTests(unittest.TestCase):
    def setUp(self):
        self.bridge=Session(5525)
        self.data=current_campaign(self.bridge)
        self.assertTrue(self.data['ok'])
    def tearDown(self):self.bridge.close()
    def action(self,action,*args,ok=True):
        self.data=self.bridge.call(op='campaign',action=action,args=list(args))
        self.assertEqual(self.data['ok'],ok,(action,self.data.get('error')))
        return self.data
    def save(self):
        r=self.bridge.call(op='campaign_save');self.assertTrue(r['ok'],r);return r['data']
    def test_gate1_isolated_dispatch_does_not_replace_live_campaign(self):
        before=self.save()
        old=copy.deepcopy(before)
        old['state'].pop('dispatch')
        self.assertTrue(self.bridge.call(op='campaign_load',data=old)['ok'])
        self.assertEqual(before,self.save())
        script="""
const C=require('./campaign.js'),s=C.create();
if(!C.select(s,['character_yuno','character_teo']) ||
   !C.dispatch.splitParty(s,['character_teo']))throw Error('split');
console.log(C.serialize(s));
"""
        raw=subprocess.check_output([os.environ.get('NATIVE5525_NODE','node'),'-e',script],cwd=BASE)
        self.assertFalse(self.bridge.call(op='campaign_load',data=json.loads(raw))['ok'])
        self.assertEqual(before,self.save())

    def fight(self):
        self.action('begin')
        for _ in range(250):
            if self.data['state']['result']:break
            r=subprocess.run([os.environ.get('NATIVE5525_NODE', 'node'),'-e',POLICY],cwd=BASE,input=json.dumps(self.data['state']),text=True,capture_output=True,check=True)
            self.data=self.bridge.call(op='act',**json.loads(r.stdout));self.assertTrue(self.data['ok'],self.data.get('error'))
        self.assertTrue(self.data['state']['result']);self.action('finishBattle')
    def journey(self,destination,quest=True,owner='character_yuno'):
        if quest:
            self.action('accept',next(q['id'] for q in self.data['campaign']['board'] if q['to']==destination),owner)
            accepted=self.save()['state']['activeQuest']
            self.assertEqual(accepted['cargoOwnerId'],owner)
            self.assertEqual(self.data['campaign']['characters'][owner]['inventory'][accepted['cargoItemId']],1)
        self.action('depart',destination,'convoy')
        for leg in range(2):
            self.action('travel','safe');self.fight()
            self.assertNotEqual((self.data['campaign']['result'] or {}).get('outcome'),'failed')
            if leg==0:self.action('rest');self.action('onward')
        before_arrival=self.save()['state']
        self.action('arrive')
        if quest:
            arrived=self.save()['state']
            self.assertEqual(arrived['phase'],'town');self.assertIsNone(arrived['result'])
            self.assertEqual(arrived['gold'],before_arrival['gold'])
            self.assertEqual(arrived['characters'],before_arrival['characters'])
            self.assertEqual(arrived['activeQuest']['cargoOwnerId'],owner)
            self.assertEqual(arrived['characters'][owner]['inventory'][accepted['cargoItemId']],1)
            pending=self.save();self.action('acknowledge',ok=False);self.assertEqual(self.save(),pending)
            self.action('completeQuest')
            self.assertNotIn(accepted['cargoItemId'],self.data['campaign']['characters'][owner]['inventory'])
            completed=self.save();self.action('completeQuest',ok=False);self.assertEqual(self.save(),completed)
        r=copy.deepcopy(self.data['campaign']['result']);self.action('acknowledge');return r
    def test_accept_requires_explicit_selected_porter(self):
        qid=self.data['campaign']['board'][0]['id'];before=self.save()
        for args in [(qid,),(qid,'character_mirei'),(qid,'character_teo')]:
            self.action('accept',*args,ok=False);self.assertEqual(self.save(),before)
        self.action('select',['character_mirei','character_yuno','character_teo'])
        self.action('accept',qid,'character_teo')
        quest=self.data['campaign']['activeQuest']
        self.assertEqual(quest['cargoOwnerId'],'character_teo')
        self.assertEqual(self.data['campaign']['characters']['character_teo']['inventory'][quest['cargoItemId']],1)
        self.assertNotIn(quest['cargoItemId'],self.data['campaign']['characters']['character_yuno']['inventory'])
        self.assertEqual(self.data['campaign']['phase'],'town')
    def test_reject_and_roundtrip_atomic(self):
        saved=self.save();self.action('buyItem','potion',1,ok=False);self.action('depart','nowhere',ok=False)
        self.assertEqual(self.save(),saved)
        corrupt=copy.deepcopy(saved);corrupt['state']['gold']=-1
        self.assertFalse(self.bridge.call(op='campaign_load',data=corrupt)['ok']);self.assertEqual(self.save(),saved)
        self.data=self.bridge.call(op='campaign_load',data=saved);self.assertTrue(self.data['ok']);self.assertEqual(self.save(),saved)
        log=self.bridge.call(op='export')['data'];self.assertEqual(log['mode'],'campaign');self.assertEqual(log['campaign']['location'],'astaris')
    def test_repeat_trial_inventory_purchase_and_questless(self):
        first=self.journey('east');self.assertGreater(first['gold'],0);snapshot=self.save()
        self.action('trial','character_merina','hammer-wood');self.assertIsNotNone(self.data['trial']);self.assertEqual(self.data['state']['actor'],'character_merina')
        self.data=self.bridge.call(op='act',kind='action_skill',target=25);self.assertTrue(self.data['ok']);self.assertEqual(self.data['state']['units'][0]['equippedSkill'],'skill_stamp')
        self.action('accept','invalid',ok=False);self.action('endTrial');self.assertEqual(self.save(),snapshot)
        self.action('buyGear','character_merina','hammer-iron-1',ok=False);self.assertEqual(self.save(),snapshot)
        self.action('buyGear','character_merina','hammer-wood');self.assertEqual(self.data['campaign']['characters']['character_merina']['weapon'],'hammer-wood')
        self.assertEqual(self.data['campaign']['characters']['character_merina']['inventory']['staff-wood'],1)
        bought=self.save();self.action('buyGear','character_merina','hammer-wood',ok=False);self.assertEqual(self.save(),bought)
        self.action('inventoryQuote','character_merina','staff-wood','equip',None,1,'rightHand')
        quote=self.data['inventoryQuote'];self.assertTrue(quote['ok'])
        gold=self.data['campaign']['gold']
        self.action('inventoryAction','character_merina','staff-wood','equip',None,1,'rightHand',quote['token'])
        self.assertEqual(self.data['campaign']['gold'],gold)
        self.assertEqual(self.data['campaign']['characters']['character_merina']['inventory']['hammer-wood'],1)
        second=self.journey('astaris');self.assertGreater(second['gold'],0)
        self.assertEqual(self.data['campaign']['completed'],2)
        # Recover after the round trip before measuring the questless journey's rewards.
        self.action('inn')
        before=self.save()['state'];selected=before['selected']
        third=self.journey('north',quest=False);self.assertEqual((third['gold'],third['xp'],third['outcome']),(0,0,'travel'))
        after=self.save()['state']
        self.assertEqual(after['xp'],before['xp']);self.assertEqual(after['level'],before['level'])
        for uid,person in before['characters'].items():
            self.assertEqual(after['characters'][uid]['xp'],person['xp']+(40 if uid in selected else 0),uid)
        # The overloaded round trip crosses the next daily contract renewal.
        self.assertEqual(after['gold'],before['gold']+16-20);self.assertEqual(after['completed'],2)
        saved=self.save();self.action('arrive',ok=False);self.assertEqual(self.save(),saved);self.assertTrue(self.data['campaign']['shop']);self.assertTrue(all(g['slot'] in ['accessory1','accessory2'] for g in self.data['campaign']['shop']))
    def test_malformed_battle_save_does_not_replace_live_state(self):
        generator = r"""
const C=require('./campaign.js'); let seed=0;
const rng=()=>((seed=(Math.imul(seed,1664525)+1013904223)>>>0)/4294967296);
for(let i=0;i<100;i++){const s=C.create();C.depart(s,'north');C.travel(s,'short',rng);C.begin(s);
if(s.battle.units.some(u=>u.side==='enemy'&&u.job==='job_scout')){console.log(C.serialize(s));break;}}
"""
        result=subprocess.run([os.environ.get('NATIVE5525_NODE', 'node'),'-e',generator],cwd=BASE,text=True,capture_output=True,check=True)
        valid=json.loads(result.stdout); live=self.save()
        for field in ('pos','hp'):
            bad=copy.deepcopy(valid)
            scout=next(u for u in bad['state']['battle']['units'] if u['side']=='enemy' and u['job']=='job_scout')
            del scout[field]
            self.assertFalse(self.bridge.call(op='campaign_load',data=bad)['ok'])
            self.assertEqual(self.save(),live)
        for field in ('name','image','icon'):
            bad=copy.deepcopy(valid);del bad['state']['battle']['units'][0][field]
            self.assertFalse(self.bridge.call(op='campaign_load',data=bad)['ok'])
            self.assertEqual(self.save(),live)
        self.data=self.bridge.call(op='campaign_load',data=valid);self.assertTrue(self.data['ok'])
        for _ in range(3):
            self.data=self.bridge.call(op='act',kind='action_defend',target=None);self.assertTrue(self.data['ok'])
    def test_restart_mid_journey(self):
        self.action('depart','north');self.action('travel','safe');saved=self.save()
        self.bridge.close();self.bridge=Session(22);self.data=self.bridge.call(op='campaign_load',data=saved)
        self.assertTrue(self.data['ok'],self.data);self.assertEqual(self.save(),saved)
        self.action('deployment_reset');self.fight();self.assertEqual(self.data['campaign']['phase'],'camp')
if __name__=='__main__':unittest.main()
