"""Check the approved mock UI, rewards and return journey in isolated FHD profiles."""
import argparse
import hashlib
import json
import os
from pathlib import Path
from qa_runtime import qa_environment
import signal
import subprocess
import tempfile
import time

from mock_ui_suites import CI_SUITES, SUITES

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--evidence', required=True, type=Path)
p.add_argument('--godot')
selection = p.add_mutually_exclusive_group()
selection.add_argument('--ci', action='store_true', help='Run player-facing regression checks used on push and PR')
selection.add_argument('--only', nargs='+', choices=sorted(set(SUITES + CI_SUITES)))
a = p.parse_args()
repo = Path(__file__).resolve().parents[2]
out = a.evidence.resolve()
if out == repo or repo in out.parents:
    p.error('Evidence must be outside the checkout')
out.mkdir(parents=True, exist_ok=True)
target = out / "results.json"
target.write_text("[]\n", encoding="utf-8")
settings = qa_environment(godot=a.godot)
godot = settings['GODOT_BIN']
results = []


def run_phase(command, env, log_path, marker=None):
    with log_path.open('w', encoding='utf-8') as log:
        errors = []
        try:
            process = subprocess.Popen(command, cwd=repo, env=env, stdout=log,
                                       stderr=subprocess.STDOUT, start_new_session=True)
        except OSError:
            code = 1
            errors.append('launch-error')
        else:
            try:
                code = process.wait(timeout=180)
            except subprocess.TimeoutExpired:
                if os.name == 'nt':
                    killed = subprocess.run(['taskkill', '/PID', str(process.pid), '/T', '/F'],
                                            capture_output=True, creationflags=subprocess.CREATE_NO_WINDOW)
                    if killed.returncode and process.poll() is None:
                        errors.append('cleanup-error')
                        process.kill()
                else:
                    try:
                        os.killpg(process.pid, signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                process.wait(timeout=10)
                code = 124
                errors.append('timeout')
    text = log_path.read_text(encoding='utf-8', errors='replace')
    if 'SCRIPT ERROR:' in text:
        errors.append('script-error')
    if 'ERROR:' in text.replace('SCRIPT ERROR:', ''):
        errors.append('engine-error')
    if any(line.startswith('FAIL ') for line in text.splitlines()):
        errors.append('assertion')
    if 'leaked' in text.lower() or 'resources still in use' in text:
        errors.append('resource-leak')
    if code and not errors:
        errors.append('process-exit')
    if marker and not code and marker not in text.splitlines() and 'assertion' not in errors:
        errors.append('assertion')
    return code, errors, text


for name in a.only or (CI_SUITES if a.ci else SUITES):
    scope = Path(tempfile.mkdtemp(prefix=name + '-', dir=out))
    env = dict(settings, NODE_ENV='test', NATIVE5525_TEST_LEGACY_BALANCE='1', NATIVE5525_AP_TRIAL='0', NATIVE5525_AUDIO_OFF='1', MENU_EXIT_QA_ROOT=str(scope),
               INVENTORY_QA_ROOT=scope.as_posix(), SKILL_EFFECT_QA_ROOT=scope.as_posix(),
               PYTHONUTF8='1', PYTHONDONTWRITEBYTECODE='1')
    env.pop('NATIVE5525_AP_LINE_CHARGE', None)
    if name == 'ap_ui':
        env.pop('NATIVE5525_AP_TRIAL', None)  # AP suite proves the production default and explicit legacy modes.
    if name in ('balance_adoption_ui', 'tutorial_header'):
        for key in ('NODE_ENV', 'NATIVE5525_TEST_LEGACY_BALANCE', 'NATIVE5525_ROAD_TRIAL',
                    'NATIVE5525_GROWTH_TRIAL', 'NATIVE5525_ROAD_CHOICE_TRIAL'):
            env.pop(key, None)
    for key, child in [('HOME', 'home'), ('XDG_DATA_HOME', 'data'),
                       ('XDG_CONFIG_HOME', 'config'), ('XDG_CACHE_HOME', 'cache'),
                       ('TMPDIR', 'tmp')]:
        path = scope / child
        path.mkdir()
        env[key] = str(path)
    if os.name == 'nt':
        env['APPDATA'] = str(scope / 'data')
        env['LOCALAPPDATA'] = str(scope / 'cache')
    wrapper = scope / 'fhd-suite.gd'
    wrapper.write_text(
        f'extends "res://tests/{name}.gd"\n'
        'func _initialize():call_deferred("_start_fhd_suite")\n'
        'func _start_fhd_suite():\n'
        ' root.size=Vector2i(1920,1080)\n'
        ' root.add_child(preload("res://tests/fhd_contract.gd").new())\n'
        ' super._initialize()\n', encoding='utf-8')
    command = [godot, '--headless', '--resolution', '1920x1080', '--audio-driver',
               'Dummy', '--path', str(repo / 'godot'), '--script', str(wrapper)]
    started = time.monotonic()
    is_record = name == 'result_record_r4'
    if is_record:
        save = scope / 'save'
        save.mkdir()
        env['NATIVE5525_USER_DATA_DIR'] = save.as_posix()
    code, errors, text = run_phase(command, env, out / (name + '.log'),
                                   'PASS R4 initial' if is_record else None)
    if is_record and not errors:
        # A second process must read the first process's real, isolated slot.
        code, errors, text = run_phase(command + ['--', '--resume'], env,
                                       out / (name + '-resume.log'), 'PASS R4 resume')
    source_sha256 = hashlib.sha256((repo / 'godot/tests' / (name + '.gd')).read_bytes()).hexdigest()
    result = dict(name=name, source_sha256=source_sha256, passed=code == 0 and not errors, exit=code,
                  errors=errors, seconds=round(time.monotonic() - started, 3))
    if not result['passed']:
        for line in text.splitlines():
            if line.startswith(('FAIL ', 'ERROR:', 'SCRIPT ERROR:')):
                print(f'{name}: {line}', flush=True)
    results.append(result)
    target.write_text(json.dumps(results, ensure_ascii=False, indent=2), encoding='utf-8')
    print(json.dumps(result, ensure_ascii=False), flush=True)

raise SystemExit(0 if all(result['passed'] for result in results) else 1)
