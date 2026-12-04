---
status: approved
issue: 2132
intent: intent/2026-12-04-2132-quattro-sleep-lock.md
---

# Quattro sleep-lock compatibility

## Design

Pin the shell IPC executable while retaining each upstream helper's deadline. Disable the new Tiny logout selector explicitly in the packaged helper, consistent with the existing unavailable Tiny commands and UWSM hook. Preserve the full desktop's graphical-session lifetime. Record migration `1796371830` as unnecessary on Nixarchy and keep the system-only migrations out of the user runner.

Record the new Arch AMD tools as optional native equivalents that the installer does not add globally. Preserve the disabled browser prewarming boundary by refusing the new ExecStop helper. Keep the other new commands within their existing optional user paths and test the RetroArch install fixture with its packaged theme dependency.

## Verification

Prove the IPC command targets the packaged shell and the full desktop still locks when a user environment contains the unused Tiny variable. Run the old and new package, compatibility ledgers, related RetroArch and menu checks, and the existing sleep-lock integration before advancing the candidate. Use the official Edge gates for publication.
