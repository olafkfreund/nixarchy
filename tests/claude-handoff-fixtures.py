import importlib.util
import os
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("handoff", os.environ["HANDOFF_SCRIPT"])
handoff = importlib.util.module_from_spec(spec)
spec.loader.exec_module(handoff)


def job(name, conclusion, step="Check formatting"):
    return {"name": name, "conclusion": conclusion,
            "steps": [{"name": step, "conclusion": conclusion}]}


def pull(sha="deadbeef", draft=False):
    return {"number": 19, "draft": draft,
            "head": {"repo": {"full_name": "o/r"}, "ref": "update/x", "sha": sha}}


class HandoffFixtures(unittest.TestCase):
    def test_lint_commands_use_pinned_nixpkgs(self):
        self.assertEqual(handoff.command("statix"),
                         ["nix", "run", "--inputs-from", ".", "nixpkgs#statix", "--", "check", "."])
        self.assertEqual(handoff.command("deadnix"),
                         ["nix", "run", "--inputs-from", ".", "nixpkgs#deadnix", "--", "--fail", "."])

    def test_draft_and_stale_sha(self):
        for candidate in (pull(draft=True), pull(sha="old")):
            with self.subTest(candidate=candidate), patch.object(handoff, "gh", return_value=[candidate]):
                with self.assertRaises(ValueError):
                    handoff.pr_state("o/r", "update/x", "deadbeef")

    def test_cancelled_and_vm_refused(self):
        for jobs in ([job("system", "failure"), job("system-build", "cancelled")],
                     [job("system-session", "failure", "Drive a session and the app-selection loop")]):
            with self.subTest(jobs=jobs), self.assertRaises(ValueError):
                handoff.check_name(jobs)

    def test_deduplication(self):
        replies = [[pull()], {"jobs": [job("lint", "failure")]}, {"login": "bump"},
                   [[{"user": {"login": "bump"},
                      "body": "<!-- claude-handoff sha=deadbeef -->"}]]]
        with tempfile.TemporaryDirectory() as temp:
            output = Path(temp) / "output"
            env = {"REPO": "o/r", "BRANCH": "update/x", "SHA": "deadbeef",
                   "RUN_ID": "1", "GITHUB_OUTPUT": str(output)}
            with patch.dict(os.environ, env), patch.object(handoff, "gh", side_effect=replies):
                with self.assertRaisesRegex(ValueError, "already handed off"):
                    handoff.gate()
            self.assertFalse(output.exists())

    def test_two_attempt_cap(self):
        comments = [[{"user": {"login": "bump"},
                     "body": f"<!-- claude-handoff sha=old{i} -->"} for i in range(2)]]
        replies = [[pull()], {"jobs": [job("lint", "failure")]}, {"login": "bump"}, comments]
        with tempfile.TemporaryDirectory() as temp:
            env = {"REPO": "o/r", "BRANCH": "update/x", "SHA": "deadbeef",
                   "RUN_ID": "1", "GITHUB_OUTPUT": str(Path(temp) / "output")}
            with patch.dict(os.environ, env), patch.object(handoff, "gh", side_effect=replies):
                with self.assertRaisesRegex(ValueError, "two handoffs"):
                    handoff.gate()

    def test_unreadable_auto_merge_refused(self):
        with patch.dict(os.environ, {"REPO": "o/r", "BRANCH": "update/nixpkgs-1",
                                     "SHA": "deadbeef", "PR": "19"}), \
             patch.object(handoff, "pr_state", return_value=pull()), \
             patch.object(handoff, "gh", return_value={}):
            with self.assertRaisesRegex(ValueError, "auto-merge"):
                handoff.publish()

    def test_pinned_packages_disables_auto_merge_before_publish(self):
        with tempfile.TemporaryDirectory() as temp:
            previous = os.getcwd()
            try:
                os.chdir(temp)
                Path("verified-files.json").write_text('{"files": []}')
                with patch.dict(os.environ, {"REPO": "o/r", "BRANCH": "update/pinned-packages",
                                             "SHA": "deadbeef", "PR": "19"}), \
                     patch.object(handoff, "pr_state", return_value=pull()), \
                     patch.object(handoff, "gh", side_effect=[{"auto_merge": {"enabled_at": "now"}},
                                                             {"data": {"createCommitOnBranch": {"commit": {"oid": "new"}}}}]), \
                     patch.object(handoff.subprocess, "run") as run:
                    handoff.publish()
                    run.assert_called_once_with(
                        ["gh", "pr", "merge", "19", "--repo", "o/r", "--disable-auto"], check=True)
            finally:
                os.chdir(previous)


    # #2301: a gate refusal is green with no outputs; every other failure stays red.
    def run_main(self, mode="gate", **patches):
        with tempfile.TemporaryDirectory() as temp:
            output, summary = Path(temp) / "output", Path(temp) / "summary"
            env = {"REPO": "o/r", "BRANCH": "update/x", "SHA": "deadbeef", "RUN_ID": "1",
                   "GITHUB_OUTPUT": str(output), "GITHUB_STEP_SUMMARY": str(summary)}
            with patch.dict(os.environ, env), patch.multiple(handoff, **patches):
                code = handoff.main(["claude-handoff.py", mode])
            return (code, summary.read_text() if summary.exists() else "", output.exists())

    def test_gate_refusal_is_green(self):
        code, summary, wrote = self.run_main(gh=lambda *a, **k: [pull(draft=True)])
        self.assertEqual(code, 0)
        self.assertIn("need exactly one non-draft PR", summary)
        self.assertFalse(wrote)

    def test_malformed_reply_is_red(self):
        stub = lambda *a, **k: handoff.json.loads("not json")  # noqa: E731
        self.assertNotEqual(self.run_main(gh=stub)[0], 0)

    def test_called_process_error_is_red(self):
        def stub(*a, **k):
            raise handoff.subprocess.CalledProcessError(1, ["gh"])
        self.assertNotEqual(self.run_main(gh=stub)[0], 0)

    def test_publish_refusal_is_red(self):
        def stub():
            raise handoff.Refusal("need exactly one non-draft PR at the failed SHA")
        self.assertNotEqual(self.run_main("publish", publish=stub)[0], 0)

    def test_validate_error_is_red(self):
        def stub():
            raise ValueError("patch touches a CI gate")
        self.assertNotEqual(self.run_main("validate", validate=stub)[0], 0)

    def test_own_inputs_disables_auto_merge_before_publish(self):
        with tempfile.TemporaryDirectory() as temp:
            previous = os.getcwd()
            try:
                os.chdir(temp)
                Path("verified-files.json").write_text('{"files": []}')
                calls = []
                replies = iter([{"auto_merge": {"enabled_at": "now"}},
                                {"data": {"createCommitOnBranch": {"commit": {"oid": "new"}}}}])

                def gh(*args, **kwargs):
                    calls.append("graphql" if "graphql" in args else "details")
                    return next(replies)
                with patch.dict(os.environ, {"REPO": "o/r", "BRANCH": "update/own-inputs",
                                             "SHA": "deadbeef", "PR": "19"}), \
                     patch.object(handoff, "pr_state", return_value=pull()), \
                     patch.object(handoff, "gh", side_effect=gh), \
                     patch.object(handoff.subprocess, "run",
                                  side_effect=lambda *a, **k: calls.append("disable")) as run:
                    handoff.publish()
                    run.assert_called_once_with(
                        ["gh", "pr", "merge", "19", "--repo", "o/r", "--disable-auto"], check=True)
                self.assertEqual(calls, ["details", "disable", "graphql"])
            finally:
                os.chdir(previous)


if __name__ == "__main__":
    unittest.main()
