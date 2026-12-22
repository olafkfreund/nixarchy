{
  lib,
  symlinkJoin,
  writeShellScriptBin,
  writeTextDir,
  runCommand,
  scrcpy,
  android-tools,
  omarchy-android-control,
}:
# Everything omarchy-install-phone would install and write, as one app (#2351).
# checks.phone compares the entries below with the ones upstream's script writes.
let
  entry = name: text: writeTextDir "share/applications/${name}.desktop" "[Desktop Entry]\n${text}";

  # Its name on PATH is what omarchy-pkg-add and the menu row look for: only
  # this app has it, while scrcpy and adb may be there without Phone.
  control = writeShellScriptBin "omarchy-android-control" ''
    echo ${omarchy-android-control}/share/omarchy-android-control/omarchy-android-control.dex
  '';

  # adb alone: the rest of android-tools is its own app.
  adb = runCommand "adb-only" { } ''
    mkdir -p $out/bin
    ln -s ${lib.getExe' android-tools "adb"} $out/bin/adb
  '';
in
symlinkJoin {
  name = "omarchy-phone";
  paths = [
    # First, so its entries win over scrcpy's own of the same names.
    (entry "scrcpy" ''
      Type=Application
      Name=Phone
      Comment=Mirror and control your Android phone
      Exec=omarchy-launch-phone
      Icon=scrcpy
      Categories=Utility;
      X-Omarchy-Phone=true
    '')
    (entry "scrcpy-phone-apps" ''
      Type=Application
      Name=Phone Apps
      Comment=Open an app from your Android phone in a window of its own
      Exec=omarchy-launch-phone app
      Icon=scrcpy
      Categories=Utility;
      X-Omarchy-Phone=true
    '')
    (entry "scrcpy-console" ''
      Type=Application
      Name=scrcpy (console)
      Hidden=true
      X-Omarchy-Phone=true
    '')
    control
    adb
    scrcpy
  ];

  meta = {
    description = "Omarchy's Phone: scrcpy, adb, the launchers and the server agents use";
    homepage = "https://github.com/omacom/omarchy-android-control";
    license = with lib.licenses; [
      asl20
      mit
    ];
    platforms = lib.platforms.linux;
    mainProgram = "omarchy-android-control";
    # Ahead of plain scrcpy (5) when both are enabled: both ship scrcpy.desktop.
    priority = 4;
  };
}
