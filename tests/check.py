"""在 gh-pages 工作树核对用户从网页实际读取的文件。"""
import json
import struct
import sys
import unittest
from html.parser import HTMLParser
from pathlib import Path


SITE = Path(__file__).resolve().parents[1] / "docs"


class Tags(HTMLParser):
    def __init__(self):
        super().__init__()
        self.elements = []
        page = SITE / "index.html"
        self.feed(page.read_text() if page.is_file() else "")

    def handle_starttag(self, tag, attrs):
        self.elements.append((tag, dict(attrs)))


class Site(unittest.TestCase):
    def test_film(self):
        elements = Tags().elements
        film = [tag for name, tag in elements if name == "video"]
        self.assertEqual(len(film), 1, "首页需有宣传片播放器")
        movie = film[0]
        self.assertIn("controls", movie)
        self.assertIn("playsinline", movie)
        self.assertNotIn("autoplay", movie)
        self.assertTrue((SITE / movie["poster"]).is_file())
        self.assertTrue(any(t.get("href") == movie["src"] for k,t in elements if k == "a"))
        raw = (SITE / movie["src"]).read_bytes()
        self.assertIn(b"ftyp", raw[:16])
        self.assertIn(b"avc1", raw)
        self.assertIn(b"mp4a", raw)
        self.assertLess(raw.index(b"moov"), raw.index(b"mdat"))

    def test_controls(self):
        entries = Tags().elements
        for key in ("reset", "copy", "drag"):
            matches = [tag for tag, a in entries if a.get("id") == key]
            self.assertEqual(matches, ["span" if key == "drag" else "button"])

    def test_models(self):
        nodes = Tags().elements
        models = {a["data-model"] for tag,a in nodes if tag == "button" and "data-model" in a}
        self.assertEqual(models, {"RC003-MS", "RC001-MS", "G9N9N", "GY3LE"})
        self.assertEqual(len({a["data-feature"] for tag,a in nodes if tag == "button" and "data-feature" in a}), 3)
        for name in models:
            data = (SITE / "models" / (name + ".glb")).read_bytes()
            self.assertEqual(struct.unpack("<4sII", data[:12]), (b"glTF", 2, len(data)))
            size = struct.unpack("<I", data[12:16])[0]
            keys = {n["name"] for n in json.loads(data[20:20+size])["nodes"]}
            self.assertTrue({"Key_left", "Key_up", "Key_down", "Key_right", "Key_select"} <= keys)
            self.assertTrue({"Key_assistant", "Key_voice"} & keys)
            self.assertTrue((SITE / "models" / (name + ".webp")).is_file())


if __name__ == "__main__":
    cases = ["Site.test_" + arg for arg in sys.argv[1:]]
    unittest.main(argv=[sys.argv[0], *cases])
