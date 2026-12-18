#!/usr/bin/env bash
# Every number in the README that is derived from this repository.
#
#   readme-counts.sh --check   compare, and fail on drift          (pull requests)
#   readme-counts.sh --fix     rewrite the README to agree         (the Omarchy bump)
#
# ## Why this exists
#
# Adopting Omarchy 4.0.3 hit three separate count drifts in one bump -- the
# command count (431 -> 444), and two numbers in the same paragraph that were
# NOT checked and had been wrong for some time (24 -> 32 scripts, "Ten" -> Six
# replaced). Each failed the build. None of them needed a human to decide
# anything: a count has exactly one correct value, derivable from the repo.
#
# Asking a person to type it, and failing the release until they do, is asking
# them to be a calculator. So on a bump these are APPLIED, and the diff is
# what gets reviewed. Decisions -- is this new Install row an app? -- are a
# different thing and stay a checklist (see data/menu-exceptions.nix).
#
# ## Why no marker comments
#
# The obvious design is <!--n:commands-->444<!--/n--> spans. This uses a table
# of patterns instead: the README stays readable in raw form, and adding a
# number is still one entry here rather than a new grep in a workflow -- which
# is the actual complaint. Markers remain the answer if a number ever appears
# somewhere a pattern cannot describe.
#
# ## The rule this file must never break
#
# --fix propagates a WRONG DERIVATION confidently: get a computation wrong and
# the README is silently rewritten to agree with it. So every quantity must
# REFUSE rather than fix when it cannot be computed, and every pattern must
# refuse when it matches nothing. A check that cannot fail is worse than no
# check; an auto-fixer that cannot refuse is worse than a check.
set -uo pipefail

mode=${1:-}
case "$mode" in
  --check | --fix) ;;
  *)
    echo "usage: $0 --check | --fix" >&2
    exit 2
    ;;
esac

root=$(cd "$(dirname "$0")/../.." && pwd)
readme="$root/README.md"
omarchy=${OMARCHY_TREE:-$root/result}

[ -f "$readme" ] || { echo "no README at $readme" >&2; exit 1; }
[ -d "$omarchy/share/omarchy/bin" ] || {
  echo "no omarchy tree at $omarchy -- build it first:" >&2
  echo "  nix build .#omarchy --out-link result" >&2
  echo "or set OMARCHY_TREE to one." >&2
  exit 1
}

fail=0
changed=0
report=""

# A quantity: a name, its value, and a sed expression that finds it in the
# README with the value as \1. Both halves refuse on their own.
# Quantities whose fix legitimately rewrites a number another quantity checks.
# A pair declares itself here, naming its partner, so "writes more than it
# reads" can be an error for everyone else (#1021).
paired=" pacman-scripts:pacman-scripts-of"
paired="$paired apps-untouched:apps-untouched-of"
paired="$paired apps-indexed:apps-indexed-of"
paired="$paired apps-total:apps-row-nixpkgs,apps-row-modules,apps-row-ours,apps-row-unavailable "

quantity() {
  local name=$1 value=$2 find=$3 repl=$4
  local current

  # A fix that rewrites more numbers than its check captures leaves some
  # number written and never compared -- which drifts with main green and is
  # invisible by construction (#831, #1021). Counted here, where both
  # patterns are already in hand, rather than by re-parsing this file.
  #
  # The (...) spans are STRIPPED before counting writes: they are preserved
  # through \1, not rewritten. The first audit of this file skipped that and
  # reported two false positives, which is how a guard earns being switched
  # off.
  local reads writes lhs
  reads=$(grep -oF '(' <<<"$find" | wc -l)
  lhs=${repl#s/}; lhs=${lhs%%/*}
  while [[ $lhs == *'('*')'* ]]; do lhs="${lhs%%(*}${lhs#*)}"; done
  writes=$(grep -oE '\[0-9\]\+|\[a-z\]\+' <<<"$lhs" | wc -l)
  if [ "$writes" -gt "$reads" ] && [ "$writes" -gt 1 ] && [[ $paired != *" $name:"* ]]; then
    echo "::error::$name: its fix rewrites $writes numbers, its check reads $reads." >&2
    echo "::error::  Every number --fix can write, --check must be able to read," >&2
    echo "::error::  or it drifts with main green. Give each number its own" >&2
    echo "::error::  quantity, as pacman-scripts-of does -- or, if a sibling" >&2
    echo "::error::  already checks it, declare the pair in \$paired." >&2
    fail=1
    return
  fi

  if [ -z "$value" ] || [ "$value" = "0" ]; then
    echo "::error::$name computed as '${value:-empty}' -- refusing to check or fix" >&2
    fail=1
    return
  fi

  current=$(sed -nE "s/$find/\1/p" "$readme" | sed -n 1p)
  if [ -z "$current" ]; then
    echo "::error::$name: nothing in $(basename "$readme") matches its pattern" >&2
    echo "::error::  the wording moved, or the pattern is wrong. Not guessing." >&2
    fail=1
    return
  fi

  if [ "$current" = "$value" ]; then
    report="$report  $name: $value\n"
    return
  fi

  if [ "$mode" = "--check" ]; then
    echo "::error::$name: $(basename "$readme") says $current, the repository says $value" >&2
    fail=1
  else
    # $repl is already a complete sed expression. Wrapping it in another
    # s/.../ produced `s/s/...`, which sed rejected -- and the first version
    # of this function ignored sed's exit status, so it printed "(fixed)" and
    # "README.md updated." while changing nothing at all. An auto-fixer that
    # reports success on failure is worse than no auto-fixer: the next run of
    # --check contradicts it, and the person reading the bump believes the
    # first one.
    #
    # So: run it, and PROVE the file moved. Comparing before and after is the
    # only claim worth making here, because sed exits 0 for a pattern that
    # matched nothing.
    local before after
    before=$(cksum < "$readme")
    if ! sed -i -E "$repl" "$readme"; then
      echo "::error::$name: sed refused the replacement expression" >&2
      fail=1
      return
    fi
    after=$(cksum < "$readme")
    if [ "$before" = "$after" ]; then
      echo "::error::$name: the replacement changed nothing -- its pattern" >&2
      echo "::error::  found the number but could not rewrite it." >&2
      fail=1
      return
    fi
    report="$report  $name: $current -> $value  (fixed)\n"
    changed=1
  fi
}

# ---- the quantities ---------------------------------------------------------

commands=$("$omarchy/bin/omarchy" commands --check 2>/dev/null |
  grep -oE '[0-9]+ commands' | grep -oE '[0-9]+' | sed -n 1p)

# The app counts, using the expression build.yml already had -- verbatim, so
# the two cannot drift apart while both exist. The field names are the
# load-bearing part: `x ? option` for the ones that are NixOS modules and
# `x ? unavailable` for the ones with no equivalent. Guessing them (`module`,
# `unavailable or false`) yields zero and an unbound variable, which is how
# this was caught here rather than in a README nobody re-read.
eval "$(cd "$root" && nix eval --raw --impure --expr '
  let lib = (builtins.getFlake (toString ./.)).inputs.nixpkgs.lib;
      a = import ./data/apps.nix;
      c = f: toString (lib.length (lib.attrNames (lib.filterAttrs f a)));
  in "a_total=" + toString (lib.length (lib.attrNames a))
   + " a_mod=" + c (_: x: x ? option)
   + " a_ours=" + c (_: x: x.ours or false)
   + " a_un=" + c (_: x: x ? unavailable)
' 2>/dev/null)"
a_total=${a_total:-}
a_mod=${a_mod:-}
a_ours=${a_ours:-}
a_un=${a_un:-}
if [ -n "$a_total" ] && [ -n "$a_mod" ] && [ -n "$a_ours" ] && [ -n "$a_un" ]; then
  a_nixpkgs=$((a_total - a_mod - a_ours - a_un))
  # "never touch this repo" is the nixpkgs ones plus the module-backed ones:
  # both come from upstream nixpkgs, neither is built here.
  a_untouched=$((a_nixpkgs + a_mod))
  # Everything with a nixpkgs equivalent -- the search index cannot carry the
  # ones that have none, which is what the sentence itself says.
  a_indexed=$((a_total - a_un))
else
  a_nixpkgs=""
  a_untouched=""
  a_indexed=""
fi

# One archive serves every pinned input this script reads: the upstream
# Omarchy tree below and nix-skills further down.
archive_json=""
if [ -z "${OMARCHY_SRC_TREE:-}" ] || [ -z "${NIX_SKILLS_TREE:-}" ]; then
  archive_json=$(nix flake archive --json --no-write-lock-file "$root" 2>/dev/null)
fi
omarchy_src=${OMARCHY_SRC_TREE:-$(jq -r '.inputs.omarchy.path // empty' <<<"$archive_json" 2>/dev/null)}

# mktemp, not a fixed /tmp name: two of the four self-hosted runners share a
# machine, so two jobs writing /tmp/rc-pac.txt at once would read each other's
# half-written file and disagree about a number neither computed.
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
ls "$root/pkgs/omarchy/nix-bin" 2>/dev/null | sort > "$tmp/nixbin"
# Upstream's bin, not the built tree: the built tree holds our replacements,
# and whether their comments say "pacman" is not evidence of anything (#1140, #1142).
if [ -d "$omarchy_src/bin" ]; then
  grep -rlE '\b(pacman|yay)\b' "$omarchy_src/bin" |
    xargs -r -n1 basename | sort > "$tmp/pac"
  pac=$(wc -l < "$tmp/pac")
  up_scripts=$(find "$omarchy_src/bin" -maxdepth 1 -type f | wc -l)
  repl_n=$(comm -12 "$tmp/pac" "$tmp/nixbin" | wc -l)
else
  echo "::error::pacman-scripts, pacman-replaced: no upstream omarchy tree at '${omarchy_src:-empty}' -- refusing" >&2
  fail=1
  pac=""
  up_scripts=""
  repl_n=""
fi

# The numbers the README spells as words.
word_for() {
  case "$1" in
    1) echo One ;; 2) echo Two ;; 3) echo Three ;; 4) echo Four ;;
    5) echo Five ;; 6) echo Six ;; 7) echo Seven ;; 8) echo Eight ;;
    9) echo Nine ;; 10) echo Ten ;; 11) echo Eleven ;; 12) echo Twelve ;;
    13) echo Thirteen ;; 14) echo Fourteen ;; 15) echo Fifteen ;;
    16) echo Sixteen ;; 17) echo Seventeen ;; 18) echo Eighteen ;;
    19) echo Nineteen ;; 20) echo Twenty ;; 21) echo Twenty-one ;;
    22) echo Twenty-two ;; 23) echo Twenty-three ;; 24) echo Twenty-four ;;
    25) echo Twenty-five ;; 26) echo Twenty-six ;;
    *) echo "" ;;
  esac
}
repl_word=$(word_for "$repl_n")

# The skills, counted from what actually SHIPS rather than from the source
# directory: diagnose-crash is upstream's, patched in place, so it has no
# directory under pkgs/omarchy/skills and a count of that directory is one
# short. Every skill is a SKILL.md in the built package, which is also the
# thing the agents read.
#
# Added because this number drifted and nothing noticed: nixos-android shipped
# with #459, the README went on saying twelve and listing twelve, and the miss
# survived until somebody read the directory beside the table. The skill SET is
# checked in CI; the sentence about it was not.
# -L, because $omarchy is usually the `result` SYMLINK and find does not
# follow one without it -- it returns zero, the count comes out empty, and the
# script refuses rather than reporting a wrong number. Which is the guard
# working, but it cost a run to see.
skills=$(find -L "$omarchy" -name SKILL.md 2>/dev/null | wc -l)
skills_cap=$(word_for "$skills")
skills_word=$(printf '%s' "$skills_cap" | tr '[:upper:]' '[:lower:]')

# The INPUT's skills, counted rather than stated (#888). nix-skills is its own
# repository and moves on its own: it was six when this was specified and eight
# by the time it was written, with nix-darwin landing mid-plan. A number typed
# into five pages would have been wrong within the week -- section 4's
# hand-maintained list, with somebody else's release cadence behind it.
#
# NIX_SKILLS_TREE for a caller that already has the tree, else the pinned
# input's own path, the same shape OMARCHY_TREE has above.
nix_skills_tree=${NIX_SKILLS_TREE:-}
if [ -z "$nix_skills_tree" ]; then
  # `nix eval "$root#inputs.nix-skills"` does NOT work: a flake ref after `#`
  # selects an OUTPUT, and inputs are not outputs. `flake archive` is the one
  # command that prints an input's realised store path.
  nix_skills_tree=$(jq -r '.inputs["nix-skills"].path // empty' <<<"$archive_json" 2>/dev/null)
fi
nix_skills=$(
  if [ -n "$nix_skills_tree" ] && [ -f "$nix_skills_tree/skills.json" ]; then
    jq 'if type == "array" then length else (.skills // .) | length end' \
      "$nix_skills_tree/skills.json" 2>/dev/null
  fi
)
if [ -z "$nix_skills" ] || [ "$nix_skills" -lt 1 ] 2>/dev/null; then
  echo "::error::nix-skills count came out as '${nix_skills:-empty}' -- refusing" >&2
  echo "  set NIX_SKILLS_TREE to the input's tree, or run from a flake that locks it." >&2
  fail=1
  nix_skills=0
fi
nix_skills_word=$(printf '%s' "$(word_for "$nix_skills")" | tr '[:upper:]' '[:lower:]')

# The installer's question count (#557), which the README stated twice with two
# different numbers and nothing checking either. The authority is
# validate_answers in installer/install.sh: the answers a full install REQUIRES
# -- device, encrypt, hostname, username, password, timezone, keymap -- are
# exactly the questions the wizard exists to ask. Counted from the required-key
# guards (`[ -n "$var" ] || problems+=`), deduplicated because the --host branch
# repeats the password guard. The optional recovery passphrase and the two
# confirmations are not answers the machine needs, and are not counted.
questions=$(grep -oE '\[ -n "\$[a-z_]+" \] \|\| problems' "$root/installer/install.sh" |
  sort -u | wc -l)
questions_word=$(word_for "$questions" | tr '[:upper:]' '[:lower:]')

# The default plugins, read as text from the one attrset that declares them:
# evaluating it would cost a Home Manager evaluation (#856). Fewer than five
# means the block moved, not that nixarchy stopped shipping plugins.
plugins_block=$(awk '/^      defaultPluginSet = \{/{f=1} f; f && /^      \};/{exit}' "$root/modules/home.nix")
p_total=$(grep -c 'id = "' <<<"$plugins_block" || true)
# `gate =` may end its line: nixfmt moves a long expression to the next one (#1238).
p_gated=$(grep -cE 'gate =( |$)' <<<"$plugins_block" || true)
if [ "$p_total" -lt 5 ]; then
  echo "::error::default-plugins: found $p_total ids under 'defaultPluginSet = {' in modules/home.nix -- the block moved; refusing" >&2
  fail=1
  p_total=0
fi
p_word=$(word_for "$p_total")
p_on_word=$(word_for "$((p_total - p_gated))" | tr '[:upper:]' '[:lower:]')
p_gated_word=$(word_for "$p_gated" | tr '[:upper:]' '[:lower:]')

quantity "commands" "$commands" \
  '.*\*\*([0-9]+) shell commands\*\*.*' \
  's/\*\*[0-9]+ shell commands\*\*/**'"$commands"' shell commands**/'
quantity "subcommands" "$commands" \
  '.*all ([0-9]+) subcommands.*' \
  's/all [0-9]+ subcommands/all '"$commands"' subcommands/'
quantity "commands-through" "$commands" \
  ".*Omarchy's ([0-9]+) *\|.*" \
  "s/Omarchy's [0-9]+ \|/Omarchy's $commands |/"
quantity "commands-upstream" "$commands" \
  '.*Upstream.s ([0-9]+) commands.*' \
  's/Upstream.s [0-9]+ commands/Upstream'"'"'s '"$commands"' commands/'
quantity "pacman-scripts" "$pac" \
  '.*\*\*([0-9]+) of [0-9]+ scripts\*\*.*' \
  's/\*\*[0-9]+ of [0-9]+ scripts\*\*/**'"$pac"' of '"$up_scripts"' scripts**/'
# The SECOND number on that line, which had no entry of its own and so was
# rewritten by --fix and never compared by --check (#831). README said 445 in
# four places and 444 here, through every pull request, and nothing could go
# red: the pattern above captures only the first number. One quantity per
# number is the rule the rest of this file already follows.
# Upstream's script count, deliberately not $commands: 444 here against 445
# commands we ship elsewhere is two populations, not drift (#1142).
quantity "pacman-scripts-of" "$up_scripts" \
  '.*\*\*[0-9]+ of ([0-9]+) scripts\*\*.*' \
  's/\*\*([0-9]+) of [0-9]+ scripts\*\*/**\1 of '"$up_scripts"' scripts**/'
quantity "pacman-replaced" "$repl_word" \
  '^(Six|Seven|Eight|Nine|Ten|Eleven|Twelve) of those are replaced.*' \
  's/^(Six|Seven|Eight|Nine|Ten|Eleven|Twelve) of those are replaced/'"$repl_word"' of those are replaced/'
quantity "skills" "$skills_word" \
  '^So (twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|twenty-one|twenty-two|twenty-three|twenty-four|twenty-five|twenty-six) skills ship here instead[,:].*$' \
  's/^So (twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|twenty-one|twenty-two|twenty-three|twenty-four|twenty-five|twenty-six) skills ship here instead/So '"$skills_word"' skills ship here instead/'
# One per place that states it, so a page that drifts is named rather than a
# number merely being wrong somewhere (#888).
quantity "nix-skills-readme" "$nix_skills_word" \
  '.*with ([a-z]+) Nix skills beside them:$' \
  's/with [a-z]+ Nix skills beside them:/with '"$nix_skills_word"' Nix skills beside them:/'
readme_saved2=$readme
readme="$root/docs/index.md"
quantity "nix-skills-index" "$nix_skills_word" \
  '.*and ([a-z]+) Nix skills beside them\.$' \
  's/and [a-z]+ Nix skills beside them\./and '"$nix_skills_word"' Nix skills beside them./'
readme="$root/docs/manual/ai.md"
quantity "nix-skills-manual-ai" "$nix_skills_word" \
  '.*and ([a-z]+) Nix skills beside them:$' \
  's/and [a-z]+ Nix skills beside them:/and '"$nix_skills_word"' Nix skills beside them:/'
readme="$root/docs/llms.txt"
quantity "nix-skills-llms-front" "$nix_skills_word" \
  '.*alongside ([a-z]+) Nix skills from nix-skills.*' \
  's/alongside [a-z]+ Nix skills from nix-skills/alongside '"$nix_skills_word"' Nix skills from nix-skills/'
quantity "nix-skills-llms-manual" "$nix_skills_word" \
  '.*NixOS agent skills and ([a-z]+) Nix skills.*' \
  's/NixOS agent skills and [a-z]+ Nix skills/NixOS agent skills and '"$nix_skills_word"' Nix skills/'
readme=$readme_saved2

quantity "apps-total" "$a_total" \
  '.*\| ([0-9]+) apps in the selection \|.*' \
  "s/\| [0-9]+ apps in the selection \| [0-9]+ from nixpkgs, [0-9]+ as NixOS modules, [0-9]+ built here, [0-9]+ with no equivalent \|/| $a_total apps in the selection | $a_nixpkgs from nixpkgs, $a_mod as NixOS modules, $a_ours built here, $a_un with no equivalent |/"
# The other FOUR numbers on that line. apps-total's pattern captures only the
# first, so --fix rewrote all five and --check compared one; the row said
# "6 as NixOS modules" against a repository that said 7, on main, through
# every pull request, and nothing could go red (#1021). The apps-other-*
# quantities are green because they are anchored to the PROSE paragraph lower
# in the same file -- two statements of one number, one guarded.
#
# One quantity per number, which is the rule line 285 already states.
quantity "apps-row-nixpkgs" "$a_nixpkgs" \
  '.*\| [0-9]+ apps in the selection \| ([0-9]+) from nixpkgs.*' \
  "s/(\| [0-9]+ apps in the selection \| )[0-9]+ from nixpkgs/\\1$a_nixpkgs from nixpkgs/"
quantity "apps-row-modules" "$a_mod" \
  '.*apps in the selection \|.*, ([0-9]+) as NixOS modules.*' \
  "s/, [0-9]+ as NixOS modules/, $a_mod as NixOS modules/"
quantity "apps-row-ours" "$a_ours" \
  '.*apps in the selection \|.*, ([0-9]+) built here.*' \
  "s/, [0-9]+ built here/, $a_ours built here/"
quantity "apps-row-unavailable" "$a_un" \
  '.*apps in the selection \|.*, ([0-9]+) with no equivalent.*' \
  "s/, [0-9]+ with no equivalent/, $a_un with no equivalent/"
quantity "apps-untouched" "$a_untouched" \
  '.*\*\*([0-9]+) of the [0-9]+ apps never touch this repo\.\*\*.*' \
  "s/\*\*[0-9]+ of the [0-9]+ apps never touch this repo\.\*\*/**$a_untouched of the $a_total apps never touch this repo.**/"
# The second number, in the shape pacman-scripts-of already uses: the find
# captures it, the repl keeps the first through \1. Proven unguarded before
# this was written -- changing 68 to 99 in that line left --check at exit 0.
quantity "apps-untouched-of" "$a_total" \
  '.*\*\*[0-9]+ of the ([0-9]+) apps never touch this repo\.\*\*.*' \
  "s/\*\*([0-9]+) of the [0-9]+ apps never touch this repo\.\*\*/**\\1 of the $a_total apps never touch this repo.**/"
# The two figures #363 warned about: derived numbers sitting in PROSE, which
# nothing asserted and which therefore went stale silently. That is the exact
# trap this script exists for -- prose beside a checked number is the most
# convincing place for a wrong number to live -- so they become quantities
# rather than being hand-patched and left to rot again.
#
# "N applications are selectable that way" is the whole catalogue, not the
# menu-mapped subset: git history has it moving 56 -> 60 when #337 added four
# apps, in step with the total.
quantity "apps-selectable" "$a_total" \
  '.*\*\*([0-9]+) applications\*\* are selectable.*' \
  "s/\*\*[0-9]+ applications\*\* are selectable/**$a_total applications** are selectable/"
# "N of the M apps" in the search-index sentence, whose own parenthetical
# states the rule: the ones with no nixpkgs equivalent cannot be indexed.
quantity "apps-indexed" "$a_indexed" \
  '.*and ([0-9]+) of the [0-9]+ apps.*' \
  "s/and [0-9]+ of the [0-9]+ apps/and $a_indexed of the $a_total apps/"
quantity "apps-indexed-of" "$a_total" \
  '.*and [0-9]+ of the ([0-9]+) apps.*' \
  "s/and ([0-9]+) of the [0-9]+ apps/and \\1 of the $a_total apps/"
quantity "apps-nixpkgs-row" "$a_untouched" \
  '.*\| nixpkgs \(([0-9]+) of [0-9]+ apps\) \|.*' \
  "s/\| nixpkgs \([0-9]+ of [0-9]+ apps\) \|/| nixpkgs ($a_untouched of $a_total apps) |/"
quantity "apps-menu-sentence" "$a_total" \
  '^The ([0-9]+) apps in the selection are the ones.*' \
  "s/^The [0-9]+ apps in the selection are the ones/The $a_total apps in the selection are the ones/"
# The same number in two sentences, so each gets its own pattern: quantity
# compares only the FIRST match, and one pattern over both lines would report
# calm while the second line disagreed -- which is #557 verbatim.
quantity "installer-questions" "$questions_word" \
  '.*bootable ISO, (five|six|seven|eight|nine|ten) questions.*' \
  's/bootable ISO, (five|six|seven|eight|nine|ten) questions/bootable ISO, '"$questions_word"' questions/'
quantity "installer-questions-iso" "$questions_word" \
  '.*and answer (five|six|seven|eight|nine|ten) questions.*' \
  's/and answer (five|six|seven|eight|nine|ten) questions/and answer '"$questions_word"' questions/'

# The docs state the skill count too, and #506 is what happens when only the
# README is guarded: nixos-android shipped, the README moved to thirteen, and
# docs/llms.txt and docs/manual/ai.md went on saying ten and twelve. quantity
# reads the $readme global, so point it at each docs file in turn.
readme_saved=$readme
readme="$root/docs/llms.txt"
quantity "skills-llms" "$skills_cap" \
  '^- (Ten|Eleven|Twelve|Thirteen|Fourteen|Fifteen|Sixteen|Seventeen|Eighteen|Nineteen|Twenty|Twenty-one|Twenty-two|Twenty-three|Twenty-four|Twenty-five|Twenty-six) AI agent skills written.*' \
  's/^- (Ten|Eleven|Twelve|Thirteen|Fourteen|Fifteen|Sixteen|Seventeen|Eighteen|Nineteen|Twenty|Twenty-one|Twenty-two|Twenty-three|Twenty-four|Twenty-five|Twenty-six) AI agent skills written/- '"$skills_cap"' AI agent skills written/'
quantity "skills-llms-manual" "$skills_word" \
  '.*the (ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|twenty-one|twenty-two|twenty-three|twenty-four|twenty-five|twenty-six) NixOS agent skills.*' \
  's/the (ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|twenty-one|twenty-two|twenty-three|twenty-four|twenty-five|twenty-six) NixOS agent skills/the '"$skills_word"' NixOS agent skills/'
readme="$root/docs/manual/ai.md"
quantity "skills-manual-ai" "$skills_word" \
  '^(ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|twenty-one|twenty-two|twenty-three|twenty-four|twenty-five|twenty-six) skills instead of upstream.s few[,:].*$' \
  's/^(ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|twenty-one|twenty-two|twenty-three|twenty-four|twenty-five|twenty-six) skills instead of/'"$skills_word"' skills instead of/'
# The manual's front page said "thirteen" for three skills' worth of releases
# (#664) -- the fourth copy of this number, and the only one nothing read.
readme="$root/docs/index.md"
quantity "skills-index" "$skills_word" \
  '.*nixarchy ships (ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|twenty-one|twenty-two|twenty-three|twenty-four|twenty-five|twenty-six), written for NixOS.*' \
  's/nixarchy ships (ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|twenty-one|twenty-two|twenty-three|twenty-four|twenty-five|twenty-six), written for NixOS/nixarchy ships '"$skills_word"', written for NixOS/'

# The app total, stated in four more places. It drifted to 56, 59 and 64 while
# the README's checked copies said 66 -- the same #506 shape, for apps.
readme="$root/docs/index.md"
quantity "apps-index" "$a_total" \
  '.*The app selection carries ([0-9]+) applications\..*' \
  "s/The app selection carries [0-9]+ applications\./The app selection carries $a_total applications./"
readme="$root/docs/manual/getting-started.md"
quantity "apps-getting-started" "$a_total" \
  '.*The app selection carries ([0-9]+) applications\..*' \
  "s/The app selection carries [0-9]+ applications\./The app selection carries $a_total applications./"
readme="$root/docs/manual/the-iso.md"
quantity "apps-iso" "$a_total" \
  '.*The ([0-9]+) selectable apps are the exception.*' \
  "s/The [0-9]+ selectable apps are the exception/The $a_total selectable apps are the exception/"
# The breakdown drifted as a whole -- the total and three of its parts at once
# -- so each number is its own quantity, one per line of the paragraph.
readme="$root/docs/manual/other-packages.md"
quantity "apps-other-total" "$a_total" \
  '^not list\. There are ([0-9]+) apps in total:$' \
  "s/^not list\. There are [0-9]+ apps in total:$/not list. There are $a_total apps in total:/"
quantity "apps-other-nixpkgs" "$a_nixpkgs" \
  '^([0-9]+) are plain nixpkgs packages,$' \
  "s/^[0-9]+ are plain nixpkgs packages,$/$a_nixpkgs are plain nixpkgs packages,/"
quantity "apps-other-modules" "$a_mod" \
  '^([0-9]+) are NixOS modules,$' \
  "s/^[0-9]+ are NixOS modules,$/$a_mod are NixOS modules,/"
quantity "apps-other-ours" "$a_ours" \
  '^([0-9]+) are built by nixarchy itself.*' \
  "s/^[0-9]+ are built by nixarchy itself/$a_ours are built by nixarchy itself/"
quantity "apps-other-unavailable" "$a_un" \
  '^and ([0-9]+) have no equivalent and say so in the menu\.$' \
  "s/^and [0-9]+ have no equivalent and say so in the menu\.$/and $a_un have no equivalent and say so in the menu./"
# Eight plugins ship; some turn on only with their feature. Each word is
# captured separately because quantity reads \1. Which plugins they are is
# the lint step "Every default plugin has a row in the manual".
readme="$root/docs/index.md"
dp='ship by default: '
quantity "default-plugins" "$p_word" \
  "^([A-Z][a-z]+) ${dp}[a-z]+ are always on, [a-z]+ turn on.*" \
  "s/^[A-Z][a-z]+ ${dp}/$p_word ${dp}/"
quantity "default-plugins-on" "$p_on_word" \
  "^[A-Z][a-z]+ ${dp}([a-z]+) are always on, [a-z]+ turn on.*" \
  "s/^([A-Z][a-z]+ ${dp})[a-z]+ are always on/\1$p_on_word are always on/"
quantity "default-plugins-gated" "$p_gated_word" \
  "^[A-Z][a-z]+ ${dp}[a-z]+ are always on, ([a-z]+) turn on.*" \
  "s/(are always on, )[a-z]+ turn on/\1$p_gated_word turn on/"
# Deliberately NOT a quantity: the search index's row count (README, "about
# 137,000 rows"). modules/apps.nix builds the index on each machine from its own
# options.json and nixpkgs, so no exact figure is true of every machine, and
# deriving one here would mean evaluating one. The prose rounds instead (#856).
readme=$readme_saved

# The count says a number moved; this says which skill a table forgot. Every
# skill that ships must have a row in each table that lists them all -- the
# README's and docs/manual/ai.md's. Check-only in both modes: writing a row's
# prose is a decision, not a calculation.
skill_names=$(find -L "$omarchy" -name SKILL.md -printf '%h\n' 2>/dev/null |
  sed 's|.*/||' | sort)
if [ -z "$skill_names" ]; then
  echo "::error::skill-rows: no SKILL.md in the built tree -- refusing" >&2
  fail=1
fi
# A row may name a renamed skill under both pins' names, `new` / `old` (#1896).
has_row() { grep -qE "^\| (\*\*)?(\`[a-z0-9-]+\` / )*\`$1\`" "$2"; }
row_case=$(mktemp)
printf '%s\n' '| **`omarchy-x` / `x`** | renamed |' >"$row_case"
if ! has_row omarchy-x "$row_case" || ! has_row x "$row_case" || has_row y "$row_case"; then
  echo "::error::skill-rows: the row matcher's self-check failed -- refusing" >&2
  fail=1
fi
rm -f "$row_case"
for f in "$readme" "$root/docs/manual/ai.md"; do
  for s in $skill_names; do
    if ! has_row "$s" "$f"; then
      echo "::error::skill-rows: $(basename "$f") has no table row for \`$s\`" >&2
      fail=1
    fi
  done
done

# The same, for the input's skills, which have one table (docs/manual/ai.md).
# The count above says the number moved; this says which one the table forgot
# -- and it is the only thing standing between a hand-written table and
# somebody else's release cadence (#888).
nix_skill_names=$(jq -r '.[]' "$nix_skills_tree/skills.json" 2>/dev/null | sort)
# An empty list here would pass silently, which is the whole of section 4. The
# count above is already derived from this file, so disagreement means the jq
# read something other than the list of names.
if [ "$(printf '%s\n' "$nix_skill_names" | grep -c .)" -ne "$nix_skills" ]; then
  echo "::error::nix-skills-rows: read $(printf '%s\n' "$nix_skill_names" | grep -c .) names but counted $nix_skills -- refusing" >&2
  fail=1
fi
for s in $nix_skill_names; do
  if ! grep -qE "^\| \`$s\`" "$root/docs/manual/ai.md"; then
    echo "::error::nix-skills-rows: ai.md has no table row for \`$s\`" >&2
    fail=1
  fi
done

# docs/llms.txt's one-line plugins summary, against the manual's table (#917).
#
# build.yml already checks that every default plugin has a ROW in
# docs/manual/plugins.md. Nothing checked the sentence an LLM reads first, so
# it went stale silently every time a default was added: at the time this was
# written it still said "ai-mirror coming" -- which the table had as on by
# default -- and named neither the Plugin Browser nor Dev environments.
#
# By DISPLAY NAME rather than by id, because the sentence is prose and the ids
# are not in it. The names come from the table's own first column, so there is
# no second list here to maintain; a row added to the manual makes this fail
# until the summary names it too.
#
# It lives here rather than in build.yml because that is a workflow edit, and
# this script is already run by the step that would have carried it.
llms_plugins=$(grep -m1 "the shell panels nixarchy ships" "$root/docs/llms.txt" || true)
if [ -z "$llms_plugins" ]; then
  echo "::error::llms-plugins: no \"the shell panels nixarchy ships\" line in docs/llms.txt -- refusing" >&2
  fail=1
else
  plugin_named=0
  # Only rows carrying an id marker: Voice has no plugin yet and no marker.
  while IFS= read -r row; do
    name=${row#*[}
    name=${name%%]*}
    plugin_named=$((plugin_named + 1))
    printf '%s' "$llms_plugins" | grep -qiF -- "$name" || {
      echo "::error::llms-plugins: docs/llms.txt's plugins line does not name \"$name\"" >&2
      fail=1
    }
  done < <(grep -E '^\| \[.*<!-- [a-z][a-z.-]+ -->' "$root/docs/manual/plugins.md")
  if [ "$plugin_named" -lt 5 ]; then
    echo "::error::llms-plugins: only $plugin_named plugin rows found in the manual -- the table moved; refusing" >&2
    fail=1
  fi
fi

# A floor. Thirty-six quantities are declared above; a run that checked fewer
# means something stopped matching and this reported calm about numbers it
# never looked at.
checked=$(printf '%b' "$report" | grep -c .)
if [ "$fail" -eq 0 ] && [ "$checked" -lt 36 ]; then
  echo "::error::only $checked of 36 quantities were accounted for" >&2
  fail=1
fi

printf '%b' "$report"
if [ "$mode" = "--fix" ] && [ "$changed" -eq 1 ]; then
  echo "README.md updated."
fi
exit "$fail"
