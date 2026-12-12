"""What CI costs: Actions job timings in, history and README charts out (#2198).

  collect RAWDIR HISTORY      fold jobs-*.json (GET .../runs/<id>/jobs) into HISTORY, one row per job id
  render HISTORY OUTDIR [--today YYYY-MM-DD]   four SVGs and summary.md over up to the last 30 days on record
  selftest                    the assertions checks.ci-stats runs
"""

import json
import statistics
import sys
import tempfile
from datetime import date, datetime, timedelta
from pathlib import Path
from xml.sax.saxutils import escape

WINDOW = 30
HOSTED, SELF = "hosted", "self-hosted"
COLOURS = {HOSTED: "#7aa2f7", SELF: "#e0af68", "wait": "#f7768e", "run": "#9ece6a", "rerun": "#bb9af7"}
INSTALL_WORKFLOW = "install check"


def ts(s):
    return datetime.fromisoformat(s.replace("Z", "+00:00"))


def row(job):
    """One history row, or None for a job that never ran on a runner."""
    if job.get("status") != "completed" or not job.get("started_at") or not job.get("completed_at"):
        return None
    if job.get("conclusion") == "skipped":
        return None
    return {
        "id": job["id"],
        "day": job["created_at"][:10],
        "workflow": job.get("workflow_name") or "?",
        "job": job["name"],
        "runner": SELF if "self-hosted" in (job.get("labels") or []) else HOSTED,
        "attempt": job.get("run_attempt", 1),
        "conclusion": job.get("conclusion"),
        "queued_s": max(0, int((ts(job["started_at"]) - ts(job["created_at"])).total_seconds())),
        "run_s": max(0, int((ts(job["completed_at"]) - ts(job["started_at"])).total_seconds())),
    }


def load(history):
    p = Path(history)
    if not p.exists():
        return {}
    return {r["id"]: r for r in map(json.loads, p.read_text().splitlines()) if r}


def collect(rawdir, history):
    rows = load(history)
    before = len(rows)
    for f in sorted(Path(rawdir).glob("jobs-*.json")):
        data = json.loads(f.read_text())
        pages = data if isinstance(data, list) else [data]  # `gh api --paginate --slurp` gives a list of pages
        for job in (j for page in pages for j in page.get("jobs", [])):
            r = row(job)
            if r:
                rows[r["id"]] = r  # a re-collected job replaces its row
    lines = [json.dumps(r, sort_keys=True) for r in sorted(rows.values(), key=lambda r: (r["day"], r["id"]))]
    Path(history).write_text("".join(line + "\n" for line in lines))
    print(f"ci-stats: {len(rows)} jobs in history ({len(rows) - before} new)")
    return rows


def days_ending(today, n):
    return [(today - timedelta(days=i)).isoformat() for i in range(n, 0, -1)]


def bars(title, unit, days, series, height=220):
    """Vertical bars per day; `series` is [(name, {day: value})], stacked in order."""
    width, left, top, bottom = 760, 44, 34, 28
    plot_h = height - top - bottom
    step = (width - left - 10) / max(1, len(days))
    totals = [sum(s.get(d, 0) for _, s in series) for d in days]
    peak = max(totals) or 1
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
           f'font-family="sans-serif" font-size="11"><rect width="100%" height="100%" fill="#1a1b26"/>',
           f'<text x="{left}" y="20" fill="#c0caf5" font-size="14">{escape(title)}</text>',
           f'<text x="{width - 10}" y="20" fill="#565f89" text-anchor="end">peak {peak:.1f} {unit}</text>']
    for i, d in enumerate(days):
        y = top + plot_h
        for name, s in series:
            v = s.get(d, 0)
            if v <= 0:
                continue
            h = v / peak * plot_h
            y -= h
            out.append(f'<rect class="bar" x="{left + i * step + 1:.1f}" y="{y:.1f}" width="{step - 2:.1f}" '
                       f'height="{h:.1f}" fill="{COLOURS[name]}"><title>{d} {name}: {v:.1f} {unit}</title></rect>')
        if i % 7 == 0:
            out.append(f'<text x="{left + i * step:.1f}" y="{height - 10}" fill="#565f89">{d[5:]}</text>')
    for j, (name, _) in enumerate(series):
        out.append(f'<rect x="{left + j * 110}" y="{height - 8}" width="8" height="8" fill="{COLOURS[name]}"/>'
                   f'<text x="{left + 12 + j * 110}" y="{height}" fill="#a9b1d6">{name}</text>')
    return "\n".join(out + ["</svg>"]) + "\n"


def hbars(title, items, height=None):
    """Horizontal bars: items are (label, hours, note)."""
    width, left = 760, 330
    height = height or 40 + 22 * len(items)
    peak = max((h for _, h, _ in items), default=1) or 1
    out = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{width}" height="{height}" '
           f'font-family="sans-serif" font-size="11"><rect width="100%" height="100%" fill="#1a1b26"/>',
           f'<text x="10" y="20" fill="#c0caf5" font-size="14">{escape(title)}</text>']
    for i, (label, h, note) in enumerate(items):
        y = 34 + i * 22
        w = h / peak * (width - left - 130)
        out.append(f'<text x="{left - 6}" y="{y + 12}" fill="#a9b1d6" text-anchor="end">{escape(label[:52])}</text>'
                   f'<rect class="bar" x="{left}" y="{y}" width="{w:.1f}" height="16" fill="{COLOURS[SELF]}"/>'
                   f'<text x="{left + w + 6:.1f}" y="{y + 12}" fill="#c0caf5">{h:.1f} h {escape(note)}</text>')
    return "\n".join(out + ["</svg>"]) + "\n"


def per_day(rows, key, pick):
    acc = {}
    for r in rows:
        if pick(r):
            acc[r["day"]] = acc.get(r["day"], 0) + r[key] / 3600
    return acc


def render(history, outdir, today):
    rows = list(load(history).values())
    days = days_ending(today, WINDOW)
    prev = set(days_ending(today - timedelta(days=WINDOW), WINDOW))
    win = [r for r in rows if r["day"] in days]
    if not win:
        sys.exit(f"ci-stats: no jobs between {days[0]} and {days[-1]}; refusing to draw empty charts")
    out_dir = Path(outdir)
    out_dir.mkdir(parents=True, exist_ok=True)
    # Name the days on record, or a first run's two days read as a month.
    first = max(days[0], min(r["day"] for r in rows))
    span = f"{first} to {days[-1]}"
    shown = [d for d in days if d >= first]  # a day before the record is unknown, not zero

    hosted = per_day(win, "run_s", lambda r: r["runner"] == HOSTED)
    selfh = per_day(win, "run_s", lambda r: r["runner"] == SELF)
    (out_dir / "hours.svg").write_text(bars("CI hours per day", "h", shown, [(HOSTED, hosted), (SELF, selfh)]))

    def totals(rs):
        acc = {}
        for r in rs:
            k = f'{r["workflow"]} / {r["job"]}'
            acc[k] = acc.get(k, 0) + r["run_s"] / 3600
        return acc

    now_t, prev_t = totals(win), totals(r for r in rows if r["day"] in prev)
    top = sorted(now_t.items(), key=lambda kv: -kv[1])[:10]
    # A trend needs the whole previous window on record, or day one reads as +2900%.
    baseline = min(r["day"] for r in rows) <= min(prev)
    items = [(k, h, f"({(h / prev_t[k] - 1) * 100:+.0f}%)" if baseline and prev_t.get(k) else "") for k, h in top]
    (out_dir / "slowest.svg").write_text(hbars(f"Most CI time, {span}", items))

    wait, run = {}, {}
    for d in shown:
        inst = [r for r in win if r["day"] == d and r["workflow"] == INSTALL_WORKFLOW
                and r["job"] == "install" and r["runner"] == SELF]
        if inst:
            wait[d] = statistics.median(r["queued_s"] for r in inst) / 60
            run[d] = statistics.median(r["run_s"] for r in inst) / 60
    (out_dir / "installs.svg").write_text(
        bars("Install check: median wait (incl. slot queue) and run, minutes", "min", shown, [("wait", wait), ("run", run)]))

    reruns = per_day(win, "run_s", lambda r: r["attempt"] > 1)
    (out_dir / "reruns.svg").write_text(bars("Hours spent on re-runs", "h", shown, [("rerun", reruns)]))

    total = sum(r["run_s"] for r in win) / 3600
    (out_dir / "summary.md").write_text(
        f"# CI, {span}\n\n"
        "| | |\n|---|---|\n"
        f"| jobs | {len(win)} |\n"
        f"| hours | {total:.1f} |\n"
        f"| hosted hours | {sum(hosted.values()):.1f} |\n"
        f"| self-hosted hours | {sum(selfh.values()):.1f} |\n"
        f"| re-run hours | {sum(reruns.values()):.1f} |\n"
        f"| failed jobs | {sum(r['conclusion'] == 'failure' for r in win)} |\n\n"
        "Runs deleted by hand before the nightly read them are not counted.\n")
    print(f"ci-stats: rendered {len(win)} jobs, {total:.1f} h")


def selftest():
    def job(i, day, labels, attempt=1, conclusion="success", wf="build", name="j"):
        return {"id": i, "workflow_name": wf, "name": name, "labels": labels, "run_attempt": attempt,
                "status": "completed", "conclusion": conclusion, "created_at": f"{day}T10:00:00Z",
                "started_at": f"{day}T10:05:00Z", "completed_at": f"{day}T11:05:00Z"}

    with tempfile.TemporaryDirectory() as tmp:
        t = Path(tmp)
        raw, hist = t / "raw", t / "history.jsonl"
        raw.mkdir()
        jobs = [job(1, "2026-12-01", ["ubuntu-26.04"]),
                job(2, "2026-12-01", ["self-hosted", "nixos"], wf=INSTALL_WORKFLOW, name="install"),
                job(3, "2026-12-02", ["ubuntu-26.04"], attempt=2),
                {**job(4, "2026-12-02", ["ubuntu-26.04"]), "conclusion": "skipped"}]
        (raw / "jobs-1.json").write_text(json.dumps([{"jobs": jobs[:2]}, {"jobs": jobs[2:]}]))  # two pages
        rows = collect(raw, hist)
        assert len(rows) == 3, f"a skipped job was kept: {len(rows)} rows"
        assert rows[1]["runner"] == HOSTED and rows[2]["runner"] == SELF, "runner classification is wrong"
        assert rows[1]["queued_s"] == 300 and rows[1]["run_s"] == 3600, "queue or run time is wrong"
        print("PASS ci-stats: rows, runner classes and timings")

        jobs[0]["conclusion"] = "failure"
        (raw / "jobs-1.json").write_text(json.dumps({"jobs": jobs}))
        rows = collect(raw, hist)
        assert len(hist.read_text().splitlines()) == 3, "re-collecting a day added rows instead of replacing them"
        assert rows[1]["conclusion"] == "failure", "a re-collected job did not replace its row"
        print("PASS ci-stats: re-collecting replaces rows")

        render(hist, t / "out", date(2026, 12, 3))
        hours = (t / "out" / "hours.svg").read_text()
        assert hours.count('class="bar"') == 3, f"hours.svg: {hours.count(chr(34) + 'bar')} bars, expected 3"
        assert (t / "out" / "reruns.svg").read_text().count('class="bar"') == 1, "reruns.svg must have one bar"
        assert (t / "out" / "installs.svg").read_text().count('class="bar"') == 2, "installs.svg: wait and run"
        summary = (t / "out" / "summary.md").read_text()
        assert "| jobs | 3 |" in summary
        assert summary.startswith("# CI, 2026-12-01 to 2026-12-02\n"), f"summary names days not on record: {summary.splitlines()[0]}"
        slowest = (t / "out" / "slowest.svg").read_text()
        assert "Most CI time, 2026-12-01 to 2026-12-02<" in slowest, "slowest.svg names days not on record"
        assert ">11-03<" not in hours, "hours.svg draws days before the first record"
        assert slowest.count('class="bar"') == 2, "slowest.svg: one bar per workflow / job"
        print("PASS ci-stats: charts have one bar per non-zero value")

        def row(i, day):
            return {"id": i, "day": day, "workflow": "build", "job": "j", "runner": HOSTED,
                    "attempt": 1, "conclusion": "success", "queued_s": 0, "run_s": 3600}

        def trend(name, extra):
            h = t / f"{name}.jsonl"
            h.write_text(hist.read_text() + "".join(json.dumps(r) + "\n" for r in extra))
            render(h, t / name, date(2026, 12, 3))
            return "%)" in (t / name / "slowest.svg").read_text()

        # The previous window is 2026-10-04 to 2026-11-02.
        assert not trend("partial", [row(8, "2026-11-02")]), "a trend against a partial baseline"
        assert trend("full", [row(8, "2026-11-02"), row(9, "2026-10-04")]), "no trend once the baseline is complete"
        print("PASS ci-stats: a trend needs the whole previous window")

        try:
            render(hist, t / "empty", date(2027, 6, 1))
        except SystemExit as e:
            assert e.code and "refusing" in str(e.code)
            print("PASS ci-stats: refuses an empty window")
        else:
            raise AssertionError("render drew charts from an empty window")


def main(argv):
    if argv[:1] == ["selftest"]:
        selftest()
    elif argv[:1] == ["collect"] and len(argv) == 3:
        collect(argv[1], argv[2])
    elif argv[:1] == ["render"] and len(argv) in (3, 5):
        today = date.fromisoformat(argv[4]) if len(argv) == 5 and argv[3] == "--today" else date.today()
        render(argv[1], argv[2], today)
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main(sys.argv[1:])
