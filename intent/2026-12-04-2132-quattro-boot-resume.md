---
status: approved
issue: 2132
---

# Intent: Keep Quattro's Secure Boot wizard off NixOS

The newer Quattro pin adds an Arch boot setup wizard and a post-reboot continuation. The NixOS package must keep boot configuration declarative and retain the already working fallback pin.
