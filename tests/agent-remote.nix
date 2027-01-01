{ inputs, pkgs }:
# services.agent-remote with stand-ins for Claude Code and Codex: when it starts,
# when it does not, as whom, and what is left when it is turned off (#2467).
# Why: docs/internals/tests/desktop.md#agent-remote-2467
let
  work = "/srv/homes/alice/my 100% work";

  socat = "${pkgs.socat}/bin/socat";
  # Fails when nobody answers on the socket, as `codex app-server daemon version` does.
  ask = "${socat} -T2 - UNIX-CONNECT:/srv/run/codex.sock </dev/null 2>/dev/null";

  # What a stand-in writes down before it stays, as the agent it plays.
  record = name: ''
    printf '%s\n' "$@" > /srv/seen/${name}-args
    {
      echo "user=$(id -un) home=$HOME folder=$PWD"
      echo "profile=$(only-alice)"
      t=$(mktemp) && echo "tmp=ok" && rm "$t"
      git init -q "$HOME/${name}" && git -C "$HOME/${name}" -c user.name=a -c user.email=a@b commit -q --allow-empty -m x && echo "git=ok"
      nix-store -q --hash "$(readlink -f /run/current-system)" >/dev/null && echo "nix=ok"
      sudo -n true 2>&1 && echo "sudo=ok" || echo "sudo=refused"
    } > /srv/seen/${name}-run 2>&1
    env > /srv/seen/${name}-run-env
    [ ! -e /srv/fail ] || exit "$(cat /srv/fail)"
    exec sleep infinity
  '';

  standIns = _: _: {
    claude-code = pkgs.writeShellScriptBin "claude" ''
      if [ "$1 $2" = "auth status" ]; then
        [ ! -e /srv/hang ] || sleep infinity
        env > /srv/seen/claude-ready-env
        echo "a warning beside the answer" >&2
        cat /srv/claude-status
        exit 0
      fi
      ${record "claude"}
    '';
    codex = pkgs.writeShellScriptBin "codex" ''
      case "$*" in
        "login status")
          [ ! -e /srv/hang ] || sleep infinity
          env > /srv/seen/codex-ready-env
          cat /srv/codex-status >&2
          [ "$(cat /srv/codex-status-rc)" = 0 ]
          exit $?
          ;;
        "app-server daemon version") ${ask}; exit $? ;;
      esac
      ${record "codex"}
    '';
  };
in
(pkgs.extend standIns).testers.runNixOSTest {
  name = "nixarchy-agent-remote";

  nodes.machine =
    { lib, pkgs, ... }:
    {
      imports = [ inputs.self.nixosModules.nixarchy ];

      programs.nixarchy = {
        enable = true;
        session = false;
        displayManager = false;
        user = "alice";
        services.agent-remote = {
          claude = {
            enable = true;
            directory = work;
          };
          codex.enable = true;
        };
      };

      users.users.alice = {
        isNormalUser = true;
        uid = 1000;
        home = "/srv/homes/alice";
        password = "alice";
        extraGroups = [ "wheel" ];
        packages = [
          pkgs.git
          (pkgs.writeShellScriptBin "only-alice" "echo found")
        ];
      };
      home-manager = {
        # In the system, as on a nixarchy machine; a profile of alice's own needs the network.
        useUserPackages = true;
        users.alice.home.stateVersion = "25.05";
      };
      security.sudo.wheelNeedsPassword = false;

      # Sees what the agents must not.
      systemd.services.unfiltered = {
        serviceConfig.Type = "oneshot";
        script = "env > /srv/seen/unfiltered-env";
      };

      # So that a unit only the graphical target wants does not start here.
      systemd.defaultUnit = lib.mkForce "multi-user.target";
      system.switch.enable = true;
      specialisation.off.configuration.programs.nixarchy.services.agent-remote = {
        claude.enable = lib.mkForce false;
        codex.enable = lib.mkForce false;
      };
      virtualisation.memorySize = 2048;
    };

  testScript = ''
    import json
    import re
    import shlex

    work = ${builtins.toJSON work}
    agents = ["claude", "codex"]
    removed = [
        "CLAUDE_CONFIG_DIR", "ANTHROPIC_API_KEY", "CLAUDE_CODE_OAUTH_TOKEN", "ANTHROPIC_AUTH_TOKEN",
        "CODEX_HOME", "OPENAI_API_KEY", "CODEX_ACCESS_TOKEN",
    ]


    def show(agent, prop):
        return machine.succeed(f"systemctl show -P {prop} nixarchy-agent-{agent}").strip()


    def put(path, text):
        machine.succeed(f"printf %s {shlex.quote(text)} > {shlex.quote(path)}; chmod a+r {shlex.quote(path)}")


    def refused(agent, reason):
        """The start is skipped, says why, is no failure, and the agent never ran."""
        machine.succeed(f"rm -f /srv/seen/{agent}-run")
        # A skipped start counts towards systemd's limit of five in ten seconds.
        machine.execute(f"systemctl reset-failed nixarchy-agent-{agent}")
        machine.succeed(f"systemctl restart nixarchy-agent-{agent}")
        state, result = show(agent, "ActiveState"), show(agent, "Result")
        log = machine.succeed(f"journalctl -b -o cat _SYSTEMD_INVOCATION_ID={show(agent, 'InvocationID')}")
        assert (state, result) == ("inactive", "exec-condition"), f"{agent}: {state}/{result}: {log}"
        assert reason in log, f"{agent}: the journal does not say {reason!r}: {log}"
        machine.fail(f"test -e /srv/seen/{agent}-run")


    def running(agent):
        machine.wait_for_unit(f"nixarchy-agent-{agent}")
        machine.wait_for_file(f"/srv/seen/{agent}-run-env")
        return show(agent, "MainPID")


    machine.wait_for_unit("multi-user.target")
    machine.succeed("install -d -o alice /srv/seen /srv/run")

    with subtest("not signed in"):
        put("/srv/claude-status", json.dumps({"loggedIn": False}))
        put("/srv/codex-status", "Not logged in")
        put("/srv/codex-status-rc", "0")
        machine.succeed(f"mkdir {shlex.quote(work)}")
        refused("claude", "not signed in with a claude.ai account")
        refused("codex", "cli_auth_credentials_store")
        put("/srv/claude-status", json.dumps({"loggedIn": True, "authMethod": "api_key"}))
        refused("claude", "not signed in with a claude.ai account")
        put("/srv/claude-status", json.dumps({"loggedIn": True, "authMethod": "claude.ai"}))
        put("/srv/codex-status", "Logged in using ChatGPT")
        put("/srv/codex-status-rc", "1")
        refused("codex", "not signed in with ChatGPT")
        put("/srv/codex-status-rc", "0")

    with subtest("a program that never answers"):
        machine.succeed("touch /srv/hang")
        for agent in agents:
            refused(agent, "did not answer within 20 seconds")
        machine.succeed("rm /srv/hang")

    with subtest("the folder is not trusted, or not there"):
        refused("claude", "does not trust " + work)
        # Trust in the place a link stands in is not trust in the folder it leads to.
        machine.succeed(f"rmdir {shlex.quote(work)}; mkdir -p /srv/other; ln -s /srv/other {shlex.quote(work)}")
        put("/srv/homes/alice/.claude.json", json.dumps({"projects": {"/srv/homes/alice": {"hasTrustDialogAccepted": True}}}))
        refused("claude", "does not trust " + work)
        put("/srv/homes/alice/.claude.json", json.dumps({"projects": {"/srv/other": {"hasTrustDialogAccepted": True}}}))
        refused("claude", "never confirmed")
        machine.succeed(f"rm {shlex.quote(work)}; mkdir {shlex.quote(work)}")
        # A trusted parent counts; the one-time question is still open.
        trusted = {"projects": {"/srv/homes/alice": {"hasTrustDialogAccepted": True}}}
        put("/srv/homes/alice/.claude.json", json.dumps(trusted))
        refused("claude", f"never confirmed. In {work} run: claude remote-control, answer y")
        put("/srv/homes/alice/.claude.json", json.dumps(trusted | {"remoteDialogSeen": True}))
        machine.succeed(f"rmdir {shlex.quote(work)}")
        refused("claude", f"the folder {work} does not exist")
        machine.succeed(f"install -d -o alice {shlex.quote(work)}")

    with subtest("somebody else already runs the agent"):
        units = "/srv/homes/alice/.config/systemd/user"
        machine.succeed(f"mkdir -p {units}")
        for agent in agents:
            machine.succeed(f"touch {units}/omarchy-agent-{agent}.service")
            refused(agent, "already runs this agent")
            machine.succeed(f"rm {units}/omarchy-agent-{agent}.service")
        machine.succeed(
            "systemd-run --unit=owner --uid=alice ${socat} UNIX-LISTEN:/srv/run/codex.sock,fork 'SYSTEM:echo alive'"
        )
        machine.wait_until_succeeds("${ask}", timeout=30)
        owner = machine.succeed("systemctl show -P MainPID owner").strip()
        refused("codex", "another Codex server already runs")
        assert machine.succeed("systemctl show -P MainPID owner").strip() == owner
        assert "alive" in machine.succeed("${ask}"), "the other server lost its socket"
        machine.succeed("systemctl stop owner")

    with subtest("from boot, with nobody logged in"):
        machine.succeed("rm -f /srv/seen/*; sync")
        machine.shutdown()
        machine.start()
        machine.wait_for_unit("multi-user.target")
        assert machine.execute("systemctl is-active graphical.target")[1].strip() == "inactive"
        folders = {"claude": work, "codex": "/srv/homes/alice"}
        for agent in agents:
            running(agent)
            assert machine.execute("systemctl is-active user@1000.service")[0] != 0, "alice has a session"
            seen = machine.succeed(f"cat /srv/seen/{agent}-run")
            for line in [
                f"user=alice home=/srv/homes/alice folder={folders[agent]}\n",
                "profile=found\n", "tmp=ok\n", "git=ok\n", "nix=ok\n",
            ]:
                assert line in seen, f"{agent}: no {line!r} in: {seen}"
        args = {
            "claude": ["remote-control", "--name", "machine", "--spawn=same-dir", "--no-create-session-in-dir"],
            "codex": ["app-server", "--remote-control", "--listen", "unix://"],
        }
        for agent in agents:
            got = machine.succeed(f"cat /srv/seen/{agent}-args").splitlines()
            assert got == args[agent], f"{agent} was started with {got}"

    with subtest("no sudo inside, though the user has it"):
        machine.succeed("su - alice -c 'sudo -n true'")
        for agent in agents:
            assert "sudo=refused" in machine.succeed(f"cat /srv/seen/{agent}-run")

    with subtest("no key arrives"):
        machine.succeed("systemctl set-environment " + " ".join(f"{v}=marker-{v}" for v in removed))
        machine.succeed("systemctl start unfiltered")
        control = machine.succeed("cat /srv/seen/unfiltered-env")
        for v in removed:
            assert f"{v}=marker-{v}" in control, f"the control does not see {v}, so this proves nothing"
        for agent in agents:
            machine.succeed(f"rm /srv/seen/{agent}-*; systemctl restart nixarchy-agent-{agent}")
            running(agent)
            for part in ["ready", "run"]:
                env = machine.succeed(f"cat /srv/seen/{agent}-{part}-env")
                for v in removed:
                    assert f"{v}=" not in env, f"{v} reached {agent}'s {part} step"
            text = machine.succeed(f"systemctl cat nixarchy-agent-{agent}")
            files = re.findall(rf"/nix/store/\S*/bin/nixarchy-agent-{agent}\S*", text) + [show(agent, "FragmentPath")]
            assert len(files) == 3, f"expected a condition, a start script and a unit: {files}"
            status, out = machine.execute("grep marker- " + " ".join(files))
            assert status == 1, f"grep ended with {status}: {out}"
        machine.succeed("systemctl unset-environment " + " ".join(removed))

    with subtest("an agent that ends is started again, ever more slowly"):
        assert show("claude", "RestartUSec") == "10s"
        assert show("claude", "RestartSteps") == "5"
        assert show("claude", "RestartMaxDelayUSec") == "5min"
        # 0: how Claude Code may end after a long time without a network.
        for status in [3, 0]:
            machine.succeed(f"echo {status} > /srv/fail; systemctl restart nixarchy-agent-claude")
            machine.wait_until_succeeds("[ $(systemctl show -P NRestarts nixarchy-agent-claude) -ge 1 ]", timeout=60)
        machine.succeed("rm /srv/fail; systemctl restart nixarchy-agent-claude")

    with subtest("a login and a logout change nothing"):
        before = {a: running(a) for a in agents}
        machine.wait_until_tty_matches("1", "login: ")
        machine.send_chars("alice\n")
        machine.wait_until_tty_matches("1", "Password: ")
        machine.send_chars("alice\n")
        # Not wait_for_unit: it gives up at once while the login has not queued the unit yet.
        machine.wait_until_succeeds("systemctl is-active user@1000.service", timeout=60)
        machine.succeed("loginctl terminate-user alice")
        machine.wait_until_fails("systemctl is-active user@1000.service", timeout=60)
        assert {a: show(a, "MainPID") for a in agents} == before

    with subtest("turned off, it is gone and lingering is as it was"):
        on = machine.succeed("readlink -f /run/current-system").strip()
        for linger in [False, True]:
            pids = [running(a) for a in agents]
            if linger:
                machine.succeed("loginctl enable-linger alice")
            machine.succeed(f"{on}/specialisation/off/bin/switch-to-configuration test")
            for agent, pid in zip(agents, pids):
                assert show(agent, "LoadState") == "not-found", f"{agent}'s unit is still there"
                machine.fail(f"test -e /proc/{pid}")
            assert (machine.execute("test -e /var/lib/systemd/linger/alice")[0] == 0) == linger
            if not linger:
                machine.succeed(f"{on}/bin/switch-to-configuration test")
  '';
}
