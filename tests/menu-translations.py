"""checks.menu-translations (#2260): see tests/menu-translations.nix."""
import json
import os
import re
import sys

env = os.environ
failures = []


def fail(msg):
    failures.append(msg)


def load_jsonc(path):
    raw = open(path, encoding="utf-8").read()
    raw = re.sub(r"^\s*//[^\n]*(\n|$)", "", raw, flags=re.M)
    data = json.loads(re.sub(r",(\s*[}\]])", r"\1", raw))
    return {r["id"]: r for r in data} if isinstance(data, list) else data


menu = load_jsonc(env["menu"])
upstream = load_jsonc(env["upstreamMenu"])
user_fields = json.loads(env["userFields"])
user = set(user_fields)
ours_dir = env["ours"]
tree_i18n = os.path.join(env["tree"], "default", "i18n")

# A fixture setting that silently stopped applying would shrink every set below.
for rid in ("trigger.box", "trigger.devenv", "trigger.podman",
            "system.recovery.home-backup", "setup.local-ai", "trigger.ask.logs"):
    if rid not in menu:
        fail(f"fixture: the generated menu has no {rid}; a condition in the fixture no longer applies")

# A field upstream translates for an id, in any locale: only those can
# overwrite ours at runtime (applyTranslations replaces a field the catalog has).
upstream_i18n = env["upstreamI18n"]
catalogued = {}
for code in os.listdir(upstream_i18n):
    path = os.path.join(upstream_i18n, code, "menu.json")
    if os.path.exists(path):
        for rid, entry in json.load(open(path, encoding="utf-8")).items():
            catalogued.setdefault(rid, set()).update(entry)

new = {i for i in menu if i not in upstream}
# Retitled: a field we changed that some upstream catalog would put back.
overwritten = {i: [f for f in sorted(catalogued.get(i, ()))
                   if menu[i].get(f) and menu[i].get(f) != upstream[i].get(f)]
               for i in menu if i in upstream}
retitled = {i for i, fs in overwritten.items() if fs}
required = (new | retitled) - user


def wanted_fields(rid):
    """New rows: label, and title where shown, as upstream's own rows.
    Retitled rows: each field of ours an upstream catalog would replace."""
    if rid in new:
        return ["label"] + (["title"] if menu[rid].get("title") else [])
    return overwritten[rid]


source_text = ""
for src in env["sources"].split():
    paths = [src] if os.path.isfile(src) else [
        os.path.join(d, f) for d, _, fs in os.walk(src) for f in fs if f.endswith(".nix")]
    for p in paths:
        source_text += open(p, encoding="utf-8").read()

# From the upstream input, not the tree under test: a locale the tree build
# dropped must fail here, not shrink the expected set.
locales = sorted(d for d in os.listdir(env["upstreamI18n"])
                 if os.path.isfile(os.path.join(env["upstreamI18n"], d, "menu.json")) and d != "en")
for code in locales + ["en"]:
    if not os.path.isfile(os.path.join(tree_i18n, code, "menu.json")):
        fail(f"{code}: the tree ships no default/i18n/{code}/menu.json")


def read_ours(code):
    path = os.path.join(ours_dir, f"{code}.json")
    if not os.path.exists(path):
        return None
    return json.load(open(path, encoding="utf-8"))


for code in locales + ["en"]:
    ours = read_ours(code)
    if ours is None:
        fail(f"{code}: no pkgs/omarchy/i18n/{code}.json")
        continue
    need = (retitled - user) if code == "en" else required
    for rid in sorted(need):
        entry = ours.get(rid)
        if not isinstance(entry, dict):
            fail(f"{code}: {rid} has no entry")
            continue
        for f in wanted_fields(rid):
            v = entry.get(f)
            if not isinstance(v, str) or not v.strip():
                fail(f"{code}: {rid}.{f} is missing or blank")
    for rid in sorted(ours):
        if rid not in need and f'"{rid}"' not in source_text:
            fail(f"{code}: {rid} is stale: not a row here, and no nixarchy source names it")
    merged_path = os.path.join(tree_i18n, code, "menu.json")
    merged = json.load(open(merged_path, encoding="utf-8")) if os.path.exists(merged_path) else {}
    for rid, entry in ours.items():
        for f, v in entry.items():
            if f in user_fields.get(rid, ()):
                continue
            if merged.get(rid, {}).get(f) != v:
                fail(f"{code}: the tree's merged catalog has {rid}.{f} = "
                     f"{merged.get(rid, {}).get(f)!r}, ours is {v!r}")
    for rid, fields in sorted(user_fields.items()):
        for f in fields:
            if f in merged.get(rid, {}):
                fail(f"{code}: the tree's merged catalog still translates {rid}.{f}, which the user set")


def merged_label(code, rid):
    path = os.path.join(tree_i18n, code, "menu.json")
    if not os.path.exists(path):
        return None
    return json.load(open(path, encoding="utf-8")).get(rid, {}).get("label")


# A field the user did not set keeps its translation (Codex diff r1, F2).
up_zh = json.load(open(os.path.join(env["upstreamI18n"], "zh-CN", "menu.json"), encoding="utf-8"))
want = up_zh.get("system.shutdown", {}).get("label")
if not want or merged_label("zh-CN", "system.shutdown") != want:
    fail(f"zh-CN: system.shutdown's label is {merged_label('zh-CN', 'system.shutdown')!r} in the tree, "
         f"upstream's is {want!r}; only its description was the user's")
if "install.ai.desktop.amp" not in menu:
    fail("fixture: the generated menu has no install.ai.desktop.amp; the AI rename no longer applies")

# The spec's examples (#2260): rows that read in English, or in upstream's meaning.
for rid in ("system.recovery", "setup.local-ai"):
    if merged_label("zh-CN", rid) in (None, menu.get(rid, {}).get("label")):
        fail(f"zh-CN: {rid} is not translated in the tree ({merged_label('zh-CN', rid)!r})")
for code in ("zh-CN", "en"):
    if merged_label(code, "update.omarchy") != "Nixarchy":
        fail(f"{code}: update.omarchy reads {merged_label(code, 'update.omarchy')!r} in the tree, not 'Nixarchy'")
if merged_label("en", "install.package") != "Edit app selection":
    fail(f"en: install.package reads {merged_label('en', 'install.package')!r} in the tree")

print(f"menu-translations: {len(new)} new, {len(retitled)} retitled, "
      f"{len(user)} user-retitled, {len(locales)} locales")
if failures:
    for f in failures[:200]:
        print(f"FAILED {f}", file=sys.stderr)
    if len(failures) > 200:
        print(f"... and {len(failures) - 200} more", file=sys.stderr)
    sys.exit(1)
