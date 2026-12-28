package main

import (
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// The person's OMARCHY_SHELL_IPC_TIMEOUT is the limit; without a usable one it is upstream's 2 s.
func TestNixarchyShellIPCTimeout(t *testing.T) {
	for value, want := range map[string]time.Duration{
		"":     2 * time.Second,
		"junk": 2 * time.Second,
		"0s":   2 * time.Second,
		"13s":  14 * time.Second,
	} {
		t.Setenv("OMARCHY_SHELL_IPC_TIMEOUT", value)
		if got := shellIPCTimeout(); got != want {
			t.Errorf("limit for %q = %v, want %v", value, got, want)
		}
	}

	stubs := t.TempDir()
	writeStub(t, stubs, "omarchy-shell", "sleep 3")
	t.Setenv("PATH", stubs+":"+os.Getenv("PATH"))
	t.Setenv("OMARCHY_SHELL_IPC_TIMEOUT", "10s")
	if !shellIPC("ping") {
		t.Error("a shell that answers after 3 s was given up on, with 10 s allowed")
	}
}

// A chosen icon theme survives a theme change; the stock ones become Adwaita.
func TestNixarchyIconThemeIsKept(t *testing.T) {
	tmp := t.TempDir()
	theme := filepath.Join(tmp, ".local/state/omarchy/current/theme")
	if err := os.MkdirAll(theme, 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(filepath.Join(theme, "colors.toml"), []byte("background = \"#1a1b26\"\n"), 0o644); err != nil {
		t.Fatal(err)
	}
	log := filepath.Join(tmp, "log")
	stubs := filepath.Join(tmp, "bin")
	if err := os.MkdirAll(stubs, 0o755); err != nil {
		t.Fatal(err)
	}
	writeStub(t, stubs, "gsettings", `case $1 in get) echo "'$ICON'" ;; *) echo "$*" >> "$LOG" ;; esac`)
	t.Setenv("HOME", tmp)
	t.Setenv("LOG", log)
	t.Setenv("PATH", stubs)
	t.Setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path=/nonexistent")

	for icon, wantSet := range map[string]bool{
		"Papirus-Dark": false,
		"":             true,
		"hicolor":      true,
		"Yaru-blue":    true,
	} {
		os.Remove(log)
		t.Setenv("ICON", icon)
		if err := cmdSetGnome(nil, cmdIO{stdout: io.Discard, stderr: io.Discard}); err != nil {
			t.Fatal(err)
		}
		calls, err := os.ReadFile(log)
		if err != nil {
			t.Fatal(err)
		}
		if got := strings.Contains(string(calls), "icon-theme Adwaita"); got != wantSet {
			t.Errorf("icon theme %q: set to Adwaita = %v, want %v\n%s", icon, got, wantSet, calls)
		}
	}
}
