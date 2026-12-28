    + '__omarchy_pkg_has() { [[ ! -e ${OMARCHY_PATH:-}/bin/$1 ]] || return 1; local c=${1%-bin}; c=${c%-stable}; '
    + 'command -v "$1" &>/dev/null || command -v "$c" &>/dev/null; }\n'
