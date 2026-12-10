{ pkgs }:
{
  standin = pkgs.runCommand "standin-fm" { } ''
    mkdir -p "$out/bin" "$out/share/applications" "$out/share/dbus-1/services"
    printf '%s\n' \
      '#!${pkgs.bash}/bin/bash' \
      'printf "%s\n" "$@" > /tmp/standin-fm.args' \
      'exec ${pkgs.foot}/bin/foot --app-id standin-fm' > "$out/bin/standin-fm"
    chmod +x "$out/bin/standin-fm"

    printf '%s\n' \
      '[Desktop Entry]' \
      'Type=Application' \
      'Name=Stand-in File Manager' \
      'Exec=standin-fm %U' \
      'MimeType=inode/directory;' > "$out/share/applications/standin-fm.desktop"

    printf '%s\n' \
      '[D-BUS Service]' \
      'Name=org.freedesktop.FileManager1' \
      'Exec=${pkgs.coreutils}/bin/touch /tmp/standin-fm.dbus' \
      > "$out/share/dbus-1/services/org.example.StandinFm.FileManager1.service"
  '';

  nearMiss = pkgs.runCommand "standin-fm-near-miss" { } ''
    mkdir -p "$out/share/dbus-1/services"
    printf '%s\n' \
      '[D-BUS Service]' \
      'Name=org.freedesktop.FileManager1X' \
      'Exec=${pkgs.coreutils}/bin/true' \
      > "$out/share/dbus-1/services/org.freedesktop.FileManager1X.service"
  '';
}
