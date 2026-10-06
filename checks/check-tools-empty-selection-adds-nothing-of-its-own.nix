# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-nixos-default-arch,
  pkgNames,
  ...
}:
(check "tools/empty-selection-adds-nothing-of-its-own" (
  cfg-nixos-default-arch.nixvm.host.nixpkgsPackages == [ ]
  && !(lib.elem "virt-manager" (pkgNames cfg-nixos-default-arch))
  && !(lib.elem "virt-viewer" (pkgNames cfg-nixos-default-arch))
) "nixpkgsPackages: ${builtins.toJSON cfg-nixos-default-arch.nixvm.host.nixpkgsPackages}")
