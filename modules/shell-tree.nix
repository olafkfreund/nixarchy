# Startup lines that move an interactive shell onto the current Omarchy tree.
# A shell inherits OMARCHY_PATH and PATH from its parent, and a Herdr or tmux
# server started before an update hands on the old ones (#2379).
#
# The two parts are separate because they go stale separately: Home Manager's
# .zshenv can set the new OMARCHY_PATH while PATH is still the old one. A tree
# outside the store is the user's own choice, and is left alone.
tree: {
  # bash and zsh. No ${PATH//old/new}: zsh takes quotes in the pattern
  # literally and silently replaces nothing.
  posix = ''
    case ''${OMARCHY_PATH:-} in
      /nix/store/*) export OMARCHY_PATH=${tree} ;;
    esac
    if [ "''${OMARCHY_PATH:-}" = "${tree}" ]; then
      _nixarchy_rest=$PATH: _nixarchy_path=
      while [ -n "$_nixarchy_rest" ]; do
        _nixarchy_dir=''${_nixarchy_rest%%:*}
        _nixarchy_rest=''${_nixarchy_rest#*:}
        case $_nixarchy_dir in
          /nix/store/*/*)
            # <store name>:<path in it>. `*` also matches a slash, so the name
            # is cut out first; a PATH entry never holds a colon of its own.
            _nixarchy_sub=''${_nixarchy_dir#/nix/store/}
            _nixarchy_sub=''${_nixarchy_sub%%/*}:''${_nixarchy_sub#*/}
            case $_nixarchy_sub in
              *-nixarchy-omarchy-tree:*) _nixarchy_dir=${tree}/''${_nixarchy_sub#*:} ;;
              *-omarchy-*:share/omarchy/*)
                _nixarchy_dir=${tree}/''${_nixarchy_sub#*:share/omarchy/} ;;
            esac
            ;;
        esac
        _nixarchy_path=$_nixarchy_path:$_nixarchy_dir
      done
      PATH=''${_nixarchy_path#:}
      unset _nixarchy_rest _nixarchy_path _nixarchy_dir _nixarchy_sub
    fi
  '';

  fish = ''
    if string match -q '/nix/store/*' -- "$OMARCHY_PATH"
      set -gx OMARCHY_PATH ${tree}
    end
    if test "$OMARCHY_PATH" = "${tree}"
      set -gx PATH (string replace -r -- '^/nix/store/[^/]*(-nixarchy-omarchy-tree|-omarchy-[^/]*/share/omarchy)/' '${tree}/' $PATH)
    end
  '';
}
