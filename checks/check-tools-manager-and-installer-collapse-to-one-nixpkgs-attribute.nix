# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-nixos-tools,
  pkgNames,
  ...
}:
(check "tools/manager-and-installer-collapse-to-one-nixpkgs-attribute" (
  cfg-nixos-tools.nixvm.host.nixpkgsPackages == [
    "virt-manager"
    "virt-viewer"
  ]
  && lib.length (lib.filter (n: n == "virt-manager") (pkgNames cfg-nixos-tools)) == 1
) "nixpkgsPackages: ${builtins.toJSON cfg-nixos-tools.nixvm.host.nixpkgsPackages}")

# The daemon rows carry `nixpkgs = null` on purpose, so nixvm must contribute none of them...
