{ pkgs, ... }:
# A fork PR's install check passes only on a maintainer's install of the same
# commit from a branch here (#2169). The real script against a stub `gh`, and
# the names it matches against install-check.yml.
pkgs.runCommand "nixarchy-fork-trusted-install"
  {
    nativeBuildInputs = with pkgs; [
      bash
      coreutils
      gnugrep
      jq
    ];
    script = ../.github/scripts/fork-trusted-install.sh;
    workflow = ../.github/workflows/install-check.yml;
  }
  ''
    printf '%s\n' '#!${pkgs.bash}/bin/bash' \
      '[ ! -e "$FIX/fail" ] || exit 1' \
      'case "$2" in' \
      '  */jobs) cat "$FIX/jobs-$(basename "$(dirname "$2")").json" ;;' \
      '  *) cat "$FIX/runs.json" ;;' \
      'esac' > gh
    chmod +x gh
    export GH=$PWD/gh GITHUB_REPOSITORY=o/r FIX=$PWD/fix
    fails=0
    bad() { echo "FAILED: $*"; fails=$((fails + 1)); }

    SHA=abc123
    run() { printf '{"id":%s,"head_sha":"%s","conclusion":"%s","head_repository":{"full_name":"%s"}}' "$1" "$2" "$3" "$4"; }
    install() { printf '{"jobs":[{"name":"gate","steps":[]},{"name":"install","steps":[{"name":"Install onto a blank disk, and into free space beside a neighbour","conclusion":"%s"}]}]}' "$1"; }
    # fixture <runs-array-body> <install step conclusion for run 7>
    fixture() {
      rm -rf fix; mkdir fix
      printf '{"workflow_runs":[%s]}\n' "$1" > fix/runs.json
      install "$2" > fix/jobs-7.json
    }
    expect() {
      local want=$1 name=$2 rc=0
      bash "$script" "$SHA" > output 2>&1 || rc=$?
      [ "$rc" = "$want" ] || bad "$name: exited $rc, wanted $want: $(cat output)"
    }

    fixture "$(run 7 $SHA success o/r)" success
    expect 0 'a passed install from a branch here'
    grep -Fq 'run 7 installed abc123' output || bad 'the vouching run is not named'

    fixture "" success
    expect 1 'no run at all'
    fixture "$(run 7 $SHA success fork/r)" success
    expect 1 "the fork's own run"
    fixture "$(run 7 $SHA success o/r)" skipped
    expect 1 'a green run that installed nothing'
    fixture "$(run 7 $SHA failure o/r)" success
    expect 1 'a failed run'
    fixture "$(run 7 other success o/r)" success
    expect 1 'another commit'
    fixture "$(run 7 $SHA success o/r)" success
    touch fix/fail
    expect 2 'GitHub did not answer'

    # The names the script matches must still be the workflow's.
    grep -Eq '^    name: install$' "$workflow" || bad 'install-check.yml has no job named install'
    grep -Fq -- '- name: Install onto a blank disk' "$workflow" || bad 'install-check.yml has no "Install onto a blank disk" step'
    grep -Fq 'fork-trusted-install.sh "$SHA"' "$workflow" || bad 'install-check.yml does not ask fork-trusted-install.sh'

    [ "$fails" = 0 ] || exit 1
    touch $out
  ''
