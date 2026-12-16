{
  pkgs,
  omarchy,
  menuPlugin,
  nixarchy-menu,
}:
# #2270: the BUILT nixarchy-menu provider translates the default rows from the
# Omarchy this flake ships, live, and English words still find them. The script
# is nixarchy-menu's own; this runs it against what nixarchy installs.
pkgs.runCommand "nixarchy-menu-provider-translations"
  {
    nativeBuildInputs = [
      pkgs.quickshell
      pkgs.python3
      pkgs.qt6.qtbase
    ];
  }
  ''
    export QML2_IMPORT_PATH=${pkgs.qt6.qtdeclarative}/lib/qt-6/qml
    export QT_PLUGIN_PATH=${pkgs.qt6.qtbase}/lib/qt-6/plugins
    PLUGIN_DIR=${menuPlugin} OMARCHY_PATH=${omarchy}/share/omarchy \
      python3 ${nixarchy-menu}/tests/translation_check.py \
      --require install.package,setup.security.passwordless-login
    touch $out
  ''
