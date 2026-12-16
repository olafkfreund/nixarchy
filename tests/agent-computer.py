"""Run by tests/agent-computer.nix with the interpreter the launchers exec: the libraries
omarchy_computer opens at run time load, and a keymap compiles (#2295)."""
import gi

gi.require_version("Atspi", "2.0")
from gi.repository import Atspi, Gio, GLib  # noqa: E402,F401

from omarchy_computer import keyboard  # noqa: E402

xkb = keyboard.Xkb()
keymap = xkb.compile_names({"layout": "us"})
assert xkb.as_string(keymap).startswith(b"xkb_keymap"), "libxkbcommon wrote no keymap"
print("agent-computer: Atspi, Gio, GLib and libxkbcommon load; a us keymap compiles")
