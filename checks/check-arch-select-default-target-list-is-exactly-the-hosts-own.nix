# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  lib,
  check,
  targetListOf,
  expectedNativeTargets,
  cfg-nixos-default-arch,
  ...
}:
(check "arch-select/default-target-list-is-exactly-the-hosts-own"
  (
    targetListOf cfg-nixos-default-arch
    == [ "--target-list=${lib.concatStringsSep "," expectedNativeTargets}" ]
  )
  "expected exactly ${builtins.toJSON expectedNativeTargets} for this host platform; got: ${builtins.toJSON (targetListOf cfg-nixos-default-arch)}"
)

# The failure this catches is the easy mistake: reaching for `pkgs.qemu` when someone asks
# for a foreign architecture. That "works" -- it does include aarch64 -- while also shipping
# every other target, which is precisely what the option exists to prevent.
