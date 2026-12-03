#!/usr/bin/env python3
"""Cheap, synthetic mutation cases for update-launch.py."""

import atexit
from contextlib import redirect_stdout
from copy import deepcopy
import importlib.util
from io import StringIO
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch


source = sys.argv[1]
mutations = {}
if len(sys.argv) > 2:
    mutations = {
        "scope": ('if not APP.fullmatch(path) or old_mode != "100644" or new_mode != "100644":', 'if old_mode != "100644" or new_mode != "100644":'),
        "publish-attempt": ("if not manual and attempt == current:", "if not manual:"),
        "publish-orphan": ('if observed != previous or not any(p["head"]["sha"] == previous', 'if False and not any(p["head"]["sha"] == previous'),
        "publish-readback": ('if observed != sha:\n                    raise ValueError(f"push readback', 'if False:\n                    raise ValueError(f"push readback'),
        "split-routing": ('if kind in ("cli", "gui"):', 'if kind in ("cli", "gui", "manual"):'),
        "settle": ('and any(now.get("address") == address and now.get("pid") == client["pid"]\n                        for now in settled)', 'and True'),
        "readiness-once": ('time.sleep(min(1, remaining))', 'break'),
        "omarchy": ('for name, producer in sorted(required.items()) if (name, producer) not in seen',
                    'for name, producer in sorted(required.items()) if name != "omarchy" and (name, producer) not in seen'),
        "box": ('for name, producer in sorted(required.items()) if (name, producer) not in seen',
                'for name, producer in sorted(required.items()) if name != "box" and (name, producer) not in seen'),
        "producer": ('if (name, producer) not in seen', 'if (name, None) not in seen'),
        "check-head": ('if run["head_sha"] != head:', 'if False:'),
        "queued": ('if run["status"] in {"in_progress", "completed"} and run.get("conclusion") not in {"neutral", "skipped"}:',
                   'if run.get("conclusion") not in {"neutral", "skipped"}:'),
        "skipped": (' and run.get("conclusion") not in {"neutral", "skipped"}', ''),
        "pending-wait": ('raise ChecksPending(', 'raise ValueError('),
        "verdict-head": ('verdict.get("sha") != sha or ', ''),
        "manual": ('results[app] == "PASS" for app in apps', 'results[app] in {"PASS", "MANUAL"} for app in apps'),
        "complete": ('set(results) == set(apps) and all(\n        results[app] == "PASS" for app in apps',
                     'all(\n        result == "PASS" for result in results.values()'),
        "attempt": ('if publication is not None and any(verdict.get(key) != value for key, value in publication.items()):',
                    'if False:'),
        "rules-live": ('if applied != WRITER_RULES:', 'if False:'),
        "rules-ref": ('or live["conditions"] != {"ref_name": {"include": [f"refs/heads/{BRANCH}"], "exclude": []}}', ''),
        "rules-revision": ('("id", "updated_at", "target", "source_type", "source", "enforcement", "conditions")',
                           '("id", "target", "source_type", "source", "enforcement", "conditions")'),
        "rules-update": ('or any(rule.get("parameters", {}).get("update_allows_fetch_and_merge", False)\n                   for rule in live["rules"])', ''),
        "candidate-head": ('or pr["head"]["sha"] != head', ''),
    }
    if sys.argv[2] == "list":
        print("\n".join(mutations))
        sys.exit(0)
    before, after = mutations[sys.argv[2]]
    code = open(source, encoding="utf-8").read()
    if code.count(before) != 1:
        print(f"mutation {sys.argv[2]} did not apply exactly once", file=sys.stderr)
        sys.exit(2)
    with tempfile.NamedTemporaryFile(mode="w", prefix="update-launch-fixture-", suffix=".py", delete=False) as temporary:
        temporary.write(code.replace(before, after))
        source = temporary.name
    atexit.register(os.unlink, source)

spec = importlib.util.spec_from_file_location("update_launch", source)
launch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(launch)
# Each mutation only needs the fixture class that covers that guard.
if len(sys.argv) > 2:
    suite = "Publication" if sys.argv[2].startswith("publish-") else "Fixture"
    sys.argv = [sys.argv[0], suite]
else:
    sys.argv = [sys.argv[0]]

QT = b'''version = "0.1.0";
src = fetchFromGitHub {
  url = "https://example.test/app";
  hash = "sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=";
};
wrapper = "safe";
'''
HEY = b'''version = "1.0.0";
hashes = {
  "x86_64-linux" = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa";
  "aarch64-linux" = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb";
};
'''


def changed(path, old, new, before="100644", after="100644"):
    return {path: (before, after, old, new)}


class ReadinessClock:
    def __init__(self):
        self.now = 100
        self.sleeps = []

    def monotonic(self):
        return self.now

    def sleep(self, seconds):
        self.sleeps.append(seconds)
        self.now += seconds


class Publication(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.dir = Path(temp.name)
        self.state = self.dir / "prs"
        self.state.write_text("[]")
        self.output = self.dir / "outputs"
        self.summary = self.dir / "summary"
        self.script = Path(source).resolve()
        self.env = {"PATH": f"{self.dir}:{os.environ['PATH']}", "GIT_CONFIG_GLOBAL": os.devnull,
                    "GIT_CONFIG_NOSYSTEM": "1", "READ_TOKEN": "fixture", "GH_REPO": "owner/repo", "BOT": "updater[bot]",
                    "RUNNER_TEMP": str(self.dir), "GITHUB_SERVER_URL": "https://example.test",
                    "GITHUB_OUTPUT": str(self.output), "GITHUB_STEP_SUMMARY": str(self.summary),
                    "GITHUB_RUN_ID": "42", "GITHUB_RUN_ATTEMPT": "1", "BUMP_ATTEMPT": "1", "ARTIFACT_ID": "77"}
        self.git("init", "-q")
        self.git("config", "user.name", "Fixture")
        self.git("config", "user.email", "fixture@example.test")
        self.git("init", "-q", "--bare", "remote")
        self.git("remote", "add", "origin", str(self.dir / "remote"))
        apps = self.dir / "pkgs/apps"
        apps.mkdir(parents=True)
        catalog = self.dir / "data/update-launch.json"
        catalog.parent.mkdir()
        catalog.write_text(json.dumps({"once": {"kind": "cli"}, "cards": {"kind": "manual", "reason": "game startup"}}))
        for name in ("once", "cards"):
            (apps / f"{name}.nix").write_bytes(QT)
        self.git("add", "data", "pkgs")
        base = self.git("commit-tree", self.git("write-tree"), "-m", "base")
        self.env["GITHUB_SHA"] = base
        for path in apps.iterdir():
            path.write_bytes(QT.replace(b"0.1.0", b"0.2.0"))
        self.git("add", "pkgs")
        subsets = subprocess.check_output([sys.executable, self.script, "split", "--base", base,
                                           "--head", self.git("write-tree")], cwd=self.dir, env=self.env)
        self.subsets = self.dir / "subsets.json"
        self.subsets.write_bytes(subsets)
        self.outcome = self.dir / "update-candidate/outcome.json"
        self.outcome.parent.mkdir()
        self.outcome.write_text('{"update_failed":false,"build_failed":[]}')
        gh = self.dir / "gh"
        gh.write_text(f"#!{sys.executable}\n" + FAKE_GH)
        gh.chmod(0o755)

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.dir, env=self.env, text=True).strip()

    def publish(self, error=None, **env):
        self.output.write_text("")
        self.summary.write_text("")
        result = subprocess.run([sys.executable, self.script, "publish"], cwd=self.dir, env=self.env | env,
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 1 if error else 0, result.stderr)
        if error:
            self.assertIn(error, self.summary.read_text())
            self.assertEqual(self.output.read_text(), "")
        return self.output.read_text()

    def heads(self):
        return self.git("ls-remote", "--heads", "origin")

    def test_manual_hold_and_protected_hold(self):
        mixed = self.subsets.read_text()
        self.subsets.write_text(json.dumps(json.loads(mixed) | {"protected_tree": None}))
        self.assertEqual(self.publish(), "")
        manual = self.heads()
        self.assertEqual(len(manual.splitlines()), 1)
        self.assertTrue(manual.endswith("-manual"))
        self.subsets.write_text(mixed)
        self.env["GITHUB_RUN_ID"] = "43"
        self.assertIn("pr=2\n", self.publish())
        self.assertIn(manual, self.heads())
        self.assertIn("pkgs/apps/cards.nix: game startup", self.summary.read_text())
        heads = self.heads()
        self.assertEqual(self.publish(GITHUB_RUN_ID="44"), "")
        self.assertIn("Holding update/pinned-packages PR #2", self.summary.read_text())
        self.assertEqual(self.heads(), heads)
        self.assertEqual(len(json.loads(self.state.read_text())), 2)

    def test_incomplete_and_matching_retries(self):
        self.outcome.write_text('{"update_failed":true,"build_failed":["bad"]}')
        output = self.publish()
        self.assertIn("pr=1\n", output)
        for pr in json.loads(self.state.read_text()):
            self.assertIn("Updater failed: True", pr["body"])
            self.assertIn("Reverted, did not build: bad", pr["body"])
            self.assertTrue(pr["draft"])
        self.assertEqual(self.publish(), output)
        self.assertEqual(self.publish(GITHUB_RUN_ATTEMPT="2"), "")
        self.publish("producer artifact", ARTIFACT_ID="78")
        self.assertEqual(len(json.loads(self.state.read_text())), 2)
        workflow = Path(os.environ["UPDATE_WORKFLOW"]).read_text()
        self.assertIn("steps.validate.outputs.clean == 'true' && needs.bump.result == 'success'", workflow)
        self.assertIn('python3 .github/scripts/update-launch.py publish', workflow)

    def test_ambiguous_writes_and_partial_publication(self):
        # post-receive cannot change push's exit status. Wrap the real transport to lose its reply.
        wrapper = self.dir / "git"
        real = shutil.which("git")
        wrapper.write_text(f"#!{sys.executable}\nimport subprocess, sys\n"
                           f"rc = subprocess.call([{real!r}, *sys.argv[1:]])\n"
                           "sys.exit(1 if sys.argv[1] == 'push' else rc)\n")
        wrapper.chmod(0o755)
        self.publish("missing expected PR", FAIL_MANUAL="1", LOST_CREATE="1")
        self.assertEqual(len(json.loads(self.state.read_text())), 1)
        heads = self.heads()
        self.assertEqual(len(heads.splitlines()), 2)
        self.assertIn("PR #1 at", self.summary.read_text())
        self.assertIn("exited 1; checking the remote ref", self.summary.read_text())
        self.assertEqual(self.publish(GITHUB_RUN_ATTEMPT="2", LOST_CREATE="1"), "")
        self.assertIn("belongs to attempt 1", self.summary.read_text())
        self.assertEqual(self.heads(), heads)
        self.assertEqual(len(json.loads(self.state.read_text())), 2)
        self.assertEqual(self.publish(GITHUB_RUN_ID="43"), "")
        self.assertIn("Holding update/pinned-packages PR #1", self.summary.read_text())

    def test_protected_orphan_recovers_only_in_the_original_run(self):
        self.publish("missing expected PR", FAIL_PROTECTED="1")
        heads = self.heads()
        self.assertTrue(heads.endswith("update/pinned-packages"))
        self.publish("unrelated orphan", GITHUB_RUN_ID="43")
        self.assertIn("rerun the original failed publication", self.summary.read_text())
        self.assertEqual(self.heads(), heads)
        self.assertEqual(self.publish(GITHUB_RUN_ATTEMPT="2"), "")
        self.assertIn("belongs to attempt 1", self.summary.read_text())
        self.assertIn(heads, self.heads())
        self.assertEqual(len(json.loads(self.state.read_text())), 2)

    def test_wrong_app_and_unrelated_orphan(self):
        self.publish("PR identity", WRONG_APP="1")
        heads = self.heads()
        self.publish("PR identity")
        self.assertEqual(self.heads(), heads)
        self.state.write_text("[]")
        self.publish("unrelated orphan", GITHUB_RUN_ID="43")
        self.assertEqual(self.heads(), heads)

    def test_closed_pr_and_changed_creation_response(self):
        self.publish()
        prs = json.loads(self.state.read_text())
        prs[0]["state"] = "closed"
        self.state.write_text(json.dumps(prs))
        heads = self.heads()
        self.publish("already closed")
        self.assertEqual(self.heads(), heads)
        self.assertEqual(len(json.loads(self.state.read_text())), 2)
        self.publish("PR changed", GITHUB_RUN_ID="43", WRONG_NUMBER="1")
        self.assertEqual(len(json.loads(self.state.read_text())), 3)

    def test_ref_race(self):
        self.publish("push readback", RACE="1")
        self.assertEqual(json.loads(self.state.read_text()), [])
        self.assertEqual(self.heads().split()[0], self.env["GITHUB_SHA"])


FAKE_GH = r'''
import json, os, subprocess, sys
from pathlib import Path
from urllib.parse import parse_qs

env = os.environ
def git(*args):
    return subprocess.check_output(["git", *args], text=True).strip()
assert sys.argv[1] == "api"
endpoint = sys.argv[2]
if endpoint.startswith("users/"):
    print(123)
    sys.exit()
endpoint = endpoint.removeprefix("repos/owner/repo/")
store = Path("prs")
prs = json.loads(store.read_text())
if endpoint.startswith("pulls?"):
    query = parse_qs(endpoint.split("?")[1])
    branch = query["head"][0].split(":")[1]
    result = [p for p in prs if p["head"]["ref"] == branch and p["state"] == query["state"][0]]
    if env.get("RACE"):
        # Insert a competing ref after the last pre-push read took its snapshot.
        counter = Path("queries")
        count = int(counter.read_text()) + 1 if counter.exists() else 1
        counter.write_text(str(count))
        if count == 2:
            git("push", "origin", env["GITHUB_SHA"] + ":refs/heads/" + branch)
elif endpoint == "pulls":
    fields = dict(arg.split("=", 1) for arg in sys.argv[3:] if "=" in arg)
    branch = fields["head"]
    if branch.endswith("-manual") and env.get("FAIL_MANUAL"):
        sys.exit(1)
    if branch == "update/pinned-packages" and env.get("FAIL_PROTECTED"):
        sys.exit(1)
    head = git("ls-remote", "origin", "refs/heads/" + branch).split()[0]
    number = len(prs) + 1
    repo = {"full_name": env["GH_REPO"]}
    prs.append({"number": number, "state": "open", "auto_merge": None, "draft": fields["draft"] == "true",
                "commits": 1, "user": {"login": "other" if env.get("WRONG_APP") else env["BOT"], "type": "Bot"},
                "base": {"repo":repo, "ref":fields["base"]}, "head":{"repo":repo, "ref":branch, "sha":head},
                "body":fields["body"]})
    store.write_text(json.dumps(prs))
    print(number + 1 if env.get("WRONG_NUMBER") else number)
    sys.exit(1 if env.get("LOST_CREATE") else 0)
elif endpoint.startswith("pulls/"):
    result = prs[int(endpoint.split("/")[1]) - 1]
elif endpoint.startswith("commits/"):
    sha = endpoint.split("/")[1]
    result = {"sha":sha, "parents":[{"sha":git("rev-parse", sha + "^")}],
              "commit":{"message":git("show", "-s", "--format=%B", sha)}}
else:
    assert endpoint.endswith("/labels")
    result = []
print(json.dumps(result))
'''


class Fixture(unittest.TestCase):
    def test_arming_needs_rollout_and_a_schedule_or_explicit_request(self):
        # Runs update.yml's own decision, so a manual dispatch stays a draft by default (#1989 step 3).
        workflow = Path(os.environ["UPDATE_WORKFLOW"]).read_text()
        block = re.search(r'^ *if \[\[ "\$AUTO_MERGE_ROLLOUT" == true \]\] &&\n.*?^ *fi$', workflow, re.M | re.S)
        self.assertIsNotNone(block, "update.yml's arming decision was not found")
        cases = [
            ("true", "schedule", "false", True),
            ("true", "workflow_dispatch", "true", True),
            ("true", "workflow_dispatch", "false", False),
            ("false", "schedule", "true", False),
            ("", "schedule", "true", False),
        ]
        for rollout, event, arm, eligible in cases:
            with self.subTest(rollout=rollout, event=event, arm=arm), tempfile.NamedTemporaryFile("r") as output:
                env = {"PATH": os.environ["PATH"], "AUTO_MERGE_ROLLOUT": rollout, "GITHUB_EVENT_NAME": event, "ARM_AUTO_MERGE": arm,
                       "GITHUB_OUTPUT": output.name, "GITHUB_STEP_SUMMARY": os.devnull}
                subprocess.run(["bash", "-euc", block.group(0)], env=env, check=True)
                self.assertEqual("eligible=true" in output.read(), eligible)

    def test_publish_reads_the_attempt_bump_ran_in(self):
        # "Re-run failed jobs" keeps bump's artifact and outputs from an earlier attempt;
        # a name or check keyed on publish's own run_attempt never finds it (#2011).
        workflow = Path(os.environ["UPDATE_WORKFLOW"]).read_text()
        publish = workflow[workflow.index("\n  publish:\n"):workflow.index("\n  launch:\n")]
        self.assertNotIn("github.run_attempt", publish)
        self.assertNotIn('--arg attempt "$GITHUB_RUN_ATTEMPT"', publish)
        self.assertIn("artifact-ids: ${{ needs.bump.outputs.artifact }}", publish)
        self.assertIn("merge-multiple: true", publish)
        self.assertIn("BUMP_ATTEMPT: ${{ needs.bump.outputs.attempt }}", publish)
        self.assertIn('--arg attempt "$BUMP_ATTEMPT"', publish)
        bump = workflow[workflow.index("\n  bump:\n"):workflow.index("\n  publish:\n")]
        self.assertIn("attempt: ${{ github.run_attempt }}", bump)

    def test_cached_gui_verdict_comes_from_output(self):
        workflow = Path(os.environ["UPDATE_WORKFLOW"]).read_text()
        vm_test = Path(os.environ["UPDATE_VM_TEST"]).read_text()
        self.assertIn('"verdicts.json").write_text(json.dumps(verdicts))', vm_test)
        self.assertIn("--print-out-paths", workflow)
        self.assertFalse('grep -Fq "launch-verdict' in workflow)
        match = re.search(r'gui_result=\$\(jq -er --arg n "\$name" \'([^\']+)\' "\$vm_out/verdicts.json"\)', workflow)
        self.assertIsNotNone(match)
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / "verdicts.json"
            output.write_text('{"omacut": "PASS"}')
            (Path(temp) / "gui.log").write_text("")
            self.assertEqual(subprocess.check_output(
                ["jq", "-r", "--arg", "n", "omacut", match.group(1), str(output)], text=True).strip(), "PASS")
            self.assertEqual(subprocess.check_output(
                ["jq", "-r", "--arg", "n", "missing", match.group(1), str(output)], text=True).strip(), "MISSING")

    def test_accept_qt_and_arch_map(self):
        self.assertEqual(launch.scope(changed("pkgs/apps/omacut.nix", QT, QT.replace(b"0.1.0", b"0.2.0"))), ["pkgs/apps/omacut.nix"])
        self.assertEqual(launch.scope(changed("pkgs/apps/hey-cli.nix", HEY, HEY.replace(b"a" * 64, b"c" * 64))), ["pkgs/apps/hey-cli.nix"])

    def test_split_git_trees(self):
        script = Path(source).resolve()
        with tempfile.TemporaryDirectory() as tmp:
            repo = Path(tmp)
            env = {"PATH": os.environ["PATH"], "GIT_CONFIG_NOSYSTEM": "1", "GIT_CONFIG_GLOBAL": os.devnull}

            def git(*args):
                return subprocess.check_output(["git", *args], cwd=repo, env=env).decode().strip()

            def split(base, head):
                return subprocess.run([sys.executable, script, "split", "--base", base, "--head", head],
                                      cwd=repo, env=env, text=True, capture_output=True)

            git("init", "-q")
            catalog = repo / "data/update-launch.json"
            catalog.parent.mkdir()
            probes = {"once": {"kind": "cli"}, "omacut": {"kind": "gui"},
                      "cards": {"kind": "manual", "reason": "game startup"}}
            catalog.write_text(json.dumps(probes))
            apps = repo / "pkgs/apps"
            apps.mkdir(parents=True)
            for app in probes:
                (apps / f"{app}.nix").write_bytes(QT)
            git("add", ".")
            base = git("write-tree")
            # Leave a conflicting unstaged catalog so only the base classifies correctly.
            catalog.write_text("{}")

            def bumped(*names):
                git("read-tree", base)
                for name in names:
                    path = apps / f"{name}.nix"
                    path.write_bytes(QT.replace(b"0.1.0", b"0.2.0"))
                    git("add", str(path))
                return git("write-tree")

            protected = bumped("once", "omacut")
            manual = bumped("cards")
            mixed = bumped(*probes)
            for head, expected_protected, expected_manual in (
                    (protected, protected, None), (manual, None, manual), (mixed, protected, manual)):
                with self.subTest(head=head):
                    outcome = split(base, head)
                    self.assertEqual(outcome.returncode, 0, outcome.stderr)
                    self.assertEqual(json.loads(outcome.stdout), {
                        "protected_tree": expected_protected, "manual_tree": expected_manual,
                        "manual_reasons": {"pkgs/apps/cards.nix": "game startup"} if expected_manual else {}})
                    self.assertEqual(git("write-tree"), mixed)

            def rejected(base, head, message):
                outcome = split(base, head)
                self.assertEqual(outcome.returncode, 1)
                self.assertEqual(outcome.stdout, "")
                self.assertIn(message, outcome.stderr)

            rejected(base, base, "empty PR diff")
            git("update-index", "--chmod=+x", "pkgs/apps/cards.nix")
            rejected(base, git("write-tree"), "mode changed")
            git("read-tree", mixed)
            git("add", str(catalog))
            rejected(base, git("write-tree"), "outside approved regular app files")
            for entry, message in ((None, "no launch probe mapping"), ({}, "kind"),
                                   ({"kind": "invalid"}, "unknown probe kind")):
                with self.subTest(entry=entry):
                    git("read-tree", base)
                    mapping = probes.copy()
                    if entry is None:
                        del mapping["cards"]
                    else:
                        mapping["cards"] = entry
                    catalog.write_text(json.dumps(mapping))
                    git("add", str(catalog))
                    bad_base = git("write-tree")
                    git("add", str(apps))
                    rejected(bad_base, git("write-tree"), message)

    def test_refuse_scope(self):
        good = ("100644", "100644", QT, QT.replace(b"0.1.0", b"0.2.0"))
        cases = [
            {},
            {"pkgs/apps/omacut.nix": good, "README.md": good},
            changed("pkgs/apps/omacut.nix", QT, QT.replace(b"safe", b"unsafe").replace(b"0.1.0", b"0.2.0")),
            changed("pkgs/apps/omacut.nix", QT, QT.replace(b"example.test", b"evil.test").replace(b"0.1.0", b"0.2.0")),
            changed("pkgs/apps/omacut.nix", QT, QT.replace(b"0.1.0", b"0.2.0"), after="100755"),
            changed("pkgs/apps/omacut.nix", QT, b""),
            changed("pkgs/apps/omacut.nix", QT, b"\xff"),
        ]
        for case in cases:
            with self.subTest(case=case), self.assertRaises(ValueError):
                launch.scope(case)
        with self.assertRaisesRegex(ValueError, "no launch probe mapping"):
            launch.scope(changed("pkgs/apps/unknown.nix", QT, QT.replace(b"0.1.0", b"0.2.0")), {"omacut": {}})

    def test_refuse_incomplete_evidence(self):
        apps = ["pkgs/apps/omacut.nix"]
        base = {"sha": "head", "updater": "clean", "build": "clean", "results": {apps[0]: "PASS"}}
        self.assertTrue(launch.eligible(base, "head", apps))
        for change in (
            {"sha": "stale"}, {"updater": "partial"}, {"build": "partial"},
            {"results": {}}, {"results": {apps[0]: "MANUAL"}},
        ):
            with self.subTest(change=change):
                self.assertFalse(launch.eligible(base | change, "head", apps))
        self.assertFalse(launch.eligible(base, "head", apps + ["pkgs/apps/unknown.nix"]))
        publication = {"base": "base", "pr": "17", "run": "40", "attempt": "2"}
        self.assertTrue(launch.eligible(base | publication, "head", apps, publication))
        for key in publication:
            with self.subTest(key=key):
                self.assertFalse(launch.eligible(base | publication | {key: "stale"}, "head", apps, publication))

    def test_combine_classic_and_ruleset_checks(self):
        classic = {"url": "example", "required_status_checks": {
            "contexts": ["omarchy", "install"],
            "checks": [{"context": "omarchy", "app_id": 41}, {"context": "install", "app_id": -1}],
        }}
        rules = [{"type": "required_status_checks", "parameters": {"required_status_checks": [
            {"context": "box", "integration_id": 42}, {"context": "omarchy"},
        ]}}]
        self.assertEqual(launch.required_checks(classic, rules), {"omarchy": 41, "install": None, "box": 42})
        for policy, active in (({}, rules), (classic, []), ({"url": "example"}, []),
                               (classic, rules + [{"type": "workflows"}])):
            with self.subTest(policy=policy, active=active), self.assertRaises(ValueError):
                launch.required_checks(policy, active)
        classic["required_status_checks"]["checks"].pop()
        with self.assertRaisesRegex(ValueError, "producer records disagree"):
            launch.required_checks(classic, rules)

    def test_each_required_check_has_started_on_this_head(self):
        required = {"omarchy": 41, "box": 42, "install": None}
        common = {"head_sha": "head", "status": "in_progress"}
        omarchy = common | {"id": 1, "name": "omarchy", "app": {"id": 41}}
        box = common | {"id": 2, "name": "box", "app": {"id": 42}}
        statuses = [{"sha": "head", "statuses": [{"context": "install"}, {"context": "box"}]}]
        pages = [{"check_runs": [run], "total_count": 2} for run in (omarchy, box)]
        launch.verify_started(required, pages, "head", statuses)
        for runs in ([box], [omarchy], [omarchy, box | {"app": {"id": 40}}],
                     [omarchy, box | {"head_sha": "stale"}], [omarchy, box | {"status": "queued"}]):
            with self.subTest(runs=runs), self.assertRaises(ValueError):
                launch.verify_started(required, [{"check_runs": runs, "total_count": len(runs)}], "head", statuses)
        for conclusion in ("neutral", "skipped"):
            runs = [omarchy, box | {"status": "completed", "conclusion": conclusion}]
            with self.subTest(conclusion=conclusion), self.assertRaisesRegex(ValueError, "have not started"):
                launch.verify_started(required, [{"check_runs": runs, "total_count": len(runs)}], "head", statuses)
        with self.assertRaisesRegex(ValueError, "pagination"):
            launch.verify_started({"omarchy": 41}, pages[:1], "head", [])
        with self.assertRaisesRegex(ValueError, "stale commit"):
            launch.verify_started(required, pages, "head", [statuses[0] | {"sha": "stale"}])

    def test_check_wait_distinguishes_pending_from_invalid_data(self):
        head = "a" * 40
        run = {"id": 2, "name": "box", "app": {"id": 42}, "head_sha": head, "status": "in_progress"}
        env = {"GH_REPO": "owner/repo", "REQUIRED_CHECKS": json.dumps({"box": 42})}
        argv = ["update-launch.py", "started", "--head", head]
        cases = [([], launch.NOT_ELIGIBLE), ([run], 0), ([run | {"head_sha": "stale"}], 1)]
        for runs, expected in cases:
            pages = [{"total_count": len(runs), "check_runs": runs}]
            with self.subTest(runs=runs), patch.dict(os.environ, env), patch.object(sys, "argv", argv):
                with patch.object(launch, "api", return_value=pages):
                    self.assertEqual(launch.main(), expected)

    def test_writer_rules_match_the_verified_revision_and_exact_branch(self):
        repo = "owner/repo"
        live = {"id": 12, "updated_at": "2026-11-28T12:00:00Z", "source_type": "Repository",
                "source": repo, "target": "branch", "enforcement": "active",
                "conditions": {"ref_name": {"include": ["refs/heads/update/pinned-packages"], "exclude": []}},
                "rules": [{"type": name} for name in ("creation", "update", "deletion")]}
        effective = [rule | {"ruleset_id": 12, "ruleset_source_type": "Repository", "ruleset_source": repo}
                     for rule in live["rules"]]
        record = deepcopy(live) | {"app_id": 43}
        record["rules"].reverse()
        launch.verify_writer(record, live, effective, repo, 43)
        for actual, active in (
            (live | {"updated_at": "2026-11-28T12:00:01Z"}, effective),
            (live | {"bypass_actors": []}, effective),
            (live, effective[:-1]),
            (live, []),
        ):
            with self.subTest(actual=actual, active=active), self.assertRaises(ValueError):
                launch.verify_writer(record, actual, active, repo, 43)
        for change in (
            {"enforcement": "evaluate"},
            {"conditions": {"ref_name": {"include": ["refs/heads/update/*"], "exclude": []}}},
            {"rules": live["rules"][:-1]},
            {"rules": [live["rules"][0], live["rules"][1] | {"parameters": {"update_allows_fetch_and_merge": True}},
                       live["rules"][2]]},
        ):
            actual = live | change
            with self.subTest(change=change), self.assertRaises(ValueError):
                launch.verify_writer(actual | {"app_id": 43}, actual, effective, repo, 43)

    def test_candidate_identity_and_ownership(self):
        repo, bot, head, base, run, attempt = "owner/repo", "updater[bot]", "head", "base", "40", "2"
        pr = {"state": "open", "draft": True, "auto_merge": None, "commits": 1,
              "user": {"login": bot, "type": "Bot"},
              "base": {"ref": "main", "repo": {"full_name": repo}},
              "head": {"ref": "update/pinned-packages", "repo": {"full_name": repo}, "sha": head}}
        message = "Bump pinned packages\n\nGenerated by .github/workflows/update.yml.\n\nUpdater run: 40/2"
        commit = {"sha": head, "parents": [{"sha": base}], "commit": {"message": message}}
        args = (repo, bot, head, base, run, attempt)
        launch.verify_candidate(pr, commit, *args)
        for change in ({"head": pr["head"] | {"sha": "stale"}},
                       {"head": pr["head"] | {"repo": {"full_name": "fork/repo"}}},
                       {"base": pr["base"] | {"repo": {"full_name": "other/repo"}}},
                       {"user": {"login": "other[bot]", "type": "Bot"}}, {"draft": False},
                       {"auto_merge": {}}, {"commits": 2}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                launch.verify_candidate(pr | change, commit, *args)
        for change in ({"parents": [{"sha": "different"}]}, {"commit": {"message": message.replace("40/2", "40/1")}}):
            with self.subTest(change=change), self.assertRaises(ValueError):
                launch.verify_candidate(pr, commit | change, *args)

    def test_not_eligible_is_a_draft_not_a_failure(self):
        # A manual-only app leaves the PR in draft; the workflow must not go red for it.
        apps = ["pkgs/apps/omarchy-local-ai.nix"]
        verdict = {"sha": "head", "updater": "clean", "build": "clean",
                   "base": "b", "pr": "17", "run": "40", "attempt": "2", "results": {apps[0]: "MANUAL"}}
        with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as handle:
            json.dump(verdict, handle)
        original_scope, original_argv = launch.scope_git, sys.argv
        launch.scope_git = lambda base, head: apps
        sys.argv = ["update-launch.py", "eligible", "--base", "b", "--head", "head", "--verdict", handle.name]
        try:
            with patch.dict(os.environ, {"PR": "17", "GITHUB_RUN_ID": "40", "GITHUB_RUN_ATTEMPT": "2"}):
                self.assertEqual(launch.main(), launch.NOT_ELIGIBLE)
            self.assertNotEqual(launch.NOT_ELIGIBLE, 1)
        finally:
            launch.scope_git, sys.argv = original_scope, original_argv
            os.unlink(handle.name)

    def test_window_must_be_new_owned_and_stable(self):
        old = [{"address": "0x1", "class": "omacut", "pid": 10}]
        new = {"address": "0x2", "class": "omacut", "pid": 20}
        self.assertFalse(launch.observed(old, old, old, "omacut", {10}))
        self.assertFalse(launch.observed(old, [new], [], "omacut", {20}))
        self.assertFalse(launch.observed(old, [new], [new], "omacut", set()))
        self.assertTrue(launch.observed(old, [new], [new], "omacut", {20}))

    def test_readiness_recovers_and_returns_empty_list(self):
        clock = ReadinessClock()
        output = StringIO()
        long_line = "IPC unavailable " + "x" * 500
        replies = iter([(6, long_line + "\nsecond line"), (124, ""), (0, "["), (0, "{}"), (0, "[]")])
        calls = []

        def query(limit):
            calls.append(limit)
            return next(replies)

        with patch.object(launch, "time", clock), redirect_stdout(output):
            self.assertEqual(launch.wait_for_clients(query), [])
        self.assertEqual(calls, [5] * 5)
        self.assertEqual(clock.sleeps, [1] * 4)
        log = output.getvalue()
        self.assertIn("exit 6: IPC unavailable", log)
        self.assertNotIn(long_line, log)
        self.assertNotIn("second line", log)
        self.assertIn("exit 124 (request timed out)", log)
        self.assertIn("invalid JSON", log)
        self.assertIn("expected JSON list, got dict", log)
        self.assertIn("ready after 5 attempt", log)

    def test_readiness_returns_the_first_baseline_intact(self):
        clock = ReadinessClock()
        baseline = [{"address": "0x1", "class": "omacut", "pid": 10}]
        replies = iter([(0, json.dumps(baseline))])
        with patch.object(launch, "time", clock), redirect_stdout(StringIO()):
            result = launch.wait_for_clients(lambda _: next(replies))
        self.assertEqual(result, baseline)
        self.assertEqual(clock.sleeps, [])
        self.assertFalse(launch.observed(result, baseline, baseline, "omacut", {10}))

    def test_readiness_expires_with_the_last_error(self):
        for short_requests, last_query, last_sleep in (((0.5,), 0.5, 1), ((2.5, 3), 5, 0.5)):
            with self.subTest(short_requests=short_requests):
                clock = ReadinessClock()
                deadline = clock.now + 90
                calls = []
                unused_time = iter(short_requests)

                def query(limit):
                    self.assertGreater(limit, 0)
                    self.assertLessEqual(limit, min(5, deadline - clock.now))
                    clock.now += limit - next(unused_time, 0)
                    calls.append(limit)
                    return 6, f"IPC unavailable on request {len(calls)}"

                with patch.object(launch, "time", clock), redirect_stdout(StringIO()):
                    with self.assertRaisesRegex(
                        AssertionError, r"Hyprland readiness.*hyprctl clients -j.*90.*exit 6: IPC unavailable"
                    ) as error:
                        launch.wait_for_clients(query)
                self.assertEqual(clock.now, deadline)
                self.assertTrue(str(error.exception).endswith(f"IPC unavailable on request {len(calls)}"))
                self.assertEqual(calls[-1], last_query)
                self.assertTrue(all(0 < pause <= 1 for pause in clock.sleeps))
                self.assertEqual(clock.sleeps[-1], last_sleep)

    def test_readiness_rejects_a_late_valid_list(self):
        clock = ReadinessClock()

        def query(_):
            clock.now += 91
            return 0, "[]"

        with patch.object(launch, "time", clock), redirect_stdout(StringIO()):
            with self.assertRaisesRegex(AssertionError, "request timed out"):
                launch.wait_for_clients(query)
        self.assertEqual(clock.sleeps, [])


if __name__ == "__main__":
    unittest.main()
