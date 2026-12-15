{
  pkgs,
  nixi,
  nixiSrc,
  tree,
}:
# #2282: nixi's menu search shows the rows of the tree nixarchy installs in the
# user's language, as the Omarchy menu does. The driver is nixi's own; this runs
# it against the package and the menu tree a nixarchy machine gets.
pkgs.runCommand "nixarchy-nixi-search-translations"
  {
    nativeBuildInputs = [
      pkgs.quickshell
      pkgs.python3
    ];
  }
  ''
    export QML2_IMPORT_PATH=${pkgs.qt6.qtdeclarative}/lib/qt-6/qml
    export QT_PLUGIN_PATH=${pkgs.qt6.qtbase}/lib/qt-6/plugins
    python3 ${nixiSrc}/tools/menu_translation_check.py \
      --package ${nixi} --tree ${tree} \
      --require install.package,install.search
    touch $out
  ''
