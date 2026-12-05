{ inputs, pkgs }:
let
  inherit (pkgs) lib;
  reference = inputs.self.nixosConfigurations.reference;
  machine =
    extra:
    (reference.extendModules {
      modules = [ extra ];
    }).config;
  # The /etc/fonts a machine installs, so the check sees the real rule order (#2144).
  etcFonts = config: config.environment.etc.fonts.source;

  stock = reference.config;
  custom = machine { fonts.fontconfig.localConf = "<fontconfig/>"; };
  variants = {
    "zh-cn" = "SC";
    "zh-tw" = "TC";
    "zh-hk" = "HK";
    ko = "KR";
  };
  # The file `omarchy font cjk tc` writes (default/input-methods/configure.py font_set).
  userTc = pkgs.writeText "50-omarchy-input-method.conf" ''
    <?xml version="1.0"?>
    <fontconfig>
    <alias><family>sans-serif</family><accept><family>Noto Sans CJK TC</family></accept></alias>
    <alias><family>Liberation Sans</family><accept><family>Noto Sans CJK TC</family></accept></alias>
    <alias><family>serif</family><accept><family>Noto Serif CJK TC</family></accept></alias>
    <alias><family>Liberation Serif</family><accept><family>Noto Serif CJK TC</family></accept></alias>
    <alias><family>monospace</family><accept><family>Noto Sans Mono CJK TC</family></accept></alias>
    <alias><family>JetBrainsMono Nerd Font</family><accept><family>Noto Sans Mono CJK TC</family></accept></alias>
    </fontconfig>
  '';
in
# Omarchy's rules are not local.conf, which loads after every user file (#2144).
assert stock.fonts.fontconfig.localConf == "";
# Any user may choose a serif face, whatever the machine default.
assert builtins.elem pkgs.noto-fonts-cjk-serif stock.fonts.packages;
pkgs.runCommand "nixarchy-cjk-fontconfig"
  {
    nativeBuildInputs = [ pkgs.fontconfig ];
  }
  ''
    # fonts.conf names /etc/fonts/conf.d, which the sandbox lacks: point it at this machine's.
    use() {
      sed "s|/etc/fonts/conf.d|$1/conf.d|" "$1/fonts.conf" > fonts.conf
      grep -q "$1/conf.d" fonts.conf
      export FONTCONFIG_FILE=$PWD/fonts.conf
    }
    expect() {
      actual=$(fc-match -f '%{family[0]}' "$1")
      if [[ $actual != "$2" ]]; then
        printf 'FAIL: %s resolved to %s, expected %s\n' "$1" "$actual" "$2" >&2
        exit 1
      fi
    }
    export HOME=$PWD XDG_CONFIG_HOME=$PWD/home XDG_CACHE_HOME=$PWD/cache
    mkdir -p home/fontconfig/conf.d

    # The default machine installs upstream's file unchanged, where upstream puts it.
    cmp ${etcFonts stock}/conf.d/50-omarchy.conf ${inputs.omarchy}/default/fontconfig/conf.avail/50-omarchy.conf
    use ${etcFonts stock}
    expect 'Liberation Sans:lang=en:charset=9aa8' 'Noto Sans CJK JP'
    expect 'sans\-serif:lang=en:charset=9aa8' 'Noto Sans CJK JP'
    expect 'Liberation Sans:lang=en' 'Liberation Sans'

    # One user's `omarchy font cjk tc` on a ja machine: Han takes TC; Latin and tagged Japanese do not move.
    cp ${userTc} home/fontconfig/conf.d/50-omarchy-input-method.conf
    expect 'Liberation Sans:lang=en:charset=9aa8' 'Noto Sans CJK TC'
    expect 'sans\-serif:lang=en:charset=9aa8' 'Noto Sans CJK TC'
    expect 'serif:lang=en:charset=9aa8' 'Noto Serif CJK TC'
    expect 'monospace:lang=en:charset=9aa8' 'Noto Sans Mono CJK TC'
    expect 'sans\-serif:lang=ja:charset=9aa8' 'Noto Sans CJK JP'
    expect 'Liberation Sans:lang=en' 'Liberation Sans'
    rm home/fontconfig/conf.d/50-omarchy-input-method.conf

    # A custom localConf is layered on top at 51; it no longer replaces Omarchy's rules.
    test -e ${etcFonts custom}/conf.d/50-omarchy.conf
    grep -qx '<fontconfig/>' ${etcFonts custom}/local.conf

    ${lib.concatStringsSep "\n" (
      lib.mapAttrsToList (
        name: suffix:
        let
          etc = etcFonts (machine {
            programs.nixarchy.fonts.cjkDefault = name;
          });
        in
        ''
          use ${etc}
          expect 'sans\-serif:lang=en:charset=9aa8' 'Noto Sans CJK ${suffix}'
          expect 'serif:lang=en:charset=9aa8' 'Noto Serif CJK ${suffix}'
          expect 'monospace:lang=en:charset=9aa8' 'Noto Sans Mono CJK ${suffix}'
          expect 'sans\-serif:lang=ja:charset=9aa8' 'Noto Sans CJK JP'
          expect 'serif:lang=zh-tw:charset=9aa8' 'Noto Serif CJK TC'
          # The rest of the fallback chain (Nerd Font, emoji, Arabic) is untouched.
          chain=$(fc-pattern -c -f '%{family}' 'sans\-serif:lang=en:charset=9aa8')
          [[ $chain == 'Liberation Sans,JetBrainsMono Nerd Font,Noto Color Emoji,Noto Sans CJK ${suffix},'*',Noto Naskh Arabic' ]] ||
            { printf 'FAIL: ${name} family chain is %s\n' "$chain" >&2; exit 1; }
        ''
      ) variants
    )}
    touch "$out"
  ''
