"""Story-specific illustrations are not town-wide facility backgrounds."""
import hashlib
from pathlib import Path
from PIL import Image

root = Path(__file__).resolve().parents[1] / "assets/story_events"
# #517, image-generation担当, delivered 02 (first draft rejected).
approved = {
    "emma_loom_before.png": "2a131f90f1ab4c0ea354a571abb360e976f40b8aa96b99d4f2d058f055e8ccb5",
    "emma_loom_after.png": "1e44f62c9640229103ca90f7b1ad230ff3926e57bc8ea661e5b80fb5a4a90053",
}
assert {p.name for p in root.glob("*.png")} == set(approved)
for name, expected in approved.items():
    path = root / name
    assert hashlib.sha256(path.read_bytes()).hexdigest() == expected
    with Image.open(path) as image:
        assert image.format == "PNG" and image.size == (1920, 1080) and image.mode == "RGB"
        image.verify()
    print("PASS approved story illustration " + name)
