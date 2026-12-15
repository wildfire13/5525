"""Real Node process restarts using disposable Gate 2 and mismatched profiles."""
import os
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from bridge_test_session import Session


class DispatchProfiles(unittest.TestCase):
    def start(self, root, profile='gate2-profile'):
        with patch.dict(os.environ, NATIVE5525_GATE2_ROOT=str(root),
                        NATIVE5525_USER_DATA_DIR=str(root / profile), HOME=str(root / 'home')):
            bridge = Session()
        self.addCleanup(bridge.close)
        return bridge

    def test_restart_pending_commit_once_and_reject_partial_opt_in(self):
        with TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            bridge = self.start(root)
            reply = bridge.call(op='campaign_start', returningPlayer=False)
            self.assertTrue(reply['ok'])
            reply = bridge.call(op='campaign', action='createPlayer', args=[
                dict(race='human', sex='female', job='job_porter', name='ナギ')])
            self.assertTrue(reply['ok'], reply.get('error'))
            reply = bridge.call(op='campaign', action='desk',
                                args=['split', reply['campaign']['desk']['key'], 'character_teo'])
            self.assertTrue(reply['ok'], reply.get('error'))
            before = bridge.call(op='campaign_save')['data']
            old = reply['campaign']['desk']['handoffs'][0]
            def transfer(session, quote):
                return session.call(op='campaign', action='desk', args=[
                    'handoff', quote['key'], quote['from'], quote['to'], quote['item']])
            other = self.start(root, 'unrelated')
            initial = other.call(op='campaign_start')
            self.assertNotIn('desk', initial['campaign'])
            own = other.call(op='campaign_save')['data']
            self.assertFalse(other.call(op='campaign_load', data=before)['ok'])
            self.assertEqual(own, other.call(op='campaign_save')['data'])
            reopened = self.start(root)
            loaded = reopened.call(op='campaign_load', data=before)
            self.assertFalse(transfer(reopened, old)['ok'])
            self.assertEqual(before, reopened.call(op='campaign_save')['data'])
            q = loaded['campaign']['desk']['handoffs'][0]
            self.assertTrue(transfer(reopened, q)['ok'])
            after = reopened.call(op='campaign_save')['data']
            self.assertFalse(transfer(reopened, q)['ok'])
            final = self.start(root)
            self.assertTrue(final.call(op='campaign_load', data=after)['ok'])
            self.assertFalse(transfer(final, q)['ok'])
            self.assertEqual(after, final.call(op='campaign_save')['data'])
            members = after['state']['characters']
            self.assertEqual(members[q['to']]['inventory'][q['item']], 1)
            self.assertNotIn(q['item'], members[q['from']]['inventory'])
            self.assertEqual(after['state']['worldTime'], 0)

    def test_normal_permit_roundtrip_and_profile_boundary(self):
        import json
        import subprocess
        with TemporaryDirectory() as folder:
            root = Path(folder).resolve()
            profile = root / 'gate0-profile'
            profile.mkdir()
            env = dict(os.environ, CAMPAIGN_456_QA_ROOT=str(root),
                       NATIVE5525_USER_DATA_DIR=str(profile), HOME=str(root / 'home'))
            subprocess.run([env.get('NATIVE5525_NODE', 'node'), 'test_campaign_dispatch.cjs', '--opened'],
                           cwd=Path(__file__).parent, env=env, check=True)
            saved = json.loads((profile / 'autosave.json').read_text(encoding='utf-8'))
            bridge = self.start(root, 'gate0-profile')
            def load(session, data):
                return session.call(op='campaign_load', data=data)
            reply = load(bridge, saved)
            self.assertTrue(reply['ok'], reply.get('error'))
            desk = reply['campaign']['desk']
            self.assertEqual([r['id'] for r in desk['recruits']], ['character_teo'])
            def command(session, view, cmd, *args):
                return session.call(op='campaign', action='desk', args=[cmd, view['key'], *args])
            self.assertFalse(command(bridge, desk, 'split', 'character_erne')['ok'])
            split = command(bridge, desk, 'split', 'character_teo')
            self.assertTrue(split['ok'])
            self.assertFalse(command(bridge, desk, 'split', 'character_teo')['ok'])
            data = bridge.call(op='campaign_save')['data']
            self.assertFalse(load(self.start(root), data)['ok'])
            other = self.start(root, 'gate0-profile')
            fresh = load(other, data)
            self.assertTrue(fresh['ok'])
            self.assertTrue(fresh['campaign']['desk']['combat'])
            self.assertEqual(len(fresh['campaign']['desk']['parties']), 2)
            del data['state']['dispatch']['permit']
            self.assertFalse(load(other, data)['ok'])
            self.assertIn('permit', other.call(op='campaign_save')['data']['state']['dispatch'])
            # Play through the production bridge, including the normal combat
            # guard, while the other party stays at home.
            view = fresh['campaign']['desk']
            for cmd, args in [('focus', ['party-2']), ('move', ['west']), ('advance', [])]:
                reply = command(other, view, cmd, *args)
                self.assertTrue(reply['ok'], reply.get('error'))
                view = reply['campaign']['desk']
            event = view['priority']
            self.assertEqual(event['partyId'], 'party-2')
            reply = command(other, view, 'respond', 'party-2', event['eventId'], 'fight')
            self.assertTrue(reply['ok'], reply.get('error'))
            self.assertTrue(reply['campaign']['dispatchField'])
            deployed = other.call(op='campaign_save')['data']
            restored = self.start(root, 'gate0-profile')
            reply = load(restored, deployed)
            self.assertTrue(reply['ok'], reply.get('error'))
            self.assertTrue(reply['campaign']['dispatchField'])
            self.assertTrue(restored.call(op='campaign', action='begin')['ok'])
