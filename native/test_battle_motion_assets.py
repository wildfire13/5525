"""Check playable battle sheets against the live identity catalog."""
import json
from pathlib import Path
import unittest

from PIL import Image


NATIVE = Path(__file__).resolve().parent
SHEETS = NATIVE.parent / 'godot' / 'assets' / 'battle_motion'
CELL = 384
FRAMES = 8


class BattleMotionTests(unittest.TestCase):
    def test_each_playable_character_has_complete_transparent_frames(self):
        people = json.loads((NATIVE / 'data' / 'character-identities.json').read_text(encoding='utf-8'))
        for person in people:
            with self.subTest(character=person['id']):
                name = person['id'].removeprefix('character_')
                rows = 6 if person['job'] == 'job_porter' else 7
                with Image.open(SHEETS / f'{name}_atlas.webp') as sheet:
                    self.assertEqual(sheet.format, 'WEBP')
                    self.assertEqual(sheet.width, FRAMES * CELL)
                    # Some characters have a final short strip for dropped items.
                    self.assertIn(sheet.height - rows * CELL, (0, 96))
                    alpha = sheet.getchannel('A')
                for row in range(rows):
                    for frame in range(FRAMES):
                        x, y = frame * CELL, row * CELL
                        tile = alpha.crop((x, y, x + CELL, y + CELL))
                        # Some sources peak at 253. Check for a visible figure and
                        # clear background, which a single opaque pixel cannot prove.
                        histogram = tile.histogram()
                        minimum_area = CELL * CELL // 100
                        self.assertGreater(histogram[0], minimum_area, (row, frame))
                        self.assertGreater(sum(histogram[230:]), minimum_area, (row, frame))
