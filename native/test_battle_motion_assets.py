"""Check battle sheets against the two live appearance catalogs."""
import json
from pathlib import Path
import unittest

from PIL import Image


NATIVE = Path(__file__).resolve().parent
SHEETS = NATIVE.parent / 'godot' / 'assets' / 'battle_motion'
CELL = 384
FRAMES = 8


class BattleMotionTests(unittest.TestCase):
    def test_enemy_poses_match_current_portraits(self):
        appearances = json.loads((NATIVE / 'data' / 'enemy-appearances.json').read_text(encoding='utf-8'))
        for enemy in appearances:
            key = enemy['portraitKey']
            with self.subTest(portrait=key):
                self.check_sheet(SHEETS / 'enemy' / f'{key}_atlas.webp', 5, 5)

    def test_each_playable_character_has_complete_transparent_frames(self):
        people = json.loads((NATIVE / 'data' / 'character-identities.json').read_text(encoding='utf-8'))
        for person in people:
            with self.subTest(character=person['id']):
                name = person['id'].removeprefix('character_')
                rows = 6 if person['job'] == 'job_porter' else 7
                self.check_sheet(SHEETS / f'{name}_atlas.webp', FRAMES, rows, allow_floor=True)

    def check_sheet(self, path, columns, rows, allow_floor=False):
        with Image.open(path) as sheet:
            self.assertEqual(sheet.format, 'WEBP')
            self.assertEqual(sheet.width, columns * CELL)
            self.assertIn(sheet.height - rows * CELL, (0, 96) if allow_floor else (0,))
            alpha = sheet.getchannel('A')
        for row in range(rows):
            for frame in range(columns):
                x, y = frame * CELL, row * CELL
                tile = alpha.crop((x, y, x + CELL, y + CELL))
                # Some sources peak at 253. Check both figure and clear background.
                histogram = tile.histogram()
                minimum_area = CELL * CELL // 100
                self.assertGreater(histogram[0], minimum_area, (row, frame))
                self.assertGreater(sum(histogram[230:]), minimum_area, (row, frame))
