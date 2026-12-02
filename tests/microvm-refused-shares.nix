{ pkgs, refusedShare }:
let
  check = refusedShare {
    homes = [ "/home/u" ];
    stateRoots = [
      "/home/u/.local/state/nixarchy/microvm"
      "/var/lib/microvms"
    ];
  };
  cases = [
    {
      path = "/home/u";
      refused = true;
    }
    {
      path = "/home/u/.ssh/id";
      refused = true;
    }
    {
      path = "/home";
      refused = true;
    }
    {
      path = "/";
      refused = true;
    }
    {
      path = "/run/agenix";
      refused = true;
    }
    {
      path = "/run";
      refused = true;
    }
    {
      path = "/root";
      refused = true;
    }
    {
      path = "/var/lib";
      refused = true;
    }
    {
      path = "/home/u/.local/state/nixarchy/microvm/x/current";
      refused = true;
    }
    {
      path = "/home/u/src";
      refused = false;
    }
    {
      path = "/home/u/.config/nvim";
      refused = false;
    }
    {
      path = "/srv/data";
      refused = false;
    }
    {
      path = "/home/user";
      refused = false;
    }
  ];
  failures = builtins.filter (case: (check case.path).refused != case.refused) cases;
in
pkgs.runCommand "nixarchy-microvm-refused-shares"
  {
    failures = builtins.concatStringsSep "\n" (
      map (case: "${case.path}: expected refused=${builtins.toJSON case.refused}") failures
    );
  }
  ''
    if [ -n "$failures" ]; then
      printf '%s\n' "$failures" >&2
      exit 1
    fi
    touch "$out"
  ''
