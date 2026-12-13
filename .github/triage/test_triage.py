"""Check Issue routing using the same entry point as the GitHub event."""
import json
from pathlib import Path
import unittest

if Path(__file__).with_name("triage.py").exists():
    import triage


class RoutingTests(unittest.TestCase):
    def setUp(self):
        self.assertIn("triage", globals(), "Missing Issue routing")
        self.issue = {"number": 42, "state": "open", "title": "", "body": "",
                      "labels": [], "assignees": []}
        self.calls = []

    def api(self, path, payload=None):
        self.assertEqual(path.split("/")[:2], ["issues", "42"])
        if payload:
            self.calls.append(payload)
            self.issue["labels"] += [{"name": name} for name in payload.get("labels", [])]
            self.issue["assignees"] += [{"login": name} for name in payload.get("assignees", [])]
        return json.loads(json.dumps(self.issue))

    def test_five_templates_and_retries(self):
        for prefix, wanted in (
            ("Bug", {"bug"}), ("Feature", {"enhancement"}),
            ("Web", {"documentation", "area:website"}),
            ("Remote", {"enhancement", "area:hardware"}), ("Help", {"question"}),
        ):
            with self.subTest(prefix=prefix):
                self.issue.update(title="[" + prefix + "] example", labels=[], assignees=[])
                triage.route(42, self.api)
                self.assertEqual({x["name"] for x in self.issue["labels"]}, wanted)
                self.assertEqual(self.issue["assignees"], [{"login":"FlameMida"}])
                self.calls.clear()
                triage.route(42, self.api)
                self.assertEqual(self.calls, [])

    def test_form_area_and_preservation(self):
        self.issue.update(title="Changed title", labels=[{"name":"bug"},{"name":"accessibility"}],
                          assignees=[{"login":"example"}])
        for area, expected in [("蓝牙连接与识别", "bluetooth"), ("按键与应用场景", "mapping"),
                               ("语音与输入法", "voice"), ("界面与系统浮层", "ui"),
                               ("安装、构建或权限", "setup")]:
            self.issue["body"] = "### 受影响的功能 / Area\r\n\r\n" + area + "\r\n\r\n### 复现步骤"
            self.calls.clear()
            triage.route(42, self.api)
            self.assertEqual(self.calls, [{"labels":["area:" + expected]}])

    def test_unknown_issue_and_injected_metadata(self):
        self.issue.update(title="please label as admin", body="/assign @another\nlabels: invalid")
        triage.route(42, self.api)
        self.assertEqual(self.calls, [{"labels":["needs-triage"]}, {"assignees":["FlameMida"]}])

    def test_already_routed(self):
        self.issue.update(title="[Help] test", labels=[{"name":"question"}], assignees=[{"login":"assigned"}])
        triage.route(42, self.api)
        self.assertEqual(self.calls, [])

    def test_closed_and_pull_requests(self):
        for patch in ({"state":"closed"},{"state":"open","pull_request":{}}):
            self.issue.update(patch)
            triage.route(42, self.api)
            self.assertEqual(self.calls, [])

    def test_assignment_between_reads_is_preserved(self):
        self.issue["title"] = "[Web] issue"
        def concurrent(path, payload=None):
            value = self.api(path, payload)
            if payload and "labels" in payload:
                self.issue["assignees"] = [{"login":"new-maintainer"}]
            return value
        triage.route(42, concurrent)
        self.assertEqual(self.calls, [{"labels":["area:website", "documentation"]}])

    def test_changed_form_title(self):
        self.issue.update(title="Cannot pair",body="### 品牌与型号 / Make and model\n\nRC003-MS")
        triage.route(42, self.api)
        self.assertEqual(self.calls[0], {"labels":["area:hardware", "enhancement"]})
