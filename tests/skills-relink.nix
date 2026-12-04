{ pkgs }:
# #888: the agent-skills relink, driven as a command against a fake home.
#
# It used to be a loop inside home.nix's activation, where no check could reach
# it -- so whether every agent on the machine sees its skills was decided by
# code nothing ran. This is that code, as a package, with a HOME it is safe to
# ruin.
#
let
  testLib = import ./lib.nix { };
  relink = pkgs.callPackage ../pkgs/skills-relink.nix { };

  # Store-shaped targets exercise the old broad cleanup rule on upgrade.
  skillTree =
    name: dirs:
    pkgs.runCommand name { } ''
      for dir in ${builtins.concatStringsSep " " dirs}; do
        mkdir -p "$out/$dir"
        echo "$dir" > "$out/$dir/SKILL.md"
      done
    '';
  ownTree = skillTree "own-skills" [
    "agents/skills/nixos"
    "agents/skills/devenv"
    "agents/skills/microvm-sandbox"
  ];
  inputTree = skillTree "input-skills" [
    "share/nix-skills/nix-language"
    "share/nix-skills/devenv-project"
    # Same name as one of ours, deliberately: the sharpest collision, and the
    # only one `ln -sfn` would actually silently win, since it replaces a
    # SYMLINK where it merely descends into a real directory.
    "share/nix-skills/nixos"
  ];
in
pkgs.runCommand "nixarchy-skills-relink" { nativeBuildInputs = [ pkgs.coreutils ]; } ''
  export HOME=$PWD/home
  export XDG_STATE_HOME="$PWD/state"
  mkdir -p "$HOME"
  fails=0
  ${testLib.okBad}

  own=${ownTree}/agents/skills
  guarded=${inputTree}/share/nix-skills

  run() { ${relink}/bin/nixarchy-skills-relink "$HOME" "$@"; }

  # ---- 1. own skills reach the three linked directories ------------------
  got=$(run --own "$own" 2>&1)
  linked=0
  for d in .agents/skills .claude/skills .pi/agent/skills; do
    [ -L "$HOME/$d/nixos" ] && [ -L "$HOME/$d/devenv" ] && linked=$((linked + 1))
  done
  if [ "$linked" -eq 3 ]; then
    ok "our own skills are linked in all three agent directories"
  else
    bad "own skills reached $linked of 3 directories: $got"
  fi

  # ---- 2. .codex is never populated (#897) -------------------------
  if [ ! -e "$HOME/.codex/skills/nixos" ]; then
    ok ".codex is not linked, so Codex does not list every skill twice"
  else
    bad ".codex/skills/nixos was linked; #897 says Codex reads .agents/skills"
  fi

  # ---- 3. the input's skills are linked where nothing is ------------------
  got=$(run --own "$own" --guarded "$guarded" 2>&1)
  if [ -L "$HOME/.agents/skills/nix-language" ]; then
    ok "a guarded skill is linked where the name is free"
  else
    bad "nix-language was not linked: $got"
  fi

  # ---- 4. a name already taken is reported and left alone -----------------
  # A real directory, as a skill somebody wrote by hand would be. Linking over
  # it is how two sources of skills silently become one.
  rm -f "$HOME/.agents/skills/devenv-project"
  mkdir -p "$HOME/.agents/skills/devenv-project"
  echo mine > "$HOME/.agents/skills/devenv-project/SKILL.md"
  got=$(run --own "$own" --guarded "$guarded" 2>&1)
  if [ -d "$HOME/.agents/skills/devenv-project" ] &&
    [ ! -L "$HOME/.agents/skills/devenv-project" ] &&
    [ "$(cat "$HOME/.agents/skills/devenv-project/SKILL.md")" = mine ]; then
    ok "a name already taken is left alone, not replaced"
  else
    bad "devenv-project was clobbered: $got"
  fi
  <<<"$got" grep -q "is not ours; leaving it" &&
    ok "and it says so, rather than silently skipping" ||
    bad "nothing was printed about the skill it left alone: $got"

  # ---- 4b. ours win a same-name collision --------------------------------
  # The case the guard actually exists for. A real directory survives `ln -sfn`
  # by accident (it is descended into, not replaced), so only a SYMLINK
  # collision measures the guard -- and one of ours is exactly that.
  rm -rf "$HOME/.agents/skills/devenv-project"
  run --own "$own" --guarded "$guarded" >/dev/null 2>&1
  if [ "$(readlink "$HOME/.agents/skills/nixos")" = "$own/nixos" ]; then
    ok "a guarded skill does not take a name one of ours already holds"
  else
    bad "nixos now points at $(readlink "$HOME/.agents/skills/nixos"), not ours"
  fi

  # ---- 5. turning the option off removes the input's links ---------------
  rm -rf "$HOME/.agents/skills/devenv-project"
  run --own "$own" --guarded "$guarded" >/dev/null 2>&1
  run --own "$own" >/dev/null 2>&1
  if [ ! -e "$HOME/.agents/skills/nix-language" ] && [ -L "$HOME/.agents/skills/nixos" ]; then
    ok "without --guarded the input's links go and ours stay"
  else
    bad "off left nix-language behind, or took nixos with it"
  fi

  # ---- 6. a link the user made elsewhere is untouched ---------------------
  mkdir -p "$PWD/elsewhere/mine"
  ln -sfn "$PWD/elsewhere/mine" "$HOME/.agents/skills/mine"
  run --own "$own" >/dev/null 2>&1
  if [ -L "$HOME/.agents/skills/mine" ]; then
    ok "a link pointing outside the store is left alone"
  else
    bad "the user's own link was removed"
  fi

  # An owned skill name can also be a user's real directory. ln -sfn without
  # a guard descends into it and leaves a nested link behind.
  rm -f "$HOME/.agents/skills/nixos"
  mkdir -p "$HOME/.agents/skills/nixos"
  echo mine > "$HOME/.agents/skills/nixos/SKILL.md"
  got=$(run --own "$own" 2>&1)
  if [ -d "$HOME/.agents/skills/nixos" ] && [ ! -L "$HOME/.agents/skills/nixos" ] &&
     [ "$(cat "$HOME/.agents/skills/nixos/SKILL.md")" = mine ] &&
     [ ! -e "$HOME/.agents/skills/nixos/nixos" ]; then
    ok "an owned skill leaves a real same-name directory intact"
  else
    bad "an owned skill nested a link in the user's real directory: $got"
  fi

  # ---- 7. Gemini and Hermes, only where the harness is (#1847) -----------
  run --own "$own" >/dev/null 2>&1
  if [ ! -e "$HOME/.gemini" ] && [ ! -e "$HOME/.hermes" ]; then
    ok "no Gemini or Hermes directory is created for a harness that is not there"
  else
    bad "the relink created ~/.gemini or ~/.hermes on its own"
  fi
  mkdir -p "$HOME/.gemini" "$HOME/.hermes/profiles/work"
  run --own "$own" >/dev/null 2>&1
  linked=0
  for d in .gemini/config/skills .hermes/skills .hermes/profiles/work/skills; do
    [ "$(readlink "$HOME/$d/nixos")" = "$own/nixos" ] && linked=$((linked + 1))
  done
  if [ "$linked" -eq 3 ]; then
    ok "our skills reach Gemini, Hermes and a Hermes profile"
  else
    bad "own skills reached $linked of 3 Gemini/Hermes directories"
  fi

  # An upgrade starts with links planted before ownership records existed.
  export HOME="$PWD/upgrade" XDG_STATE_HOME="$PWD/upgrade-state"
  native="$HOME/.agents/skills"
  legacy="$HOME/.codex/skills"
  claude="$HOME/.claude/skills"
  mkdir -p "$native" "$legacy" "$claude" "$PWD/copy"
  cp -r "$own/microvm-sandbox" "$PWD/copy/"
  ln -s "$PWD/copy/microvm-sandbox" "$claude/microvm-sandbox"
  ln -s "$own/nixos" "$native/nixos"
  ln -s "$guarded/devenv-project" "$native/renamed"
  ln -s "$own/removed" "$native/devenv"
  ln -s "$own/removed" "$legacy/removed"
  ln -s "$own/nixos" "$legacy/nixos"
  echo mine > "$native/nix-language"
  for generation in 1 2; do
    run --own "$own" --guarded "$guarded"
    if [[ $(readlink "$native/microvm-sandbox") == "$own/microvm-sandbox" &&
          ! -e "$legacy/microvm-sandbox" && ! -L "$legacy/microvm-sandbox" &&
          $(readlink "$claude/microvm-sandbox") == "$PWD/copy/microvm-sandbox" &&
          $(readlink "$native/nixos") == "$own/nixos" &&
          $(readlink "$native/renamed") == "$guarded/devenv-project" &&
          $(readlink "$native/devenv") == "$own/removed" &&
          $(readlink "$legacy/removed") == "$own/removed" &&
          $(readlink "$legacy/nixos") == "$own/nixos" &&
          $(cat "$native/nix-language") == mine ]]; then
      ok "upgrade $generation preserves unrecorded links and uses the native Codex directory"
    else
      bad "upgrade $generation changed user skills"
    fi
  done

  # A previous installer knew this one legacy destination and target.
  state="$XDG_STATE_HOME/nixarchy/skills-relink"
  [[ $(stat -c %a "$state") == 700 && $(stat -c %a "$state/links") == 600 ]] ||
    bad "ownership records must be private"
  mkdir -p "$state"
  ln -s "$own/removed" "$legacy/proven"
  printf '%s\0%s\0' "$legacy/proven" "$own/removed" >> "$state/links"
  # Replace a recorded link with a different store link before the next run.
  ln -sfnT "$own/nixos" "$claude/devenv"
  mkdir -p "$PWD/new/microvm-sandbox" "$PWD/new/nixos"
  run --own "$PWD/new"
  if [[ ! -L "$legacy/proven" && $(readlink "$legacy/removed") == "$own/removed" &&
        $(readlink "$claude/devenv") == "$own/nixos" &&
        $(readlink "$native/nixos") == "$own/nixos" &&
        $(readlink "$native/microvm-sandbox") == "$PWD/new/microvm-sandbox" &&
        $(readlink "$claude/microvm-sandbox") == "$PWD/copy/microvm-sandbox" ]]; then
    ok "new generation replaces and retires only exact recorded links"
  else
    bad "ownership was lost, inferred, or applied to a different destination or target"
  fi

  [ "$fails" -eq 0 ] || exit 1
  touch $out
''
