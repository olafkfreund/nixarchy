# The agent-skills relink, as a command rather than a block inside home.nix's
# activation (#888).
#
# It was inline, and nothing could run it: an activation script is reachable
# only by activating, so the one thing that decides whether every agent on the
# machine can see its skills had no check at all. AGENTS.md §2 asks for a probe
# at the highest layer that can see the thing; a package is that layer, and
# checks.skills-relink drives this against a stubbed HOME.
#
# Why: docs/internals/modules/home.md#agent-skills-relinked-on-every-activation
{
  writeShellApplication,
  coreutils,
  util-linux,
}:
writeShellApplication {
  name = "nixarchy-skills-relink";
  runtimeInputs = [
    coreutils
    util-linux
  ];
  text = ''
    home=''${1:?usage: nixarchy-skills-relink <home> --own <dir> [--guarded <dir>]}
    shift
    own="" guarded=""
    while [ $# -gt 0 ]; do
      case "$1" in
        --own) own=''${2:?--own needs a directory}; shift 2 ;;
        --guarded) guarded=''${2:?--guarded needs a directory}; shift 2 ;;
        *) echo "nixarchy-skills-relink: unknown argument $1" >&2; exit 2 ;;
      esac
    done
    [ -n "$own" ] || { echo "nixarchy-skills-relink: --own is required" >&2; exit 2; }

    for tree in "$own" "$guarded"; do
      [ -n "$tree" ] || continue
      [[ -d "$tree" && -r "$tree" && -x "$tree" ]] || { echo "nixarchy: cannot read $tree" >&2; exit 1; }
    done

    link_dirs=(.agents/skills .claude/skills .pi/agent/skills)
    [ ! -d "$home/.gemini" ] || link_dirs+=(.gemini/config/skills)
    [ ! -d "$home/.hermes" ] || link_dirs+=(.hermes/skills)
    for profile in "$home"/.hermes/profiles/*/; do
      [ ! -d "$profile" ] || link_dirs+=("''${profile#"$home"/}skills")
    done

    state="''${XDG_STATE_HOME:-$home/.local/state}/nixarchy/skills-relink"
    (umask 077; mkdir -p "$state")
    [[ ! -L "$state" && -O "$state" && $(stat -c %a "$state") == 700 ]] || {
      echo "nixarchy: unsafe skills ownership directory: $state" >&2
      exit 1
    }
    exec 9<"$state"
    flock 9
    # A record is a NUL-delimited pair of absolute destination and literal target.
    records="$state/links"
    exec 8</dev/null
    if [[ -e "$records" || -L "$records" ]]; then
      [[ -f "$records" && ! -L "$records" && -O "$records" && $(stat -c %a "$records") == 600 ]] || {
        echo "nixarchy: unsafe skills ownership record: $records" >&2
        exit 1
      }
      exec 8<"$records"
    fi
    # Consume old claims first. Interruption may leave an unmanaged link, but
    # never an old claim that a later activation could apply to a replacement.
    fresh=$(mktemp "$state/links.XXXXXXXX")
    mv -T "$fresh" "$records"
    while IFS= read -r -d "" -u 8 link && IFS= read -r -d "" -u 8 target; do
      for agentdir in .codex/skills "''${link_dirs[@]}"; do
        [[ ''${link%/*} == "$home/$agentdir" && -L "$link" ]] || continue
        if IFS= read -r -d "" actual < <(readlink -z -- "$link") && [[ $actual == "$target" ]]; then
          rm -- "$link"
        fi
        break
      done
    done
    exec 8<&-

    shopt -s nullglob dotglob
    for agentdir in "''${link_dirs[@]}"; do
      dest="$home/$agentdir"
      mkdir -p "$dest"
      for tree in "$own" "$guarded"; do
        [ -n "$tree" ] || continue
        for skill in "$tree"/*; do
          [[ -d "$skill" && ! -L "$skill" ]] || continue
          name=''${skill##*/}
          link="$dest/$name"
          if [[ -e "$link" || -L "$link" ]]; then
            echo "nixarchy: ~/$agentdir/$name is not ours; leaving it"
            continue
          fi
          ln -sT -- "$skill" "$link"
          printf '%s\0%s\0' "$link" "$skill" >> "$records"
        done
      done
    done
  '';
}
