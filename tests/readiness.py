import datetime
import time

# Waits on a named readiness condition with a deadline, and says what it saw
# when the deadline passes (#2300). Prepended to a check's testScript; the Nix
# side replaces the 1 below with tests/lib.nix's readinessScale.
READINESS_SCALE = 1

# Module-level so the selftest can swap in a fake clock.
_now = time.monotonic
_sleep = time.sleep

_Failed: type[AssertionError] = AssertionError  # the selftest runs outside the driver
try:
    from test_driver.errors import RequestedAssertionFailed

    _Failed = RequestedAssertionFailed
except ImportError:
    pass


def scaled(seconds):
    """A time budget in seconds, scaled for a loaded host."""
    return seconds * READINESS_SCALE


def _tail(text):
    return (text or "")[-400:]


def ready(machine, what, cmd, timeout=60, interval=1):
    """Run cmd until it exits 0 and return its output; raise naming `what`,
    the last exit status and the last output once scaled(timeout) passes."""
    budget = scaled(timeout)
    deadline = _now() + budget
    tries, rc, out = 0, None, ""
    while True:
        remaining = max(1, deadline - _now())
        tries += 1
        # Each try is bounded too, so one command that never returns cannot
        # outlive the deadline.
        rc, out = machine.execute(cmd, timeout=datetime.timedelta(seconds=remaining))
        if rc == 0:
            return out
        if _now() + interval > deadline:
            raise _Failed(
                f"not ready: {what} after {budget:g}s ({tries} tries); "
                f"last exit {rc}; last output: {_tail(out)}")
        _sleep(interval)


def ready_absent(machine, what, cmd, hold, interval=1):
    """cmd must keep failing for scaled(hold) seconds: the one place a timed
    wait is the point (nothing happened, for long enough to have shown)."""
    budget = scaled(hold)
    deadline = _now() + budget
    while True:
        remaining = max(1, deadline - _now())
        rc, out = machine.execute(cmd, timeout=datetime.timedelta(seconds=remaining))
        if rc == 0:
            raise _Failed(
                f"not absent: {what} appeared within {budget:g}s; "
                f"output: {_tail(out)}")
        if _now() + interval > deadline:
            return
        _sleep(interval)


def _selftest():
    global _now, _sleep, READINESS_SCALE

    class Clock:
        t = 0.0

    class Fake:
        """Succeeds from try `ok_from` on (never when None); every execute
        advances the clock by `cost` and records the timeout it was given."""

        def __init__(self, ok_from=None, cost=1.0):
            self.ok_from, self.cost, self.calls, self.timeouts = ok_from, cost, 0, []

        def execute(self, cmd, timeout: datetime.timedelta):
            self.calls += 1
            if self.calls > 1000:
                raise RuntimeError("polled past the deadline")
            self.timeouts.append((Clock.t, timeout.total_seconds()))
            Clock.t += self.cost
            if self.ok_from is not None and self.calls >= self.ok_from:
                return 0, f"ok on try {self.calls}"
            return 3, f"no, try {self.calls}"

    def sleep(s):  # why: the fake clock's sleep, not a wait
        Clock.t += s

    _now, _sleep = (lambda: Clock.t), sleep

    def reset(scale=1):
        global READINESS_SCALE
        Clock.t, READINESS_SCALE = 0.0, scale

    # Succeeds on the third try.
    reset()
    m = Fake(ok_from=3)
    assert ready(m, "the thing", "true", timeout=30) == "ok on try 3", m.calls
    assert m.calls == 3

    # Never succeeds: raises with what, the last exit and output, in budget.
    reset()
    m = Fake()
    try:
        ready(m, "the polkit agent", "false", timeout=10)
        raise SystemExit("never-ready did not raise")
    except AssertionError as e:
        msg = str(e)
    assert "not ready: the polkit agent after 10s" in msg, msg
    assert "last exit 3" in msg and "no, try" in msg, msg
    assert Clock.t <= 10 + 1, Clock.t

    # Scale 2 doubles the budget.
    reset(scale=2)
    m = Fake()
    try:
        ready(m, "x", "false", timeout=10)
    except AssertionError as e:
        assert "after 20s" in str(e), str(e)
    assert 15 < Clock.t <= 21, Clock.t

    # Every timeout handed to execute fits the remaining budget (at least 1 s).
    reset()
    m = Fake(cost=4.0)
    try:
        ready(m, "slow", "false", timeout=20)
    except AssertionError:
        pass
    for started, given in m.timeouts:
        assert given <= max(1, 20 - started) + 1e-9, (started, given)
    assert m.timeouts[-1][1] < 20, m.timeouts

    # ready_absent: a command that keeps failing returns after the hold.
    reset()
    m = Fake()
    ready_absent(m, "no popup", "false", hold=5)
    assert 4 <= Clock.t <= 6, Clock.t

    # ready_absent: success midway through the hold raises.
    reset()
    m = Fake(ok_from=3)
    try:
        ready_absent(m, "no rebuild", "true", hold=10)
        raise SystemExit("ready_absent missed a success midway")
    except AssertionError as e:
        assert "not absent: no rebuild" in str(e), str(e)

    print("readiness selftest: all cases hold")


if __name__ == "__main__":
    import sys

    if sys.argv[1:] == ["selftest"]:
        _selftest()
