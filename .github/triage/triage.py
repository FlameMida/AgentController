"""Apply fixed labels and a maintainer to newly opened issues, never to PRs."""
import json
import os
from pathlib import Path
import re
import subprocess

MAINTAINER = "FlameMida"
FORMS = {
    "bug": {"bug"},
    "remote": {"enhancement", "area:hardware"},
    "feature": {"enhancement"},
    "web": {"documentation", "area:website"},
    "help": {"question"},
}
HEADINGS = {
    "受影响的功能 / Area": "bug",
    "品牌与型号 / Make and model": "remote",
    "使用场景和问题 / Use case": "feature",
    "页面地址或文档路径 / Page URL or file": "web",
    "希望完成的操作 / Question": "help",
}
AREAS = {
    "蓝牙连接与识别": "area:bluetooth",
    "按键与应用场景": "area:mapping",
    "语音与输入法": "area:voice",
    "界面与系统浮层": "area:ui",
    "安装、构建或权限": "area:setup",
}
TYPES = {"bug", "enhancement", "documentation", "question"}


def classify(issue):
    # Use exact form fields, not arbitrary text or commands in a submitted report.
    body = (issue.get("body") or "").replace("\r\n", "\n")
    sections = re.split(r"(?m)^### ([^\n]+)$", body)
    form = HEADINGS.get(sections[1]) if len(sections) > 1 else None
    prefix = re.match(r"^\s*\[([a-zA-Z]+)\]", issue["title"])
    if not form and prefix:
        form = prefix[1].lower()
    present = {item["name"] for item in issue["labels"]}
    wanted = set(FORMS.get(form, ()))
    if form == "bug" and len(sections) > 1 and HEADINGS.get(sections[1]) == "bug":
        area = AREAS.get(sections[2].strip())
        if area:
            wanted.add(area)
    if present & TYPES:
        wanted -= TYPES
    if not (present & TYPES or wanted):
        wanted.add("needs-triage")
    return sorted(wanted - present)


def api(path, data=None):
    command = ["gh", "api", "repos/" + os.environ["GITHUB_REPOSITORY"] + "/" + path]
    if data:
        command.extend(["--method", "POST", "--input", "-"])
    result = subprocess.check_output(command, input=json.dumps(data).encode() if data else None)
    return json.loads(result) if result.strip() else None


def route(number, request=api):
    path = "issues/%d" % number
    issue = request(path)
    if "pull_request" in issue or issue["state"] != "open":
        return
    missing = classify(issue)
    if missing:
        # POST is additive. A replacement write could lose a maintainer's changes.
        request(path + "/labels", {"labels": missing})
        issue = request(path)
        if not set(missing).issubset(item["name"] for item in issue["labels"]):
            raise RuntimeError("GitHub did not apply the requested labels")
    if issue["state"] == "open" and not issue["assignees"]:
        updated = request(path + "/assignees", {"assignees": [MAINTAINER]})
        if not any(user["login"] == MAINTAINER for user in updated["assignees"]):
            raise RuntimeError("The configured maintainer is not assignable")


def verify():
    expected = {"needs-triage", *AREAS.values()}.union(*FORMS.values())
    actual = {item["name"] for item in api("labels?per_page=100")}
    if not expected <= actual:
        raise RuntimeError("Missing repository labels: " + ", ".join(sorted(expected - actual)))
    api("assignees/" + MAINTAINER)
    print("Verified %d repository labels and assignee %s" % (len(expected), MAINTAINER))


if __name__ == "__main__":
    if os.environ["GITHUB_EVENT_NAME"] == "workflow_dispatch":
        verify()
    else:
        event = json.loads(Path(os.environ["GITHUB_EVENT_PATH"]).read_text())
        if os.environ["GITHUB_EVENT_NAME"] == "issues" and event["action"] == "opened":
            route(event["issue"]["number"])
