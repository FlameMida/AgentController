"""在 gh-pages 工作树核对用户从网页实际读取的文件。"""
import json
import struct
import sys
import unittest
from html.parser import HTMLParser
from pathlib import Path


SITE = Path(__file__).resolve().parents[1] / "docs"


class Tags(HTMLParser):
    def __init__(self, page=SITE / "index.html"):
        super().__init__()
        self.elements = []
        self.sections = []
        self.hero_video = False
        self.feed(page.read_text() if page.is_file() else "")

    def handle_starttag(self, tag, attrs):
        attrs = dict(attrs)
        self.elements.append((tag, attrs))
        if tag == "section":
            self.sections.append(attrs.get("class", "").split())
        if tag == "video" and self.sections and "hero" in self.sections[-1]:
            self.hero_video = True

    def handle_endtag(self, tag):
        if tag == "section":
            self.sections.pop()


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
        self.assertIn("nodownload", movie.get("controlslist", "").split())
        raw = (SITE / movie["src"]).read_bytes()
        self.assertIn(b"ftyp", raw[:16])
        self.assertIn(b"avc1", raw)
        self.assertIn(b"mp4a", raw)
        self.assertLess(raw.index(b"moov"), raw.index(b"mdat"))

    def test_inline(self):
        page = Tags()
        self.assertTrue(page.hero_video, "播放器应直接位于首页主视觉内")
        self.assertFalse(any(tag == "dialog" or a.get("aria-haspopup") == "dialog"
                             for tag, a in page.elements))
        self.assertTrue(any(tag == "a" and a.get("href") == "#player"
                            for tag, a in page.elements))
        self.assertFalse(any(tag == "a" and ("download" in a or ".mp4" in a.get("href", ""))
                            for tag, a in page.elements))
        self.assertNotIn("下载", (SITE / "index.html").read_text())
        self.assertNotIn(".mp4)", (SITE.parent / "README.md").read_text())
        self.assertTrue(any(tag == "track" and a.get("kind") == "captions"
                            and (SITE / a["src"]).is_file() for tag, a in page.elements))

    def test_languages(self):
        movies = []
        for lang, file, other in [("en", SITE / "en/index.html", "zh-CN"),
                                   ("zh-CN", SITE / "index.html", "en")]:
            page = Tags(file)
            self.assertTrue(page.hero_video, file)
            nodes = page.elements
            self.assertTrue(any(t == "html" and a.get("lang") == lang for t,a in nodes))
            self.assertTrue(any(t == "a" and a.get("hreflang") == other for t,a in nodes))
            self.assertFalse(any(t == "a" and ("download" in a or ".mp4" in a.get("href", "")) for t,a in nodes))
            self.assertTrue(any(t == "track" and a.get("srclang") == lang for t,a in nodes))
            for tag, a in nodes:
                for key in ("src", "poster", "href"):
                    value = a.get(key, "").split("?")[0].split("#")[0]
                    if not value or value.startswith("https://"):
                        continue
                    dest = (file.parent / value).resolve()
                    self.assertTrue(dest.exists() and SITE in (dest, *dest.parents), value)
                    if tag == "video" and key == "src":
                        self.assertIn("nodownload", a.get("controlslist", ""))
                        movies.append(dest)
        self.assertEqual(len(set(movies)), 2)
        self.assertNotEqual(movies[0].read_bytes(), movies[1].read_bytes())

    def test_controls(self):
        entries = Tags().elements
        for key in ("reset", "copy", "drag"):
            matches = [tag for tag, a in entries if a.get("id") == key]
            self.assertEqual(matches, ["span" if key == "drag" else "button"])

    def test_buttons(self):
        for file in [SITE / "index.html", SITE / "en/index.html"]:
            page = Tags(file)
            self.assertTrue(any(a.get("id") == "response" and a.get("aria-live") == "polite"
                                for tag, a in page.elements), "点击按键后需要可见反馈")
            self.assertEqual(sum(tag == "button" and "data-action" in a for tag,a in page.elements), 3)
            self.assertTrue(any(tag == "button" and a.get("id") == "keyname" for tag,a in page.elements))
        layout = json.loads((SITE / "key-layout.js").read_text().split(" = ",1)[1].rstrip(";\n"))
        self.assertEqual(sum(len(shape["keys"]) for shape in layout.values()), 56)
        for name, shape in layout.items():
            raw = (SITE / "models" / (name + ".glb")).read_bytes()
            n = struct.unpack("<I", raw[12:16])[0]
            keys = {o["name"][4:]: o["extras"] for o in json.loads(raw[20:20+n])["nodes"]
                    if o["name"].startswith("Key_")}
            self.assertEqual(set(keys), set(shape["keys"]))
            for key, ref in keys.items():
                for got, expected in zip(shape["keys"][key], ref["center_mm"]):
                    self.assertAlmostEqual(got, expected, places=3)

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
