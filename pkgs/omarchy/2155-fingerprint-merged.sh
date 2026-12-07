# Sourced from pkgs/omarchy/default.nix with $fp and $1 = the #1620 deletion body.
# One script (#21459): the tail of remove_fingerprint() is replaced, so its account
# check, its sudo preflight and the --active/--disable dispatcher stay (#2155).
[ "$(grep -c '^  # fprintd finds no reader when it is off or unplugged:' "$fp")" = 1 ] || {
  echo "$fp: the anchor for remove_fingerprint()'s tail moved" >&2
  exit 1
}
awk -v body="$1" '
  cut && /^}$/ { while ((getline l < body) > 0) print (l == "" ? l : "  " l); cut = 0 }
  /^  # fprintd finds no reader when it is off or unplugged:/ { cut = 1 }
  !cut' "$fp" > fingerprint.tmp
cat fingerprint.tmp > "$fp"
removal=$(sed -n '/^remove_fingerprint() {$/,/^}$/p' "$fp")
grep -qF 'reader=off' <<<"$removal" || {
  echo "$fp: the deletion body did not land in remove_fingerprint()" >&2
  exit 1
}
substituteInPlace "$fp" \
  --replace-fail '--active) grep -q pam_fprintd.so /etc/pam.d/sudo ;;' \
    '--active) stacks=/etc/pam.d; grep -qs pam_fprintd.so "$stacks/sudo" ;;'
