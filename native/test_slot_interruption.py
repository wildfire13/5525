"""Faults in a private slot before an atomic replacement must preserve the old save."""
import errno
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

from godot_files import run

HERE = Path(__file__).resolve().parent


class SlotInterruption(unittest.TestCase):
    def test_full_and_interrupted_replacement(self):
        raw = subprocess.check_output(
            [os.environ.get('NATIVE5525_NODE', 'node'), 'test_delivery_safety.cjs', '--fixtures'],
            cwd=HERE)
        save = json.loads(raw)['legacy']
        save['godotCampaignId'] = 'b' * 32
        save['state']['characters']['character_mirei']['inventory']['potion'] = 2
        with tempfile.TemporaryDirectory() as folder:
            def slot(action, **args):
                return run(dict(action=action, profile_dir=folder, **args))

            digest = slot('slot_write', expected='', data=save)['sha256']
            change = json.loads(json.dumps(save))
            change['state']['gold'] += 180
            change['state']['characters']['character_mirei']['inventory']['potion'] -= 1
            request = dict(action='slot_write', profile_dir=folder, expected=digest, data=change)
            with patch('godot_files.os.fsync', side_effect=OSError(errno.ENOSPC, 'full')):
                with self.assertRaises(OSError) as error:
                    run(request)
                self.assertEqual(error.exception.errno, errno.ENOSPC)
            self.assertEqual(slot('slot_read')['sha256'], digest)
            # Terminate only a new helper after flush, immediately before os.replace.
            child = subprocess.run([sys.executable, '-c',
                'import os,sys,json,godot_files as g;g.publish_replace=lambda *args:os._exit(71);'
                'g.run(json.load(sys.stdin))'], input=json.dumps(request), text=True, cwd=HERE)
            self.assertEqual(child.returncode, 71)
            recovered = slot('slot_read')
            self.assertEqual(recovered['sha256'], digest)
            self.assertEqual(recovered['save']['state'], save['state'])
            self.assertNotIn('settlement', recovered['save']['state']['result'])
            slot('slot_write', expected=digest, data=change)
            self.assertEqual(slot('slot_read')['save']['state'], change['state'])
