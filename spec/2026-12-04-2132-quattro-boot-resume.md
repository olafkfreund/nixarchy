---
status: approved
issue: 2132
intent: intent/2026-12-04-2132-quattro-boot-resume.md
---

# Spec: Refuse the two Arch Secure Boot commands

Use the existing NixOS boot refusal for both helpers. Keep their descriptive command metadata and hidden continuation flag. Remove the sudo requirement and the exact Arch-specific menu entry. Leave installer migrations and hardware configuration under their existing ownership. Verify refusal before effects and menu removal on the exact latest pin, then verify the fallback with neither command.
