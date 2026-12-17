{ pkgs, ... }:
# The predicate the greeter checks share (tests/greeter-drawn.py), on the OCR
# CI recorded for #2337: job 154333836124 read the boot console where a
# passing run (job 154198033504) read theme noise.
pkgs.runCommand "nixarchy-greeter-drawn" { nativeBuildInputs = [ pkgs.python3 ]; } ''
  python3 - <<'PY'
  exec(open("${./greeter-drawn.py}").read())
  console = "b\n\nStarted Hostname Seruvice.\n\ng\n\nStarted Avahi mDNS/DNS-SD Stack.\n\ng\n\nFinished Apply the hostname chosen at install time.\n\noK"
  greeter = "I\\IlllElﬂIHH"
  assert not greeter_drawn(console), "the boot console passed as a drawn greeter"
  assert not greeter_drawn(""), "an empty screen passed as a drawn greeter"
  assert greeter_drawn(greeter), "the passing run's greeter did not count as drawn"
  PY
  touch $out
''
