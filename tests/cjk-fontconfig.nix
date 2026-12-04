{ inputs, pkgs }:
let
  inherit (pkgs) lib;
  reference = inputs.self.nixosConfigurations.reference;
  setVariant =
    name: extra:
    (reference.extendModules {
      modules = [
        { programs.nixarchy.fonts.cjkDefault = name; }
        extra
      ];
    }).config.fonts;

  stock = reference.config.fonts.fontconfig.localConf;
  selected = setVariant "zh-cn" { };
  custom = setVariant "zh-cn" { fonts.fontconfig.localConf = "<fontconfig/>"; };
  configFile = name: xml: pkgs.writeText "fontconfig-${name}.conf" xml;
  otherVariants = {
    "zh-tw" = "TC";
    "zh-hk" = "HK";
    ko = "KR";
  };
in
assert stock == builtins.readFile "${inputs.omarchy}/default/fontconfig/conf.avail/50-omarchy.conf";
assert builtins.elem pkgs.noto-fonts-cjk-serif selected.packages;
assert custom.fontconfig.localConf == "<fontconfig/>";
pkgs.runCommand "nixarchy-cjk-fontconfig"
  {
    nativeBuildInputs = [ pkgs.fontconfig ];
  }
  ''
    configure() {
      sed '/^<\/fontconfig>$/d' "$1" > fonts.conf
      printf '%s\n' \
        '<dir>${pkgs.noto-fonts-cjk-sans}/share/fonts</dir>' \
        '<dir>${pkgs.noto-fonts-cjk-serif}/share/fonts</dir>' \
        "<cachedir>$PWD/cache</cachedir>" '</fontconfig>' >> fonts.conf
      export FONTCONFIG_FILE="$PWD/fonts.conf"
    }
    expect() {
      actual=$(fc-match -f '%{family[0]}' "$1")
      if [[ $actual != "$2" ]]; then
        printf 'FAIL: %s resolved to %s, expected %s\n' "$1" "$actual" "$2" >&2
        exit 1
      fi
    }
    configure ${configFile "default" stock}
    expect 'sans\-serif:lang=en:charset=9aa8' 'Noto Sans CJK JP'
    configure ${configFile "zh-cn" selected.fontconfig.localConf}
    expect 'sans\-serif:lang=en:charset=9aa8' 'Noto Sans CJK SC'
    expect 'serif:lang=en:charset=9aa8' 'Noto Serif CJK SC'
    expect 'monospace:lang=en:charset=9aa8' 'Noto Sans Mono CJK SC'
    expect 'sans\-serif:lang=ja:charset=9aa8' 'Noto Sans CJK JP'
    expect 'serif:lang=zh-tw:charset=9aa8' 'Noto Serif CJK TC'
    test "$(fc-pattern -c -f '%{family}' 'sans\-serif:lang=en:charset=9aa8')" = \
      'Liberation Sans,JetBrainsMono Nerd Font,Noto Color Emoji,Noto Sans CJK SC,Noto Naskh Arabic'
    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (name: suffix: ''
        configure ${configFile name (setVariant name { }).fontconfig.localConf}
        expect 'sans\-serif:lang=en:charset=9aa8' 'Noto Sans CJK ${suffix}'
      '') otherVariants
    )}
    touch "$out"
  ''
