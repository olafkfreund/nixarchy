---
title: Try it in a VM
---

# Try it in a VM

Before you give nixarchy a disk, you can give it a window. `#try` boots the
same installer ISO a release ships, in a local UEFI VM, and you answer the
wizard yourself — the install you are practising is the install you will do.

This page is the one thing the repository explained and the site did not
(#831). If you are already installing for real,
[Getting Started](getting-started) and [The ISO in depth](the-iso) are the
pages you want.

## With Nix

```sh
nix run github:olafkfreund/nixarchy#try            # network image, ~2 GB download
```

The image fetches the desktop from binary caches while installing. It writes a
`nixarchy-try.qcow2` in the current directory, up to 32 GB.

When the install finishes:

| | |
|---|---|
| `-- --boot` | start the system you just installed, from that disk |
| `-- --fresh` | wipe it and install again |
| `-- --memory` | shrink the 8 GB default |
| `-- --help` | the rest |

## What it refuses to do quietly

Everything heavy is announced before it starts, and the things that cannot
work are refused rather than attempted:

- **A download or a source build?** It says which. If the commit you are on
  has no cached image, it falls back to the latest release's prebuilt,
  install-tested one — verified against that release's checksums — instead of
  compiling for hours without telling you.
- **RAM and disk** are checked first: 8 GB by default, `--memory` to shrink.
- **`/dev/kvm`** is checked. Without it the VM still runs, with a loud
  warning, several times slower.
- **No display?** It serves the screen over VNC on `127.0.0.1:5900` rather
  than dying.

## Without Nix, from any Linux

`#try` is a `nix run` app, so it needs Nix. On Ubuntu, Fedora, Arch or
anything else, a script needs only `qemu` and `curl` from your own package
manager:

```sh
curl -fLO https://raw.githubusercontent.com/olafkfreund/nixarchy/main/installer/try-nixarchy.sh
less try-nixarchy.sh          # it is going to download an image and start a VM
bash try-nixarchy.sh
```

It fetches the latest release's installer image, checks it against that
release's own `SHA256SUMS`, and boots it in a UEFI VM. `--boot`, `--fresh`
and `--help` work as above.

It takes the **latest release** and cannot resolve a particular commit. If
you have Nix, `#try` is the better door and says so.

## The ready-made VM image

If you want to skip the installer and boot straight into the system, each
release also ships its installed disk as a VM image:

```sh
nix run github:olafkfreund/nixarchy#try -- --image   # with Nix
installer/try-nixarchy.sh --image                    # without Nix, from any Linux
```

The image is the release's disk, already installed. It ships with no account,
no SSH service or host keys, and no password from the machine that built it.
On first boot, a wizard on the console asks for your keyboard layout, user,
hostname, timezone and password, rebuilds the system offline from the store
already on the disk, and starts the login screen.

Both launchers fetch `SHA256SUMS-vm` and the split image parts it names, verify
each part against `SHA256SUMS-vm`, join them, verify the joined file against
`SHA256SUMS-vm`, and decompress it to `nixarchy-vm.qcow2` in the working
directory. A missing part, a corrupt part, or a mismatched joined digest is
refused before any VM starts.

A few things to know:

- **`--image` owns `nixarchy-vm.qcow2`.** It refuses `--boot` and `--fresh`,
  which act on `nixarchy-try.qcow2`. Running `--image` a second time boots the
  `nixarchy-vm.qcow2` already on disk without downloading again; delete
  `nixarchy-vm.qcow2` to fetch a fresh copy.
- **Standalone script dependency:** `installer/try-nixarchy.sh` needs `zstd`
  only when run with `--image`. (`#try` brings its own.)
- **Architecture:** the image is `x86_64`. On Apple Silicon (for example in
  UTM), it runs under emulation and is slow.

## After it is installed, on real hardware

A VM cannot answer the questions that need the machine itself. From inside a
running session:

```sh
nix run github:olafkfreund/nixarchy#verify
```

It asks what no VM check can — hardware rendering, Bluetooth pairing, the
RetroArch cores — and **prints what it found rather than a verdict**, because
the answers depend on hardware nobody else has.
[How this is tested](how-this-is-tested) explains which layer answers what,
and why some questions only a person can settle.

## Where to go next

- It worked and you want it for real: [Getting Started](getting-started)
- You want to keep Windows on the same disk:
  [Dual boot](dual-boot-install)
- You want the install to answer its own questions:
  [Unattended installs](unattended-installs)
- Something went wrong: [Troubleshooting](troubleshooting)
