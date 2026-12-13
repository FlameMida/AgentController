"""Regression tests for PR selection, review coverage and comment safety."""
from pathlib import Path
import unittest
from unittest.mock import Mock

module = Path(__file__).with_name('review.py')
if module.exists():
    import review


class ReviewTests(unittest.TestCase):
    def setUp(self):
        self.assertTrue(module.exists(), "Missing trusted review entry point")
        self.sha = "b" * 40
        self.pr = {"number": 5, "state": "open", "draft": False,
                   "head": {"sha": self.sha, "ref": "patch", "repo": {"id": 13}},
                   "base": {"sha": "c" * 40, "repo": {"full_name": "owner/project"}}}
        self.run = {"head_sha": self.sha, "head_branch": "patch", "head_repository": {"id": 13}}

    def test_only_current_pr(self):
        self.assertTrue(review.matches(self.pr, self.run, "owner/project"))
        for field, value in [("state", "closed"), ("draft", True)]:
            self.assertFalse(review.matches(dict(self.pr, **{field:value}), self.run, "owner/project"))
        for field, value in [("head_sha", "a"*40), ("head_branch", "else"), ("head_repository", {"id":2})]:
            self.assertFalse(review.matches(self.pr, dict(self.run, **{field:value}), "owner/project"))

    def test_hunks_and_budget(self):
        files = [
            {"filename":"image.png"},
            {"filename":".env", "patch":"@@ -0,0 +1 @@\n+SECRET=secret"},
            {"filename":"Sources/App.swift", "patch":"@@ -8,2 +8,3 @@\n a\n-b\n+c\n+d\n@@ -25 +41 @@\n-e\n+f"},
            {"filename":"huge.js", "patch":"@@ -1 +1 @@\n+" + "x"*40000},
        ]
        result = review.prepare(files)
        self.assertNotIn("SECRET", result["diff"])
        self.assertEqual([x[1] for x in result["lines"]], [9,10,41])
        self.assertTrue(result["partial"])
        self.assertLessEqual(len(result["diff"].encode()), review.BUDGET)

    def test_only_report_real_changed_lines(self):
        sample = review.prepare([{"filename":"a.swift", "patch":"@@ -0,0 +7 @@\n+a"}])
        findings = [{"id":1, "impact":"high", "issue":"Index can exceed the array size."},
                    {"id":-1, "impact":"high", "issue":"no line"},
                    {"id":44, "impact":"medium", "issue":"invented line"}]
        comment = review.render(sample, findings, self.sha)
        self.assertIn("a.swift:7", comment)
        self.assertNotIn("invented line", comment)
        self.assertNotIn("no line", comment)
        self.assertIn(self.sha, comment)

    def test_untrusted_markdown(self):
        sample = review.prepare([{"filename":"@owner/x\n.swift", "patch":"@@ -0,0 +1 @@\n+a"}])
        msg = review.render(sample, [{"id":1, "impact":"high", "issue":"</pre> @team [click](https://bad.invalid)\n::: test"}], self.sha)
        self.assertNotIn("@", msg)
        self.assertNotIn("https://", msg)
        self.assertNotIn("<", msg.replace(review.marker(self.sha),""))

    def test_old_or_duplicate_never_posted(self):
        request = Mock()
        request.return_value = dict(self.pr, state="closed")
        review.publish(request, 5, self.sha, [])
        self.assertEqual(request.call_count,1)
        request.reset_mock()
        request.side_effect = [self.pr,[{"body":review.marker(self.sha),"user":{"login":"github-actions[bot]"}}]]
        review.publish(request, 5, self.sha, [])
        self.assertEqual(request.call_count,2)

    def test_comment_only_after_second_head_check(self):
        request = Mock()
        files = [{"filename":"a.swift","patch":"@@ -0,0 +2 @@\n+a"}]
        request.side_effect = [self.pr, [], files, self.pr, {}]
        review.publish(request, 5, self.sha, [{"id":1,"impact":"high","issue":"Example failure."}])
        payload = request.call_args.args[1]
        self.assertEqual(payload['event'],'COMMENT')
        self.assertEqual(payload['commit_id'],self.sha)
        self.assertIn("a.swift:2",payload['body'])
        request.reset_mock()
        request.side_effect = [self.pr, [], files, dict(self.pr, head={"sha":"f"*40})]
        review.publish(request, 5, self.sha, [])
        self.assertEqual(request.call_count,4)
