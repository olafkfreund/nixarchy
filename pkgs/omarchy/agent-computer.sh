# shellcheck shell=bash
# Sourced by the install phase when the pinned tree has quattro's agent desktop tool (#2295, #2297),
# with @python@ (PyGObject and the typelibs), @atspi@ and @xkbcommon@ substituted at evaluation.
# shellcheck disable=SC2154
pkg=$out/share/omarchy/default/computer/omarchy_computer
for tool in computer browser; do
  # The launchers ran python3 from the caller's PATH, which nixarchy does not promise.
  substituteInPlace "$out/share/omarchy/bin/omarchy-agent-$tool" \
    --replace-fail ' exec python3 -m omarchy_computer' " exec @python@ -m omarchy_computer"
done
# The agent's own nested Hyprland starts the package the same way.
substituteInPlace "$pkg/desktop.lua" \
  --replace-fail ' python3 -m omarchy_computer.desktop' " @python@ -m omarchy_computer.desktop"
substituteInPlace "$pkg/desktop.py" \
  --replace-fail '"/usr/lib/at-spi-bus-launcher"' "\"@atspi@/libexec/at-spi-bus-launcher\"" \
  --replace-fail '"/usr/lib/at-spi2-registryd"' "\"@atspi@/libexec/at-spi2-registryd\""
# ctypes looks a bare soname up in the loader's paths, and NixOS has none.
substituteInPlace "$pkg/keyboard.py" \
  --replace-fail 'ctypes.CDLL("libxkbcommon.so.0")' "ctypes.CDLL(\"@xkbcommon@/lib/libxkbcommon.so.0\")"
# Where purchases are offered for: the country of the time zone (#2432).
if [ -e "$pkg/offers.py" ]; then
  substituteInPlace "$pkg/offers.py" \
    --replace-fail '"/usr/share/zoneinfo/zone.tab"' '"@tzdata@/share/zoneinfo/zone.tab"'
fi
