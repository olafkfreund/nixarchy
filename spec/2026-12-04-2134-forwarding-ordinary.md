---
status: approved
issue: 2134
intent: intent/2026-12-04-2134-forwarding-ordinary.md
---

# Spec: Check forwarding state on ordinary launches

The command channel may mount private launch data without agent forwarding. Verify that neither the forwarding record nor SSH forwarding socket exists on an ordinary launch. Check record absence as guest root. Preserve signature, data exposure, cleanup and revocation assertions.
