# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  system,
  check,
  targetListOf,
  targetListStr,
  expectedNativeTargets,
  cfg-nixos-foreign-arch,
  ...
}:
(check "arch-select/the-hosts-own-targets-survive-opting-in"
  (lib.all (t: lib.hasInfix t (targetListStr cfg-nixos-foreign-arch)) expectedNativeTargets)
  "asking for a foreign architecture must ADD to the host's own targets, never replace them -- a host that can no longer run its own architecture is not a hypervisor. expected all of ${builtins.toJSON expectedNativeTargets} in ${builtins.toJSON (targetListOf cfg-nixos-foreign-arch)}"
)

# ══ TOOLING -- NixOS plane ════════════════════════════════════════════════════════════════
#
# `environment.systemPackages` on a real NixOS system is the whole base closure plus whatever
# `virtualisation.libvirtd` itself adds, so it can only ever be asked about MEMBERSHIP. What
# nixvm itself chose is `nixvm.host.nixpkgsPackages`, and the two are checked separately on
# purpose: the first says the selection arrived, the second says nothing arrived that was not
# selected.
