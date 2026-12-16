#!/usr/bin/env bash
# When a nixpkgs bump breaks a commit-pinned input, propose moving that input
# to its upstream default branch -- as a draft, never merged by this script
# (#1459, plan decisions 3-8, 13, 14). Table: data/pin-fix.nix.
#
#   pin-fix.sh FAILURES_TSV                      the default run (workflow)
#   pin-fix.sh --decide OWNER COMPARE_JSON SHA   print `move <sha> <n>` or `refuse <why>`
#   pin-fix.sh --select FACTS_JSON SHA NOW TABLE_JSON  nightly proposal eligibility
#   pin-fix.sh --url-of FLAKE_NIX INPUT        github owner/repo/ref
#   pin-fix.sh --replace FLAKE_NIX INPUT OLD_FULL_SHA NEW_SHA
#   pin-fix.sh --moved BASE_LOCK NEW_LOCK        root inputs whose lock differs
#   pin-fix.sh --only-nixpkgs MAIN PR [FILES]   exit 0 iff only nixpkgs moved (and FILES is just flake.lock)
#   pin-fix.sh --intact BASE_LOCK NEW_LOCK INPUT  exit 0 iff INPUT kept its follows and added no nixpkgs
#   pin-fix.sh --own LOCK FLAKE_NIX OWNER         `<name> commit|branch` per own input (#2301)
#   pin-fix.sh --own-only BASE_LOCK NEW_LOCK BASE_FLAKE NEW_FLAKE OWNER  exit 0 iff the move is ours alone
#   pin-fix.sh --sanitize                        stdin to stdout
#   pin-fix.sh --quote-subject                   stdin to stdout, one subject per line
#   pin-fix.sh --owner FIXTURE_JSON              `writable <pr>` or `held <why>`
#   pin-fix.sh --table                           eval-gate's TSV on stdin, a markdown table out
#   pin-fix.sh --nixpkgs-rev LOCK                the locked rev of the root nixpkgs input
#
# The default run reads $RUNNER_TEMP/base/{flake.nix,flake.lock} (the tree
# after the nixpkgs bump and before any move), and writes $PIN_FIX_OUT/{status,
# moved,body.md}. Every restore is a copy from base, never `git checkout`: a
# checkout would drop the nixpkgs bump too. Run from the repo root.
# Why: AGENTS.md section 5 (a sed that matches nothing exits 0 -- so count),
# section 13 (a field that may be empty is split by expansion, not `read`).
set -uo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)

die() { echo "pin-fix: $*" >&2; exit 2; }

# Resolve a root input (a node name, or a follows path) to its node name.
JQ_RESOLVE='def resolve($lock):
  if type == "string" then .
  else . as $p | reduce $p[] as $k (null;
    if . == null then ($lock.nodes.root.inputs[$k] | resolve($lock))
    else ($lock.nodes[.].inputs[$k] | resolve($lock)) end)
  end;'

decide() {
  local owner=$1 file=$2 sha=$3 status ahead
  jq -e . "$file" >/dev/null 2>&1 || die "unreadable compare JSON: $file"
  [[ $sha =~ ^[0-9a-f]{40}$ ]] || { echo "refuse new commit is not a 40-hex sha"; return 0; }
  [ "${owner,,}" != olafkfreund ] || { echo "refuse owner is olafkfreund (our own repo is not moved automatically)"; return 0; }
  status=$(jq -r '.status // ""' "$file")
  ahead=$(jq -r '.ahead_by // 0' "$file")
  [ "$status" = ahead ] || { echo "refuse pin is $status relative to the default branch, not ahead"; return 0; }
  [[ $ahead =~ ^[0-9]+$ ]] || { echo "refuse ahead_by is not a number"; return 0; }
  { [ "$ahead" -ge 1 ] && [ "$ahead" -le 100 ]; } ||
    { echo "refuse ahead_by $ahead is outside 1..100"; return 0; }
  echo "move $sha $ahead"
}

select_pin() {
  local verdict
  verdict=$(jq -r --arg sha "$2" --argjson now "$3" --slurpfile table "$4" '
    . as $f
    | ($f.compare.commits | if type == "array" then
        [.[].commit.committer.date | select(. >= $f.pin_date)] | min
          // ($f.compare.commits[-1].commit.committer.date // "")
      else "" end) as $oldest
    | (try ($oldest | fromdateiso8601) catch null) as $when
    | if ($table[0] | has($f.name)) | not then "refuse input is not allowlisted"
      elif ($f.owner | ascii_downcase) == "olafkfreund" then "refuse own repository"
      elif ($f.old | type != "string") or ($f.ref | type != "string")
        or (($f.old | test("^[0-9a-f]{40}$")) | not)
        or (($f.ref | test("^[0-9a-f]{7,40}$")) | not)
        or (($f.old | startswith($f.ref)) | not) then "refuse URL is not a commit pin"
      elif ($sha | test("^[0-9a-f]{40}$") | not) or $sha == $f.old then "refuse head is not new"
      elif $f.release != "none" and $f.tag_status != "identical" and $f.tag_status != "ahead"
        then "refuse newer release needs review"
      elif $f.compare.status != "ahead" then "refuse comparison is not ahead"
      elif ($f.compare.ahead_by | type != "number") or $f.compare.ahead_by < 1
        or $f.compare.ahead_by > 100 then "refuse commit count outside 1..100"
      elif $when == null or $when > $now then "refuse missing commit date unreadable"
      elif (($now - $when) / 86400 | floor) <= 7 then "refuse missing commit is newer than eight days"
      else "move \($sha) \($f.compare.ahead_by)" end
  ' "$1" 2>/dev/null) || verdict='refuse unreadable comparison'
  printf '%s\n' "$verdict"
}

# The line number of INPUT's url line inside its `INPUT = {` block.
url_line() {
  awk -v n="$2" '
    $0 ~ "^[ \t]*" n " = \\{" { b = 1; next }
    b && /^[ \t]*};/ { exit }
    b && /url = "github:/ { print NR; exit }' "$1"
}

# owner/repo/ref from INPUT's url in FLAKE_NIX, or non-zero.
url_of() {
  local ln line
  ln=$(url_line "$1" "$2") && [ -n "$ln" ] || return 1
  line=$(sed -n "${ln}p" "$1")
  [[ $line =~ url\ =\ \"github:([^/\"]+)/([^/\"]+)/([^\"?]+)\" ]] || return 1
  printf '%s/%s/%s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"
}

replace() {
  local f=$1 in=$2 old=$3 new=$4 spec o r ref ln tmp
  [[ $old =~ ^[0-9a-f]{40}$ ]] || { echo "pin-fix: old sha is not 40-hex" >&2; return 1; }
  [[ $new =~ ^[0-9a-f]{40}$ ]] || { echo "pin-fix: new sha is not 40-hex" >&2; return 1; }
  spec=$(url_of "$f" "$in") || { echo "pin-fix: no github url with a ref in the $in block" >&2; return 1; }
  IFS=/ read -r o r ref <<<"$spec"
  [ "${#ref}" -ge 7 ] && [[ $old == "$ref"* ]] ||
    { echo "pin-fix: ref '$ref' is not a prefix of $old" >&2; return 1; }
  [ "$(grep -cF "github:$o/$r/$ref\"" "$f")" = 1 ] ||
    { echo "pin-fix: github:$o/$r/$ref is not in $f exactly once" >&2; return 1; }
  ln=$(url_line "$f" "$in")
  tmp="$f.pin-fix.$$"
  awk -v ln="$ln" -v from="github:$o/$r/$ref\"" -v to="github:$o/$r/$new\"" '
    NR == ln { i = index($0, from); $0 = substr($0, 1, i - 1) to substr($0, i + length(from)) }
    { print }' "$f" >"$tmp" || { rm -f "$tmp"; return 1; }
  if [ "$(grep -cF "github:$o/$r/$new\"" "$tmp")" != 1 ] ||
    [ "$(grep -cF "github:$o/$r/$ref\"" "$tmp")" != 0 ] ||
    [ "$(diff "$f" "$tmp" | grep -c '^<')" != 1 ] ||
    [ "$(diff "$f" "$tmp" | grep -c '^>')" != 1 ]; then
    rm -f "$tmp"
    echo "pin-fix: the edit did not change exactly one line" >&2
    return 1
  fi
  cat "$tmp" >"$f"
  rm -f "$tmp"
}

moved() {
  jq -r --slurpfile a "$1" --slurpfile b "$2" "$JQ_RESOLVE"'
    $a[0] as $A | $b[0] as $B
    | if ($A.nodes.root.inputs | keys) != ($B.nodes.root.inputs | keys)
      then error("root input set differs") else . end
    | ($A.nodes.root.inputs | to_entries[]) as $e
    | ($e.value | resolve($A)) as $na
    | ($B.nodes.root.inputs[$e.key] | resolve($B)) as $nb
    | select($A.nodes[$na].locked != $B.nodes[$nb].locked)
    | $e.key' -n || return 2
}

# A move of NAME may change NAME's own subtree, but not what it follows, and
# may not bring a nixpkgs of its own: every follows list NAME had stays
# identical, and the lock holds no more nixpkgs nodes than before.
intact() {
  jq -e -n --slurpfile a "$1" --slurpfile b "$2" --arg x "$3" "$JQ_RESOLVE"'
    $a[0] as $A | $b[0] as $B
    | ($A.nodes.root.inputs[$x] | resolve($A)) as $na
    | ($B.nodes.root.inputs[$x] | resolve($B)) as $nb
    | ([($A.nodes[$na].inputs // {}) | to_entries[] | select(.value | type == "array")]
       | all(. as $e | $B.nodes[$nb].inputs[$e.key] == $e.value))
      and ([$B.nodes[] | select(.locked.repo? == "nixpkgs")] | length)
       <= ([$A.nodes[] | select(.locked.repo? == "nixpkgs")] | length)' >/dev/null
}

# The held list of data/own-inputs.nix as a JSON object; PIN_FIX_HELD names a
# JSON file instead (the sandboxed check cannot run `nix eval`).
held_json() {
  if [ -n "${PIN_FIX_HELD:-}" ]; then
    jq -c . "$PIN_FIX_HELD"
  else
    nix eval --json --file "$here/../../data/own-inputs.nix" held
  fi
}

# `<name> commit|branch` for each root GitHub input owned by OWNER and not
# held, from its url in FLAKE_NIX: a 40-hex rev is `commit`, none is `branch`,
# anything else (a tag, a branch name, a short rev) is refused (#2301).
own() { # LOCK FLAKE_NIX OWNER
  local held names n ln line found=""
  held=$(held_json) || { echo "own: cannot read the held list" >&2; return 2; }
  names=$(jq -r -n --slurpfile l "$1" --arg o "$3" --argjson h "$held" "$JQ_RESOLVE"'
    $l[0] as $L | $L.nodes.root.inputs | to_entries[]
    | .key as $k | (.value | resolve($L)) as $n
    | select($L.nodes[$n].locked.type? == "github"
        and ($L.nodes[$n].original.owner? // "" | ascii_downcase) == ($o | ascii_downcase))
    | select($h | has($k) | not) | $k') || return 2
  for n in $(sort <<<"$names"); do
    ln=$(url_line "$2" "$n") && [ -n "$ln" ] || { echo "own: refused $n: no github url in its block" >&2; return 1; }
    line=$(sed -n "${ln}p" "$2")
    if [[ $line =~ url\ =\ \"github:[^/\"]+/[^/\"]+\" ]]; then
      found+="$n branch"$'\n'
    elif [[ $line =~ url\ =\ \"github:[^/\"]+/[^/\"]+/[0-9a-f]{40}\" ]]; then
      found+="$n commit"$'\n'
    else
      echo "own: refused $n: pinned to a ref" >&2
      return 1
    fi
  done
  # Printed only once every input is classified: a refusal prints nothing on stdout.
  printf '%s' "$found"
}

# The gate of the daily own-inputs bump: every moved root input is ours, no
# root input's follows changed (moved or not, either direction), no nixpkgs was
# added, and flake.nix changed only the moved commit inputs' url revs.
own_only() { # BASE_LOCK NEW_LOCK BASE_FLAKE NEW_FLAKE OWNER
  local d m o n changed ln allowed=" " kinds
  d=$(jq -r -n --slurpfile a "$1" --slurpfile b "$2" '
    ($a[0].nodes.root.inputs | keys) as $x | ($b[0].nodes.root.inputs | keys) as $y
    | (($y - $x)[] | "\(.): root input added"), (($x - $y)[] | "\(.): root input removed")') || return 2
  [ -z "$d" ] || { echo "own-only: refused ${d%%$'\n'*}" >&2; return 2; }
  d=$(jq -r -n --slurpfile a "$1" --slurpfile b "$2" "$JQ_RESOLVE"'
    def fol($L; $n): [($L.nodes[$n].inputs // {}) | to_entries[] | select(.value | type == "array")] | from_entries;
    $a[0] as $A | $b[0] as $B
    | ([$A.nodes.root.inputs | to_entries[] | select(.value | type == "array")] | from_entries) as $ra
    | ([$B.nodes.root.inputs | to_entries[] | select(.value | type == "array")] | from_entries) as $rb
    | if $ra != $rb then "root" else empty end,
      ($A.nodes.root.inputs | keys[] as $k
        | select(fol($A; $A.nodes.root.inputs[$k] | resolve($A)) != fol($B; $B.nodes.root.inputs[$k] | resolve($B)))
        | $k)') || return 2
  [ -z "$d" ] || { echo "own-only: refused ${d%%$'\n'*}: follows changed" >&2; return 1; }
  m=$(moved "$1" "$2") || return 2
  o=$(own "$1" "$3" "$5") || return 2
  for n in $m; do
    case $'\n'"$o"$'\n' in
      *$'\n'"$n commit"$'\n'*)
        ln=$(url_line "$3" "$n") && allowed+="$ln "
        # The new pin is the new lock's rev: a lock-only or url-only move is half a move.
        [ "$(sed -n "$(url_line "$4" "$n")p" "$4" | grep -oE '[0-9a-f]{40}')" = \
          "$(jq -r --arg k "$n" "$JQ_RESOLVE"'. as $B | $B.nodes[$B.nodes.root.inputs[$k] | resolve($B)].locked.rev' "$2")" ] ||
          { echo "own-only: refused $n: flake.nix pin does not match the new lock" >&2; return 1; } ;;
      *$'\n'"$n branch"$'\n'*) ;;
      *) echo "own-only: refused $n: not ours" >&2; return 1 ;;
    esac
  done
  # Each moved input still comes from the same repository, and no node
  # reachable from an unmoved root input changed (a moved root input is the
  # only door a move may come through). Follows edges are skipped: they name a
  # root input, which is checked on its own.
  d=$(jq -r -n --slurpfile a "$1" --slurpfile b "$2" --arg m "$m" "$JQ_RESOLVE"'
    def reach($L): . as $s | ($s + [$s[] | ($L.nodes[.].inputs // {}) | to_entries[] | .value | strings])
      | unique | if length == ($s | length) then . else reach($L) end;
    def src($L; $n): $L.nodes[$n] | [.locked.type, .locked.owner, .locked.repo, .original.type, .original.owner, .original.repo];
    def sub($L; $keep): [$keep[] | $L.nodes.root.inputs[.] | resolve($L)] | reach($L) | map({key: ., value: $L.nodes[.]}) | from_entries;
    $a[0] as $A | $b[0] as $B | ($m | split("\n") | map(select(. != ""))) as $mv
    | ($A.nodes.root.inputs | keys - $mv) as $um
    | ($mv[] | select(src($A; $A.nodes.root.inputs[.] | resolve($A)) != src($B; $B.nodes.root.inputs[.] | resolve($B)))
        | "\(.): destination repository changed"),
      ($um[] | select(sub($A; [.]) != sub($B; [.])) | "\(.): dependency tree changed outside the moved inputs")') || return 2
  [ -z "$d" ] || { echo "own-only: refused ${d%%$'\n'*}" >&2; return 1; }
  # intact's nixpkgs count, once: the count is global, so name the new node.
  d=$(jq -r -n --slurpfile a "$1" --slurpfile b "$2" '
    def np($L): [$L.nodes | to_entries[] | select(.value.locked.repo? == "nixpkgs") | .key];
    if (np($b[0]) | length) > (np($a[0]) | length)
    then (np($b[0]) - np($a[0]) | first // "a nixpkgs node") else empty end') || return 2
  [ -z "$d" ] || { echo "own-only: refused $d: nixpkgs added" >&2; return 1; }
  # The same line count, and each changed line is an allowed url line whose
  # only difference is its 40-hex rev.
  [ "$(wc -l <"$3")" = "$(wc -l <"$4")" ] || { echo "own-only: refused flake.nix: line count changed" >&2; return 1; }
  changed=$(diff --old-line-format= --unchanged-line-format= --new-line-format='%dn
' "$3" "$4"; [ $? -le 1 ]) || return 2
  for ln in $changed; do
    kinds=$(sed -n "${ln}p" "$3" | sed -E 's/[0-9a-f]{40}/R/')
    if [[ $allowed != *" $ln "* ]] || [ "$kinds" != "$(sed -n "${ln}p" "$4" | sed -E 's/[0-9a-f]{40}/R/')" ]; then
      echo "own-only: refused flake.nix: unexpected change at line $ln" >&2
      return 1
    fi
  done
  [ -n "$m" ] || echo "own-only: nothing moved"
  return 0
}

only_nixpkgs() {
  jq -e -n --slurpfile m "$1" --slurpfile p "$2" "$JQ_RESOLVE"'
    $m[0] as $M | $p[0] as $P
    | ($M.nodes.root.inputs.nixpkgs | resolve($M)) as $nm
    | ($P.nodes.root.inputs.nixpkgs | resolve($P)) as $np
    | $nm == $np and (($P | .nodes[$np].locked = $M.nodes[$nm].locked) == $M)' >/dev/null || return 1
  # With a third argument, the PR's changed files: flake.lock and nothing else.
  [ $# -lt 3 ] || [ "$(cat "$3")" = flake.lock ]
}

# The five skip-CI markers are built from parts so the source never holds one.
sanitize() {
  local sp='[[:space:]]+' w1=ski w2=p c=c i=i n=no a=actions re
  local skip="${w1}${w2}" ci="${c}${i}"
  re="\\[[[:space:]]*(${skip}${sp}${ci}|${ci}${sp}${skip}|${n}${sp}${ci}|${skip}${sp}${a}|${a}${sp}${skip})[[:space:]]*\\]"
  sed -E "s/${re}/(skip-ci marker removed)/gI"
}

# Backticks inside a subject are deleted, then it is wrapped, so an @user or
# #123 in an upstream subject cannot link or notify.
quote_subject() {
  local s
  while IFS= read -r s || [ -n "$s" ]; do
    s=${s//\`/}
    printf '`%s`\n' "$s"
  done
}

owner() {
  jq -r '
    . as $f
    | if ($f.branch_exists | not) then "writable "
      elif ($f.pr == null or $f.pr.state != "OPEN") then "writable "
      elif ($f.pr.isDraft | not) then "held PR #\($f.pr.number) is ready for review, not a draft"
      elif $f.pr.author != $f.bot then "held PR #\($f.pr.number) is authored by \($f.pr.author), not \($f.bot)"
      elif ([$f.commits[] | .message | split("\n") | any(. == "Generated by .github/workflows/flake-update.yml.")] | all) then "writable \($f.pr.number)"
      else "held PR #\($f.pr.number) carries a commit this workflow did not write" end' "$1" ||
    die "unreadable owner fixture: $1"
}

# eval-gate's `target<TAB>message` rows as a markdown table; `|` and backticks
# in a message would break a cell.
table() {
  echo '| target | error |'
  echo '|---|---|'
  awk -F'\t' '{ m = $2; gsub(/\|/, "\\|", m); gsub(/`/, "\047", m); printf "| `%s` | %s |\n", $1, m }'
}

nixpkgs_rev() {
  jq -r "$JQ_RESOLVE"'. as $L | ($L.nodes.root.inputs.nixpkgs | resolve($L)) as $n | $L.nodes[$n].locked.rev // ""' "$1" ||
    die "cannot read $1"
}

past_deadline() {
  [ "${PIN_FIX_DEADLINE:-0}" -gt 0 ] && [ "$(date +%s)" -gt "$PIN_FIX_DEADLINE" ]
}

# ---- the default run -------------------------------------------------------

run() {
  local fails=$1 base out table names name probe
  base=${RUNNER_TEMP:?RUNNER_TEMP unset}/base
  out=${PIN_FIX_OUT:?PIN_FIX_OUT unset}
  [ -s "$base/flake.nix" ] && [ -s "$base/flake.lock" ] || die "no baseline in $base"
  [ -r "$fails" ] || die "cannot read $fails"
  mkdir -p "$out"
  : >"$out/moved"
  echo unfixed >"$out/status"
  : >"$out/body.md"

  table=$(nix eval --json -f data/pin-fix.nix) || die "cannot read data/pin-fix.nix"
  local failing
  failing=$(cut -f1 "$fails" | sed 's/^\.#//')

  local -a movable=()
  declare -A m_old=() m_new=() m_ahead=() m_repo=() m_probe=()
  local -a notes=()

  restore() { cp "$base/flake.nix" flake.nix && cp "$base/flake.lock" flake.lock; }

  names=$(jq -r 'keys[]' <<<"$table") || die "bad table"
  for name in $names; do
    probe=$(jq -r --arg n "$name" '.[$n].probe' <<<"$table")
    grep -qxF "$probe" <<<"$failing" || continue
    if past_deadline; then notes+=("- \`$name\`: not tried: deadline"); continue; fi
    local spec o r ref repo old branch new cmp d
    spec=$(url_of "$base/flake.nix" "$name") || { notes+=("- \`$name\`: refused: no github url with a ref in flake.nix"); continue; }
    IFS=/ read -r o r ref <<<"$spec"
    repo="$o/$r"
    old=$(jq -r --arg n "$name" "$JQ_RESOLVE"'. as $L | ($L.nodes.root.inputs[$n] | resolve($L)) as $x | $L.nodes[$x].locked.rev // ""' "$base/flake.lock") || old=""
    [[ $old =~ ^[0-9a-f]{40}$ ]] || { notes+=("- \`$name\`: refused: no 40-hex locked rev in the baseline lock"); continue; }
    [[ $old == "$ref"* ]] || { notes+=("- \`$name\`: refused: url ref \`$ref\` is not a prefix of the locked rev"); continue; }
    branch=$(gh api "repos/$repo" --jq .default_branch 2>/dev/null) || branch=""
    [ -n "$branch" ] || { notes+=("- \`$name\`: refused: could not read the default branch of $repo"); continue; }
    new=$(gh api "repos/$repo/commits/$branch" --jq .sha 2>/dev/null) || new=""
    [[ $new =~ ^[0-9a-f]{40}$ ]] || { notes+=("- \`$name\`: refused: could not resolve $repo@$branch to a sha"); continue; }
    cmp="$out/compare-$name.json"
    gh api "repos/$repo/compare/$old...$new" >"$cmp" 2>/dev/null || { notes+=("- \`$name\`: refused: could not compare $old...$new"); continue; }
    d=$(decide "$o" "$cmp" "$new") || d="refuse unreadable compare JSON"
    case "$d" in
      move*)
        movable+=("$name")
        m_old[$name]=$old m_new[$name]=$new m_repo[$name]=$repo m_probe[$name]=$probe
        m_ahead[$name]=${d##* }
        ;;
      *) notes+=("- \`$name\`: refused: ${d#refuse }") ;;
    esac
  done

  # Apply NAMES to the baseline; with GATE=1 also require the batch to pass.
  apply() {
    local gate=$1 n; shift
    restore || return 1
    for n in "$@"; do
      replace flake.nix "$n" "${m_old[$n]}" "${m_new[$n]}" || return 1
    done
    nix flake lock >&2 || return 1
    local got want
    got=$(moved "$base/flake.lock" flake.lock | sort) || return 1
    want=$(printf '%s\n' "$@" | sort)
    [ "$got" = "$want" ] || { echo "pin-fix: moved set '$got' != '$want'" >&2; return 1; }
    for n in "$@"; do
      intact "$base/flake.lock" flake.lock "$n" ||
        { echo "pin-fix: moving $n changes what it follows, or adds a nixpkgs" >&2; return 1; }
    done
    # 3 = the move applied cleanly and only the gate said no.
    [ "$gate" = 0 ] || "$here/eval-gate.sh" --batch-only || return 3
  }

  local -a final=()
  local m rc
  for m in "${movable[@]}"; do
    if past_deadline; then notes+=("- \`$m\`: not tried: deadline"); continue; fi
    if [ "${#final[@]}" = 0 ]; then
      apply 1 "$m"
      rc=$?
    else
      rc=skip
    fi
    if [ "$rc" = 0 ]; then
      final=("$m")
    elif [ "$rc" = 3 ] &&
      nix path-info --derivation --no-eval-cache ".#${m_probe[$m]}" >/dev/null 2>&1; then
      notes+=("- \`$m\`: moving it fixes \`${m_probe[$m]}\`, but other targets still fail (compare: https://github.com/${m_repo[$m]}/compare/${m_old[$m]}...${m_new[$m]})")
    elif [ "$rc" = 1 ]; then
      notes+=("- \`$m\`: refused: the move could not be applied safely (lock, moved-set or follows check; see the run log)")
    elif [ "$rc" != skip ]; then
      notes+=("- \`$m\`: moving it alone does not make every target evaluate")
    else
      notes+=("- \`$m\`: not tried: \`${final[0]}\` already fixes the batch")
    fi
  done
  if [ "${#final[@]}" = 0 ] && [ "${#movable[@]}" -gt 1 ] && ! past_deadline; then
    if apply 1 "${movable[@]}"; then
      final=("${movable[@]}")
      local -a cur=("${final[@]}") cand
      for m in "${final[@]}"; do
        past_deadline && break
        cand=()
        local c
        for c in "${cur[@]}"; do [ "$c" = "$m" ] || cand+=("$c"); done
        # A single move already failed alone in the loop above.
        [ "${#cand[@]}" -gt 1 ] || continue
        if apply 1 "${cand[@]}"; then cur=("${cand[@]}"); fi
      done
      final=("${cur[@]}")
    else
      notes+=("- all candidates together do not make every target evaluate")
    fi
  fi

  if [ "${#final[@]}" -gt 0 ]; then
    apply 0 "${final[@]}" || { restore; die "could not re-apply the passing moves"; }
    printf '%s\n' "${final[@]}" >"$out/moved"
    echo fixed >"$out/status"
  else
    restore || die "could not restore the baseline"
  fi

  {
    if [ "${#final[@]}" -gt 0 ]; then
      echo "### Proposed pin moves"
      echo
      for m in "${final[@]}"; do
        echo "- \`$m\`: \`${m_old[$m]:0:12}\` -> \`${m_new[$m]:0:12}\`, ${m_ahead[$m]} commit(s) ahead"
        echo "  https://github.com/${m_repo[$m]}/compare/${m_old[$m]}...${m_new[$m]}"
      done
      for m in "${final[@]}"; do
        echo
        echo "#### \`$m\`: commits"
        echo
        jq -r '.commits[:100][] | [.sha[0:7], (.commit.author.name // ""), (.commit.message | split("\n")[0])] | join("\u001f")' "$out/compare-$m.json" |
          while IFS=$'\037' read -r sha au subj; do
            printf -- '- %s %s: %s\n' "$sha" "$(printf '%s' "$au" | quote_subject)" "$(printf '%s' "$subj" | quote_subject)"
          done
      done
    else
      echo "### No pin move proposed"
    fi
    if [ "${#notes[@]}" -gt 0 ]; then
      echo
      echo "### Not moved"
      echo
      printf '%s\n' "${notes[@]}"
    fi
  } | sanitize >"$out/body.md"
}

case "${1:-}" in
  --decide) [ $# = 4 ] || die "usage: --decide OWNER COMPARE_JSON NEW_SHA"; decide "$2" "$3" "$4" ;;
  --select) [ $# = 5 ] || die "usage: --select FACTS_JSON NEW_SHA NOW TABLE_JSON"; select_pin "$2" "$3" "$4" "$5" ;;
  --url-of) [ $# = 3 ] || die "usage: --url-of FLAKE_NIX INPUT"; url_of "$2" "$3" ;;
  --replace) [ $# = 5 ] || die "usage: --replace FLAKE_NIX INPUT OLD_SHA NEW_SHA"; replace "$2" "$3" "$4" "$5" ;;
  --moved)
    [ $# = 3 ] || die "usage: --moved BASE_LOCK NEW_LOCK"
    moved "$2" "$3"
    ;;
  --only-nixpkgs)
    { [ $# = 3 ] || [ $# = 4 ]; } || die "usage: --only-nixpkgs MAIN_LOCK PR_LOCK [FILES]"
    shift
    only_nixpkgs "$@"
    ;;
  --intact) [ $# = 4 ] || die "usage: --intact BASE_LOCK NEW_LOCK INPUT"; intact "$2" "$3" "$4" ;;
  --own) [ $# = 4 ] || die "usage: --own LOCK FLAKE_NIX OWNER"; own "$2" "$3" "$4" ;;
  --own-only)
    [ $# = 6 ] || die "usage: --own-only BASE_LOCK NEW_LOCK BASE_FLAKE NEW_FLAKE OWNER"
    own_only "$2" "$3" "$4" "$5" "$6"
    ;;
  --sanitize) sanitize ;;
  --quote-subject) quote_subject ;;
  --table) table ;;
  --nixpkgs-rev) [ $# = 2 ] || die "usage: --nixpkgs-rev LOCK"; nixpkgs_rev "$2" ;;
  --owner) [ $# = 2 ] || die "usage: --owner FIXTURE_JSON"; owner "$2" ;;
  -*) die "unknown mode $1" ;;
  "") die "usage: see the header" ;;
  *) run "$1" ;;
esac
