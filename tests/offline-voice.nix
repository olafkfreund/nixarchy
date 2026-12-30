# Omarchy's offline voice and dictation, for real and with no network (#2468):
# its own code speaks a sentence, and both recognisers write it down.
{ pkgs }:
let
  inherit (pkgs) omarchy;
  inherit (pkgs.nixarchy-apps) offline-voice omarchy-dictation hex-dictation;
in
pkgs.runCommand "offline-voice"
  {
    nativeBuildInputs = [
      pkgs.python3
      pkgs.gnugrep
      pkgs.util-linux
    ];
  }
  ''
    set -euo pipefail
    export HOME=$PWD/home XDG_RUNTIME_DIR=$PWD/run
    mkdir -p home run
    [[ $(${hex-dictation}/bin/hex --version) == "hex "* ]] || { echo 'FAIL: hex does not start' >&2; exit 1; }

    # The loader, not this check, picks the build for the processor.
    cat > pick.py <<'EOF'
    import ctypes, os, re, subprocess, sys
    ctypes.CDLL(sys.argv[1] + "/lib/omarchy-voice/libomarchy-voice.so")
    maps = open("/proc/self/maps").read()
    fast = re.search(r"x86-64-v3 \(supported", subprocess.check_output([sys.argv[2], "--help"], text=True))
    want = os.path.realpath(sys.argv[1] + "/lib/omarchy-voice/" + ("glibc-hwcaps/x86-64-v3/" if fast else "") + "libptts.so")
    sys.exit(0 if want in maps else f"FAIL: expected {want}")
    EOF
    python3 pick.py ${offline-voice} ${pkgs.glibc}/lib/ld-linux-x86-64.so.2

    # Asked of the source, so that a speech.py lost in packaging fails below.
    if [ ! -e ${omarchy.src}/default/voice/omarchy_voice/speech.py ]; then
      echo 'This Omarchy has no offline voice; checked only that the packages load.'
      touch $out; exit 0
    fi
    # Omarchy's own code; only the profile it reads is this package.
    cp -r --no-preserve=mode ${omarchy}/share/omarchy/default/voice voice
    for f in speech hearing; do
      grep -q '/run/current-system/sw/lib/omarchy' voice/omarchy_voice/$f.py ||
        { echo "FAIL: $f.py does not look in the system profile" >&2; exit 1; }
    done
    sed -i 's|/run/current-system/sw|${offline-voice}|' voice/omarchy_voice/{speech,hearing}.py
    cat > talk.py <<'EOF'
    import array, re, sys
    sys.path.insert(0, "voice")
    from omarchy_voice import hearing, speech
    SAID = "The quick brown fox jumps over the lazy dog."
    assert speech.speaks("woman", "en") and speech.speaks("man", "en") and hearing.hears("en")
    for voice in ("man", "woman"):
        sound = array.array("h", b"".join(speech.stream(SAID, voice)))
        assert len(sound) > speech.SAMPLE_RATE, f"{voice} said {len(sound)} samples"
        # 24 kHz to 16 kHz: every three samples become two.
        low = array.array("h")
        for i in range(0, len(sound) - 3, 3):
            low.append(sound[i])
            low.append((sound[i + 1] + sound[i + 2]) // 2)
        quiet = array.array("h", [0] * 8000)
        pcm = (quiet + low + quiet).tobytes()
        ears = hearing.Hearing()
        ears.connect()
        words = ears.transcribe(pcm)
        print(f"{voice}: {words}")
        assert "quick brown fox jumps over the lazy dog" in words.lower(), words
    open("said.pcm", "wb").write(pcm)
    EOF
    python3 talk.py

    # Dictation as the shortcut runs it: a microphone that plays the sentence, and
    # the text its paste command gets.
    mkdir -p bin
    cat > bin/pw-record <<EOF
    #!${pkgs.runtimeShell}
    ${pkgs.coreutils}/bin/cat $PWD/said.pcm
    ${pkgs.coreutils}/bin/touch $PWD/played
    exec ${pkgs.coreutils}/bin/sleep 60
    EOF
    cat > bin/omarchy-clipboard-paste-text <<EOF
    #!${pkgs.runtimeShell}
    printf '%s\n' "\$*" >> $PWD/pasted
    EOF
    printf '#!${pkgs.runtimeShell}\nexit 1\n' > bin/omarchy-toggle-enabled
    printf '#!${pkgs.runtimeShell}\n! command -v "$1" > /dev/null\n' > bin/omarchy-cmd-missing
    chmod +x bin/*
    export PATH=$PWD/bin:${omarchy-dictation}/bin:$PATH
    dictate=${omarchy}/share/omarchy/bin/omarchy-dictation-dictate
    timeout 60 bash $dictate start
    # why: the recorder and the paste run on their own; both are files to wait for.
    timeout 60 sh -c 'until [ -e played ]; do sleep 0.2; done'
    timeout 60 bash $dictate stop
    timeout 60 sh -c 'until [ -s pasted ]; do sleep 0.2; done'
    cat pasted
    grep -qi -- '--universal .*quick brown fox jumps over the lazy dog' pasted ||
      { echo 'FAIL: dictation did not paste the sentence' >&2; exit 1; }
    touch $out
  ''
