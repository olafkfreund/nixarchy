import sys
from gi.repository import Gio, GLib

connection = Gio.bus_get_sync(Gio.BusType.SESSION, None)
token = "nixarchy1793"
sender = connection.get_unique_name()[1:].replace(".", "_")
request = "/org/freedesktop/portal/desktop/request/" + sender + "/" + token
loop = GLib.MainLoop()
result = []

def response(_connection, _sender, _path, _interface, _signal, parameters):
    result.append(parameters.unpack()[0])
    loop.quit()

connection.signal_subscribe(
    "org.freedesktop.portal.Desktop", "org.freedesktop.portal.Request",
    "Response", request, None, Gio.DBusSignalFlags.NONE, response)
connection.call_sync(
    "org.freedesktop.portal.Desktop", "/org/freedesktop/portal/desktop",
    "org.freedesktop.portal.FileChooser", "OpenFile",
    GLib.Variant("(ssa{sv})", ("", "nixarchy 1793 probe",
                                {"handle_token": GLib.Variant("s", token)})),
    None, Gio.DBusCallFlags.NONE, -1, None)
print("requested", flush=True)
GLib.timeout_add_seconds(120, loop.quit)
loop.run()
if not result:
    print("timeout", flush=True)
    sys.exit(2)
print("response " + str(result[0]), flush=True)
