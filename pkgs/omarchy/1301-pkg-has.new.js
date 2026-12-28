    + '__omarchy_pkg_has() { [[ $1 != omarchy-dictation ]] || set -- dictate; local c=${1%-bin}; c=${c%-stable}; '
    + 'command -v "$1" &>/dev/null || command -v "$c" &>/dev/null; }\n'
