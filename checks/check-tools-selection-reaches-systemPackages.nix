# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-nixos-tools,
  pkgNames,
  ...
}:
(check "tools/selection-reaches-systemPackages" (lib.elem "virt-viewer" (
  pkgNames cfg-nixos-tools
)) "got: ${builtins.toJSON (pkgNames cfg-nixos-tools)}")

# `manager` and `installer` are two catalogue rows (they are two packages on Arch) that name
# ONE nixpkgs attribute, so the resolution must de-duplicate rather than list it twice.
