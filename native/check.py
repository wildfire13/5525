"""Run the native prototype's non-GUI verification suite."""
import argparse
import datetime
import json
from pathlib import Path
import subprocess
import sys

BASE=Path(__file__).resolve().parent
sys.path.insert(0, str(BASE.parent / "godot"))
from qa_reports import evidence_directory, runtime_details
from launcher_config import runtime_environment
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--evidence", type=Path)
target = evidence_directory("native", parser.parse_args().evidence) / "qa-check-report.json"
env = runtime_environment(BASE.parent)
env.update(PYTHONIOENCODING="utf-8", PYTHONUTF8="1")
steps=[
 ('Python syntax',[sys.executable,'-m','compileall','-q','debug_store.py','godot_files.py','master_data.py','portraits.py']),
 ('Python rules/adapter/preview tests',[sys.executable,'-m','unittest','-v']),
  ('SQLite grant/save state',['node','test_sqlite_grant_save.cjs']),
 ('Per-source active cooldowns',['node','test_skill_cooldowns.cjs']),
 ('Additive passive grants',['node','test_sqlite_passive_grants.cjs']),
 ('Secondary grant combat',['node','test_sqlite_grant_combat.cjs']),
 ('Campaign battle extension',['node','test_campaign_battle.cjs']),
 ('Outpost beacon shooting, rope, ignition and settlement',['node','test_outpost_beacon.cjs']),
 ('Seal forger capture and bounty',['node','test_seal_forger.cjs']),
 ('North rescue pickup and evacuation',['node','test_north_rescue.cjs']),
 ('Old bridge defense and repeatable failures',['node','test_bridge_defense.cjs']),
 ('Sluice Bell route and formation tactics',['node','test_sluice_bell.cjs']),
 ('Porter-relative immediate combat',['node','test_campaign_rule_migration.cjs']),
 ('Current battle UI rule contract',['node','test_godot_rules.cjs']),
 ('Equipment-level ambush and DEF contract',['node','test_equipment_ambush_def.cjs']),
 ('Individual growth and inert legacy team fields',['node','test_team_growth.cjs']),
 ('Eleven equipment proposals',['node','test_equipment_skills.cjs']),
 ('Eight equipment slots',['node','test_equipment_slots.cjs']),
 ('Shop drag transactions',['node','test_shop_drag.cjs']),
 ('Dual normal attacks',['node','test_dual_attack.cjs']),
 ('Dual skill attacks',['node','test_dual_skills.cjs']),
 ('Support skill reach',['node','test_support_reach.cjs']),
 ('October 11 feedback rules',['node','test_ui_feedback_rules.cjs']),
 ('Two-handed occupancy',['node','test_two_handed.cjs']),
 ('New weapon variants',['node','test_weapon_variations.cjs']),
 ('Weight, elements, KO recovery and enemy loadouts',['node','test_weight_elements.cjs']),
 ('Sequential battle presentation',['node','test_battle_presentation.cjs']),
 ('Expanded presentation metadata parity',['node','test_vfx_expansion_presentation.cjs']),
 ('Character voice event routing',['node','test_voice_events.cjs']),
 ('Separate travelling and deployment rosters',['node','test_deployment_roster.cjs']),
 ('Mock UI rewards and return journeys',['node','test_mock_ui_rules.cjs']),
 ('Campaign replay loop',['node','test_campaign.cjs']),
 ('Guild composition and personal ownership',['node','test_guild_contract.cjs']),
 ('Quest cargo ownership and reserve carrier',['node','test_quest_cargo.cjs']),
 ('Standalone quests and schedules',['node','test_standalone_quests.cjs']),
 ('NPC meeting schedule, wait and arrival forecast',['node','test_npc_meeting.cjs']),
 ('Quest decisions, all-town expiry and aftermath',['node','test_quest_decisions.cjs']),
 ('Standalone 30-action parity',['node','test_parity.cjs']),
]
# Keep named suites readable, but never silently omit a newly added native test.
listed={command[1] for _,command in steps if command[0]=='node'}
steps.extend((path.stem,['node',path.name])
             for path in sorted(BASE.glob('test_*.cjs'))
             if path.name not in listed)
report={'at':datetime.datetime.now(datetime.timezone.utc).isoformat(),'guiIncluded':False,'steps':[]}
report["runtimes"] = runtime_details(node=env["NATIVE5525_NODE"], python=env["NATIVE5525_PYTHON"])
for name,command in steps:
    try:
        timeout=300 if name=='Python rules/adapter/preview tests' else 120
        program = env["NATIVE5525_NODE"] if command[0] == "node" else env["NATIVE5525_PYTHON"]
        # Legacy deterministic fixtures only. Do not export switches to the shell.
        child=env.copy()
        child.pop('NATIVE5525_AP_LINE_CHARGE',None)
        if name=='test_ap_default':
            child.pop('NATIVE5525_AP_TRIAL',None)
        else:
            child['NATIVE5525_AP_TRIAL']='0'
        if name in ('test_balance_adoption','test_ap_default'):
            for key in ('NODE_ENV','NATIVE5525_TEST_LEGACY_BALANCE','NATIVE5525_ROAD_TRIAL','NATIVE5525_GROWTH_TRIAL','NATIVE5525_ROAD_CHOICE_TRIAL'):
                child.pop(key,None)
        else:
            child.update(NODE_ENV='test',NATIVE5525_TEST_LEGACY_BALANCE='1')
        r=subprocess.run([program, *command[1:]],cwd=BASE,text=True,encoding='utf-8',capture_output=True,timeout=timeout,env=child)
        report['steps'].append({'name':name,'passed':r.returncode==0,'exitCode':r.returncode})
        if r.returncode:
            print(r.stdout + r.stderr, flush=True)
    except subprocess.TimeoutExpired:
        report['steps'].append({'name':name,'passed':False,'error':f'timeout after {timeout} seconds'})
    print(('PASS' if report['steps'][-1]['passed'] else 'FAIL')+': '+name)
report['passed']=all(s['passed'] for s in report['steps'])
target.write_text(json.dumps(report,ensure_ascii=False,indent=2),encoding='utf-8')
raise SystemExit(0 if report['passed'] else 1)
