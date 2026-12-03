---
status: approved
issue: 2083
author: olafkfreund
---

# Intent: Make hand-run gaming removal safe on NixOS

## Problem

The shipped `omarchy-remove-gaming-*` commands can delete launcher and game data after the Arch package remover returns success without removing the application on NixOS. RC3 adds an Epic command that can remove Wine prefixes and local saves. Its Steam command can stop a running session before checking package removal. The declarative Remove menu already follows a different path.

## Proposed outcome

On NixOS, invoking one of the affected commands by hand either uses the existing declarative app-removal route or clearly tells the caller which supported route to use. Game data, launchers and running sessions survive. Verify each affected shipped command from a temporary home, with sentinels and process-operation recorders, on the supported pin and the RC3 candidate. Keep the behavior consistent as RC3 and Edge move forward.

## Affected users and systems

Nixarchy users and scripts that call gaming removal directly. Cover Battle.net, Epic, Heroic, Lutris, Minecraft, Moonlight, RetroArch and Steam where present on the selected pin. Coordinate the Epic port with the independent RC3 promotion PR.

## Constraints

Preserve the existing application mappings and documented declarative Remove menu. Preserve saves, Wine prefixes, launcher configuration and running sessions. Keep Arch package management and unfree policy intact. Test with isolated fixture data and inert command recorders.

## Open questions

None. The spec will select the existing route for each mapped command and define the message for unavailable mappings.
