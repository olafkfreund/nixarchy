# Each client says on the bus, many times, that it has left, then reads Locked. gnome-keyring
# 50.0 drops the client on that signal and aborts on the read (#2319).
import sys

from gi.repository import Gio, GLib

n = int(sys.argv[1])
address = Gio.dbus_address_get_for_bus_sync(Gio.BusType.SESSION, None)
flags = Gio.DBusConnectionFlags.AUTHENTICATION_CLIENT | Gio.DBusConnectionFlags.MESSAGE_BUS_CONNECTION
bus = Gio.bus_get_sync(Gio.BusType.SESSION, None)
for _ in range(100):  # the daemon owns its name a moment after --start returns
    try:
        bus.call_sync("org.freedesktop.secrets", "/org/freedesktop/secrets/collection/login",
                      "org.freedesktop.DBus.Properties", "Get",
                      GLib.Variant("(ss)", ("org.freedesktop.Secret.Collection", "Label")),
                      None, Gio.DBusCallFlags.NONE, 1000, None)
        break
    except GLib.Error:
        GLib.usleep(100_000)
else:
    sys.exit("FAIL: no login collection on the bus")
for i in range(n):
    c = Gio.DBusConnection.new_for_address_sync(address, flags, None, None)
    me = c.get_unique_name()
    # Many copies, so some are still queued in the daemon when the read arrives.
    for _ in range(50):
        c.emit_signal(None, "/org/freedesktop/DBus", "org.freedesktop.DBus", "NameOwnerChanged",
                      GLib.Variant("(sss)", (me, me, "")))
    try:
        c.call_sync("org.freedesktop.secrets", "/org/freedesktop/secrets/collection/login",
                    "org.freedesktop.DBus.Properties", "Get",
                    GLib.Variant("(ss)", ("org.freedesktop.Secret.Collection", "Locked")),
                    None, Gio.DBusCallFlags.NONE, 10000, None)
    except GLib.Error as e:
        alive = bus.call_sync("org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
                              "NameHasOwner", GLib.Variant("(s)", ("org.freedesktop.secrets",)),
                              None, Gio.DBusCallFlags.NONE, 5000, None).unpack()[0]
        what = "errored, the keyring still running" if alive else "killed the keyring"
        sys.exit(f"FAIL: read {i + 1} of {n} {what}: {e.message}")
    c.close_sync(None)
print(f"the keyring answered all {n} reads")
