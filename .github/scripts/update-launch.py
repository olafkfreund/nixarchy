#!/usr/bin/env python3
"""Fail-closed candidate, launch verdict and policy checks for update.yml."""

import argparse
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time
from urllib.parse import quote


APP = re.compile(r"pkgs/apps/[a-z0-9-]+\.nix\Z")
PIN = re.compile(r'^(\s*)(version|hash|sha256|cargoHash|npmDepsHash|vendorHash) = "([^"]+)";(\s*)$')
ARCH = re.compile(r'^(\s*)"(x86_64-linux|aarch64-linux)" = "([^"]+)";(\s*)$')
VERSION = re.compile(r"[0-9][A-Za-z0-9.+_-]*\Z")
HASH = re.compile(r"(?:sha256-[A-Za-z0-9+/]{43}=|[a-fA-F0-9]{64}|[a-z0-9]{52})\Z")
SHA = re.compile(r"[0-9a-f]{40}\Z")
BRANCH = "update/pinned-packages"
WRITER_RULES = {"creation", "update", "deletion"}


class ChecksPending(ValueError):
    pass


def git(*args, env=None):
    return subprocess.check_output(["git", *args], env=env)


def normalized(data, path):
    try:
        lines = data.decode("utf-8").splitlines(keepends=True)
    except UnicodeDecodeError as exc:
        raise ValueError(f"{path}: unreadable text") from exc
    result = []
    pins = []
    in_hashes = False
    in_updater = False
    for line in lines:
        body = line.removesuffix("\n")
        if re.match(r"^\s*passthru\.updateScript =", body):
            in_updater = True
        if re.match(r"^\s*hashes = \{$", body):
            in_hashes = True
        elif in_hashes and re.match(r"^\s*\};$", body):
            in_hashes = False
        match = PIN.fullmatch(body) if not in_updater else None
        arch = ARCH.fullmatch(body) if not in_updater and in_hashes and path in ("pkgs/apps/hey-cli.nix", "pkgs/apps/once.nix") else None
        if match or arch:
            key, value = (match.group(2), match.group(3)) if match else (arch.group(2), arch.group(3))
            valid = VERSION if key == "version" else HASH
            if not valid.fullmatch(value):
                raise ValueError(f"{path}: invalid {key} literal")
            pins.append((key, value))
            start, end = (match or arch).span(3)
            body = body[:start] + "<pin>" + body[end:]
        result.append(body + ("\n" if line.endswith("\n") else ""))
    return "".join(result), pins


def scope(changes, probes=None):
    """changes: path -> (old mode, new mode, old bytes, new bytes)."""
    if not changes:
        raise ValueError("empty PR diff")
    for path, (old_mode, new_mode, old, new) in changes.items():
        if not APP.fullmatch(path) or old_mode != "100644" or new_mode != "100644":
            raise ValueError(f"{path}: outside approved regular app files or mode changed")
        if probes is not None and path.removeprefix("pkgs/apps/").removesuffix(".nix") not in probes:
            raise ValueError(f"{path}: no launch probe mapping")
        before, old_pins = normalized(old, path)
        after, new_pins = normalized(new, path)
        if before != after or [p[0] for p in old_pins] != [p[0] for p in new_pins]:
            raise ValueError(f"{path}: content outside version and hash literals changed")
        if old_pins == new_pins:
            raise ValueError(f"{path}: no pin changed")
    return sorted(changes)


def tree_entry(rev, path):
    line = git("ls-tree", rev, "--", path).decode().strip()
    if not line:
        return "", b""
    mode, kind, _, listed = re.split(r"[ \t]", line, maxsplit=3)
    if kind != "blob" or listed != path:
        return "", b""
    return mode, git("show", f"{rev}:{path}")


def tree_changes(base, head):
    paths = git("diff", "--no-renames", "--ignore-submodules=none", "--name-only", "-z", base, head).decode().split("\0")[:-1]
    changes = {}
    for path in paths:
        old_mode, old = tree_entry(base, path)
        new_mode, new = tree_entry(head, path)
        changes[path] = old_mode, new_mode, old, new
    return changes


def scope_git(base, head, *, split=False):
    changes = tree_changes(base, head)
    probes = json.loads(git("show", f"{base}:data/update-launch.json"))
    paths = scope(changes, probes)
    if not split:
        return paths

    protected = []
    manual = {}
    for path in paths:
        probe = probes[Path(path).stem]
        kind = probe["kind"]
        if kind in ("cli", "gui"):
            protected.append(path)
        elif kind == "manual":
            reason = probe["reason"]
            if not isinstance(reason, str) or not reason.strip():
                raise ValueError(f"{path}: empty manual probe reason")
            manual[path] = reason
        else:
            raise ValueError(f"{path}: unknown probe kind {kind!r}")

    if set(protected) & manual.keys() or set(protected) | manual.keys() != changes.keys():
        raise ValueError("probe subsets do not partition the validated diff")
    result = {"manual_reasons": manual}
    for name, subset in (("protected_tree", protected), ("manual_tree", manual)):
        result[name] = None
        if subset:
            with tempfile.TemporaryDirectory() as tmp:
                env = os.environ | {"GIT_INDEX_FILE": str(Path(tmp) / "index")}
                git("read-tree", base, env=env)
                git("restore", "--source", head, "--staged", "--", *subset, env=env)
                tree = git("write-tree", env=env).decode().strip()
            if tree_changes(base, tree) != {path: changes[path] for path in subset}:
                raise ValueError(f"{name}: generated tree differs from validated subset")
            result[name] = tree
    return result


def observed(before, opened, settled, expected, alive):
    old = {client.get("address") for client in before}
    for client in opened:
        address = client.get("address")
        if (address not in old and client.get("class", "").lower() == expected.lower()
                and isinstance(client.get("pid"), int) and client["pid"] > 0
                and any(now.get("address") == address and now.get("pid") == client["pid"]
                        for now in settled) and client["pid"] in alive):
            return True
    return False


def wait_for_clients(query):
    """Query Hyprland with a time limit in seconds and return the first usable client list."""
    budget = 90
    deadline = time.monotonic() + budget
    attempts = 0
    last_failure = "no request completed"
    while (remaining := deadline - time.monotonic()) > 0:
        attempts += 1
        status, output = query(min(5, remaining))
        received_in_time = time.monotonic() < deadline
        if status:
            first_line = next(iter(output[:200].splitlines()), "")
            timeout = " (request timed out)" if status == 124 else ""
            last_failure = f"exit {status}{timeout}: {first_line}"
        else:
            try:
                clients = json.loads(output)
            except (ValueError, RecursionError) as exc:
                last_failure = f"invalid JSON: {str(exc)[:200]}"
            else:
                if not isinstance(clients, list):
                    last_failure = f"expected JSON list, got {type(clients).__name__}"
                elif received_in_time:
                    print(f"Hyprland readiness: ready after {attempts} attempt(s)", flush=True)
                    return clients
                else:
                    last_failure = "request timed out (reply arrived at or after the deadline)"
        print(f"Hyprland readiness attempt {attempts}: {last_failure}", flush=True)
        remaining = deadline - time.monotonic()
        if remaining > 0:
            time.sleep(min(1, remaining))
    raise AssertionError(
        f"Hyprland readiness: hyprctl clients -j exhausted its {budget}-second budget. "
        f"Last failure: {last_failure}"
    )


def eligible(verdict, sha, apps, publication=None):
    if not isinstance(verdict, dict) or verdict.get("sha") != sha or verdict.get("updater") != "clean" or verdict.get("build") != "clean":
        return False
    if publication is not None and any(verdict.get(key) != value for key, value in publication.items()):
        return False
    results = verdict.get("results")
    return bool(apps) and isinstance(results, dict) and set(results) == set(apps) and all(
        results[app] == "PASS" for app in apps
    )


def api(repo, endpoint, *, pages=False):
    flags = ["--paginate", "--slurp"] if pages else []
    return json.loads(subprocess.check_output(["gh", "api", *flags, f"repos/{repo}/{endpoint}"]))


def publication_marker(branch, run):
    title = "Bump pinned packages" if branch == BRANCH else "Bump pinned packages (manual review)"
    return f"{title}\n\nGenerated by .github/workflows/update.yml.\n\nUpdater run: {run}/"


def verify_candidate(pr, commit, repo, bot, head, base, run, attempt, *, branch=BRANCH):
    if (pr["state"] != "open" or pr["draft"] is not True or pr["auto_merge"] is not None
            or pr["base"]["repo"]["full_name"] != repo or pr["base"]["ref"] != "main"
            or pr["head"]["repo"]["full_name"] != repo or pr["head"]["ref"] != branch
            or pr["head"]["sha"] != head or pr["user"]["login"] != bot
            or pr["user"]["type"] != "Bot" or pr["commits"] != 1):
        raise ValueError("PR identity, state or head changed")
    if (commit["sha"] != head or [parent["sha"] for parent in commit["parents"]] != [base]
            or commit["commit"]["message"].strip() != publication_marker(branch, run) + attempt):
        raise ValueError("candidate does not match the exact workflow base and run marker")


def publish():
    env = os.environ
    repo, bot, base = env["GH_REPO"], env["BOT"], env["GITHUB_SHA"]
    run, current = env["GITHUB_RUN_ID"], env["GITHUB_RUN_ATTEMPT"]
    artifact, producer = env["ARTIFACT_ID"], env["BUMP_ATTEMPT"]
    temp = Path(env["RUNNER_TEMP"])
    subsets = json.loads((temp / "subsets.json").read_text())
    outcome = json.loads((temp / "update-candidate/outcome.json").read_text())
    bot_id = subprocess.check_output(["gh", "api", f"users/{bot}", "--jq", ".id"], text=True,
                                     env=env | {"GH_TOKEN": env["READ_TOKEN"]}).strip()
    if not all(re.fullmatch(r"[1-9][0-9]*", n) for n in (run, current, artifact, producer, bot_id)) or int(producer) > int(current):
        raise ValueError("invalid publication identity")
    email = f"{bot_id}+{bot}@users.noreply.github.com"
    # Keep the protected message contract. The committer binds even an orphan to its artifact.
    committer = f"{bot} (artifact {artifact}, producer attempt {producer})"
    identity = env | {"GIT_AUTHOR_NAME": bot, "GIT_AUTHOR_EMAIL": email,
                      "GIT_COMMITTER_NAME": committer, "GIT_COMMITTER_EMAIL": email}

    def summary(line):
        with open(env["GITHUB_STEP_SUMMARY"], "a") as handle:
            print(line, file=handle)

    def observe(branch, state="open"):
        ref = f"refs/heads/{branch}"
        remote = git("ls-remote", "--refs", "origin", ref).decode().split()
        if remote and (len(remote) != 2 or not SHA.fullmatch(remote[0]) or remote[1] != ref):
            raise ValueError(f"unexpected ref response for {branch}")
        owner = repo.split("/")[0]
        rows = api(repo, f"pulls?state={state}&head={owner}:{branch}&per_page=100")
        prs = [pr for pr in rows if pr["head"]["repo"]["full_name"] == repo and pr["head"]["ref"] == branch]
        if state == "open" and len(prs) > 1:
            raise ValueError(f"multiple open PRs on {branch}")
        return remote[0] if remote else "", prs

    protected = None
    for branch, tree in ((BRANCH, subsets["protected_tree"]), (BRANCH + "-manual", subsets["manual_tree"])):
        manual = branch != BRANCH
        if manual and not tree:
            continue
        details = "\n".join(f"- {path}: {reason}" for path, reason in subsets["manual_reasons"].items()) if manual else ""
        try:
            ref = f"refs/heads/{branch}"
            previous, prs = observe(branch)
            pr = prs[0] if prs else None
            if pr and pr["head"]["sha"] != previous:
                raise ValueError("open PR and ref disagree")
            if not tree and not pr:
                continue
            marker = publication_marker(branch, run)
            attempt = current
            resume = False
            if previous:
                git("fetch", "--quiet", "--no-tags", "origin", previous)
                message = git("show", "-s", "--format=%B", previous).decode().rstrip("\n")
                if message.startswith(marker):
                    attempt = message.removeprefix(marker)
                    fields = git("show", "-s", "--format=%T%n%P%n%an%n%ae%n%cn%n%ce", previous).decode().splitlines()
                    if (not attempt.isdecimal() or not int(producer) <= int(attempt) <= int(current)
                            or fields != [tree, base, bot, email, committer, email]):
                        raise ValueError("existing candidate conflicts with the producer artifact")
                    resume = True
                elif pr:
                    summary(f"Holding {branch} PR #{pr['number']} at {previous}." + (f" Deferred paths:\n{details}" if manual else ""))
                    if manual:
                        continue
                    return
                else:
                    # A previous closed PR may leave its branch behind. Never replace an unknown orphan.
                    observed, closed = observe(branch, "closed")
                    if observed != previous or not any(p["head"]["sha"] == previous and p["user"]["login"] == bot
                                                       and p["user"]["type"] == "Bot" and p["base"]["ref"] == "main" for p in closed):
                        raise ValueError(f"unrelated orphan at {previous}; inspect its commit and rerun the original failed publication if it belongs to the updater")

            sha = previous if resume else git("commit-tree", tree, "-p", base, "-m", marker + current,
                                              env=identity).decode().strip()
            if not pr:
                if observe(branch) != (previous, []):
                    raise ValueError("ref or open PR changed before publication")
                if not resume:
                    pushed = subprocess.run(["git", "push", f"--force-with-lease={ref}:{previous}", "origin", f"{sha}:{ref}"])
                    if pushed.returncode:
                        summary(f"Push to {branch} exited {pushed.returncode}; checking the remote ref before proceeding.")
                observed, opened = observe(branch)
                if observed != sha:
                    raise ValueError(f"push readback expected {sha}, found {observed}")
                pr = opened[0] if opened else None
                expected_number = None
                if not pr:
                    if resume:
                        observed, closed = observe(branch, "closed")
                        if observed != sha or any(p["head"]["sha"] == sha for p in closed):
                            raise ValueError("candidate moved or its PR was already closed")
                    title = "Bump pinned packages" + (" (manual review)" if manual else "")
                    body = (f"{title}\n\nHead: {sha}\nRun: {env['GITHUB_SERVER_URL']}/{repo}/actions/runs/{run}/attempts/{attempt}\n"
                            f"Producer attempt: {producer}, artifact: {artifact}\n"
                            f"Updater failed: {outcome['update_failed']}\n"
                            f"Reverted, did not build: {' '.join(outcome['build_failed'])}\n{details}")
                    created = subprocess.run(["gh", "api", f"repos/{repo}/pulls", "-f", f"title={title}", "-f",
                                              f"head={branch}", "-f", "base=main", "-F", "draft=true", "-f", f"body={body}",
                                              "--jq", ".number"], stdout=subprocess.PIPE, text=True)
                    if created.returncode == 0 and created.stdout.strip().isdecimal():
                        expected_number = int(created.stdout.strip())
                observed, opened = observe(branch)
                if observed != sha or len(opened) != 1:
                    raise ValueError(f"missing expected PR or ref after publication at {sha}")
                if ((pr and opened[0]["number"] != pr["number"])
                        or (expected_number is not None and opened[0]["number"] != expected_number)):
                    raise ValueError("PR changed during publication")
                pr = opened[0]
            number = pr["number"]
            verify_candidate(api(repo, f"pulls/{number}"), api(repo, f"commits/{sha}"), repo, bot, sha, base,
                             run, attempt, branch=branch)
            observed, opened = observe(branch)
            if observed != sha or [p["number"] for p in opened] != [number]:
                raise ValueError("published ref changed")
            summary(f"{branch} PR #{number} at {sha}, producer attempt {producer}, artifact {artifact}.\n{details}")
            if not resume and subprocess.run(["gh", "api", f"repos/{repo}/issues/{number}/labels",
                                              "-f", "labels[]=dependencies"], stdout=subprocess.DEVNULL).returncode:
                print(f"::warning::Could not label PR #{number}")
            if not manual and attempt == current:
                protected = number, sha
            elif not manual:
                summary(f"Protected PR #{number} belongs to attempt {attempt}. It stays in draft for maintainer disposition.")
        except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError) as exc:
            summary(f"Failed to publish {branch}: {exc}")
            raise
    if protected:
        with open(env["GITHUB_OUTPUT"], "a") as output:
            print(f"pr={protected[0]}\nsha={protected[1]}\nbot={bot}", file=output)


def required_checks(classic, active):
    required = {}

    def add(context, producer):
        if not isinstance(context, str) or not context.strip():
            raise ValueError("invalid required check context")
        if producer is not None and (type(producer) is not int or producer < 1):
            raise ValueError(f"{context}: invalid required check producer")
        previous = required.get(context)
        if previous is not None and producer is not None and previous != producer:
            raise ValueError(f"{context}: conflicting required check producers")
        required[context] = producer if producer is not None else previous

    if not isinstance(classic, dict) or not classic.get("url"):
        raise ValueError("missing classic main protection")
    status_checks = classic.get("required_status_checks")
    if status_checks is not None:
        contexts = status_checks["contexts"]
        checks = status_checks["checks"]
        if (not isinstance(contexts, list) or not isinstance(checks, list)
                or set(contexts) != {check["context"] for check in checks}):
            raise ValueError("classic required contexts and producer records disagree")
        for check in checks:
            producer = check["app_id"]
            add(check["context"], None if producer == -1 else producer)
    if not isinstance(active, list):
        raise ValueError("missing effective main rules")
    for rule in active:
        if rule["type"] == "workflows":
            raise ValueError("cannot verify required workflow rules as check contexts")
        if rule["type"] == "required_status_checks":
            checks = rule["parameters"]["required_status_checks"]
            if not isinstance(checks, list):
                raise ValueError("invalid ruleset required check data")
            for check in checks:
                add(check["context"], check.get("integration_id"))
    if not {"omarchy", "box"} <= required.keys():
        raise ValueError("main policy is missing required omarchy or box contexts")
    return required


def verify_started(required, pages, head, statuses):
    if not isinstance(pages, list) or not pages:
        raise ValueError("missing check-run response")
    seen = set()
    run_ids = set()
    for page in pages:
        if not isinstance(page["check_runs"], list):
            raise ValueError("invalid check-run response")
        for run in page["check_runs"]:
            run_ids.add(run["id"])
            if run["head_sha"] != head:
                raise ValueError("check run belongs to a stale commit")
            if run["status"] in {"in_progress", "completed"} and run.get("conclusion") not in {"neutral", "skipped"}:
                producer = (run["app"] or {}).get("id")
                if type(producer) is int and producer > 0:
                    seen.add((run["name"], producer))
                seen.add((run["name"], None))
    if any(page["total_count"] != len(run_ids) for page in pages):
        raise ValueError("check-run pagination returned an incomplete or changing set")
    for page in statuses:
        if page["sha"] != head:
            raise ValueError("legacy statuses belong to a stale commit")
        # The status API exposes the creator, but no verified integration ID.
        seen.update((status["context"], None) for status in page["statuses"])
    missing = [(name, producer) for name, producer in sorted(required.items()) if (name, producer) not in seen]
    if missing:
        raise ChecksPending(f"required checks have not started on the candidate from the expected producer: {missing}")


def verify_writer(record, live, effective, repo, app_id):
    def normalized(policy):
        keys = ("id", "updated_at", "target", "source_type", "source", "enforcement", "conditions")
        return {key: policy[key] for key in keys} | {
            "rules": sorted(policy["rules"], key=lambda rule: json.dumps(rule, sort_keys=True)),
        }

    if (record["app_id"] != app_id or type(record["id"]) is not int or record["id"] < 1
            or not isinstance(record["updated_at"], str) or not record["updated_at"]
            or normalized(record) != normalized(live)):
        raise ValueError("updater ruleset differs from the verified policy revision")
    if (live["target"] != "branch" or live["source_type"] != "Repository"
            or live["source"] != repo or live["enforcement"] != "active"
            or live["conditions"] != {"ref_name": {"include": [f"refs/heads/{BRANCH}"], "exclude": []}}
            or {rule["type"] for rule in live["rules"]} != WRITER_RULES
            or any(rule.get("parameters", {}).get("update_allows_fetch_and_merge", False)
                   for rule in live["rules"])):
        raise ValueError("updater ruleset does not restrict creation, updates and deletion on the exact ref")
    if "bypass_actors" in live and live["bypass_actors"] != [
        {"actor_id": app_id, "actor_type": "Integration", "bypass_mode": "always"}
    ]:
        raise ValueError("updater ruleset does not name the app as sole always-bypass actor")
    applied = {rule["type"] for rule in effective if rule["ruleset_id"] == live["id"]
               and rule["ruleset_source_type"] == "Repository" and rule["ruleset_source"] == repo}
    if applied != WRITER_RULES:
        raise ValueError("verified writer rules are not active on the updater branch")


def required_policy(repo, record, app_id):
    def active_rules(branch):
        pages = api(repo, f"rules/branches/{quote(branch, safe='')}?per_page=100", pages=True)
        if not pages or not all(isinstance(page, list) for page in pages):
            raise ValueError(f"missing effective rules for {branch}")
        return [rule for page in pages for rule in page]

    rule_id = int(record["id"])
    main_rules = active_rules("main")
    if any(rule["ruleset_id"] == rule_id for rule in main_rules):
        raise ValueError("updater bypass ruleset applies to main")
    classic = api(repo, "branches/main/protection")
    allowances = (classic.get("required_pull_request_reviews") or {}).get("bypass_pull_request_allowances") or {}
    if any(app["id"] == app_id for app in allowances.get("apps", [])):
        raise ValueError("updater app bypasses classic pull request requirements on main")
    required = required_checks(classic, main_rules)
    verify_writer(record, api(repo, f"rulesets/{rule_id}"), active_rules(BRANCH), repo, app_id)
    return required


def verify_head_checks(repo, head, required):
    verify_started(required, api(repo, f"commits/{head}/check-runs?per_page=100&filter=all", pages=True),
                   head, api(repo, f"commits/{head}/status?per_page=100", pages=True)
                   if None in required.values() else [])


NOT_ELIGIBLE = 3  # stays a draft; distinct from 1, a real failure


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=("scope", "split", "publish", "eligible", "candidate", "requirements", "started", "policy"))
    parser.add_argument("--base")
    parser.add_argument("--head")
    parser.add_argument("--verdict")
    args = parser.parse_args()
    try:
        if args.command == "publish":
            publish()
        elif args.command in ("scope", "split"):
            if not args.base or not args.head:
                raise ValueError("base and head are required")
            print(json.dumps(scope_git(args.base, args.head, split=args.command == "split")))
        elif args.command in ("candidate", "requirements", "started", "policy"):
            repo, head = os.environ["GH_REPO"], args.head or ""
            if not SHA.fullmatch(head):
                raise ValueError("invalid candidate SHA")
            if args.command == "candidate":
                pr, bot = os.environ["PR"], os.environ["BOT"]
                if not pr.isdecimal() or not bot or not SHA.fullmatch(args.base or ""):
                    raise ValueError("invalid published candidate metadata")
                verify_candidate(api(repo, f"pulls/{pr}"), api(repo, f"commits/{head}"), repo, bot,
                                 head, args.base, os.environ["GITHUB_RUN_ID"], os.environ["GITHUB_RUN_ATTEMPT"])
            elif args.command == "started":
                verify_head_checks(repo, head, json.loads(os.environ["REQUIRED_CHECKS"]))
            else:
                required = required_policy(repo, json.loads(os.environ["WRITER_POLICY"]), int(os.environ["APP_ID"]))
                if args.command == "requirements":
                    print(json.dumps(required, sort_keys=True))
                else:
                    verify_head_checks(repo, head, required)
        else:
            if not args.base or not args.head or not args.verdict:
                raise ValueError("base, head and verdict are required")
            with open(args.verdict, encoding="utf-8") as handle:
                verdict = json.load(handle)
            apps = scope_git(args.base, args.head)
            publication = {"base": args.base, "pr": os.environ["PR"], "run": os.environ["GITHUB_RUN_ID"],
                           "attempt": os.environ["GITHUB_RUN_ATTEMPT"]}
            if not eligible(verdict, args.head, apps, publication):
                # Not an error: the PR stays a draft for a person (a manual-only
                # app, a failed probe, a stale head). Exit 3 tells the workflow so.
                print("update launch: not eligible: incomplete or stale launch verdict", file=sys.stderr)
                return NOT_ELIGIBLE
            print("eligible")
    except ChecksPending as exc:
        print(f"update launch: {exc}", file=sys.stderr)
        return NOT_ELIGIBLE
    except (ValueError, KeyError, TypeError, OSError, subprocess.CalledProcessError) as exc:
        print(f"update launch: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
