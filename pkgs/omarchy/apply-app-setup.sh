#!/usr/bin/env bash

# omarchy:summary=Name the NixOS option for an app's system setup
# omarchy:args=<app> | --check
# omarchy:hidden=true

# Upstream runs this as root and writes to /etc and /usr. Here the system half
# is configuration, so it names the option instead (#2281).
set -euo pipefail

if (( $# != 1 )); then
  echo "Usage: omarchy-apply-app-setup <app>" >&2
  exit 1
fi

declared() { printf '%s\n' "On NixOS this is part of your configuration:" "" "$@" "" "Then rebuild." >&2; }
database() { exec sudo docker run -d --restart unless-stopped "$@"; }

case $1 in
--check) ;;
chromium | chrome | brave | brave-origin) declared "  programs.chromium.enable = true;" "  programs.chromium.extraOpts = { };" ;;
firefox) declared "  programs.firefox.enable = true;" "  programs.firefox.policies = { };" ;;
edge) ;; # modules/nixos.nix makes Edge's policy folders
zen) echo "NixOS has no option for Zen's policies, so none were set." >&2 ;;
1password)
  declared "  programs.chromium.enable = true;" \
    "  programs.chromium.extensions = [ \"aeblfdkhhhdcdjpifhhbdiojplfjncoa\" ];"
  ;;
nordvpn)
  declared "  services.nordvpn.enable = true;" \
    "  users.users.$(id -un).extraGroups = [ \"nordvpn\" ];"
  ;;
once)
  # As before: the installer stops here instead of opening a half-installed ONCE.
  echo "NixOS has no option for ONCE's background service, so ONCE was not set up." >&2
  exit 1
  ;;
tailscale) declared "  services.tailscale.enable = true;" ;;
lutris) ;; # nixpkgs' Lutris carries its own Python
xbox-controllers) declared "  hardware.xpadneo.enable = true;" ;;
mysql) database -p "127.0.0.1:3306:3306" --name=mysql8 -e MYSQL_ROOT_PASSWORD= -e MYSQL_ALLOW_EMPTY_PASSWORD=true mysql:8.4 ;;
postgresql) database -p "127.0.0.1:5432:5432" --name=postgres18 -e POSTGRES_HOST_AUTH_METHOD=trust postgres:18 ;;
mariadb) database -p "127.0.0.1:3306:3306" --name=mariadb11 -e MARIADB_ROOT_PASSWORD= -e MARIADB_ALLOW_EMPTY_ROOT_PASSWORD=true mariadb:11.8 ;;
redis) database -p "127.0.0.1:6379:6379" --name=redis redis:7 ;;
mongodb) database -p "127.0.0.1:27017:27017" --name mongodb -e MONGO_INITDB_ROOT_USERNAME=admin -e MONGO_INITDB_ROOT_PASSWORD=admin123 mongo:noble ;;
mssql) database -p "127.0.0.1:1433:1433" --name mssql -e MSSQL_PID=Developer -e ACCEPT_EULA=Y -e "MSSQL_SA_PASSWORD=@dmin123" mcr.microsoft.com/mssql/server:2022-CU12-ubuntu-22.04 ;;
*)
  echo "Unknown app: $1" >&2
  exit 1
  ;;
esac
