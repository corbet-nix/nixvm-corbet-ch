# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  check,
  ...
}:
(check "catalogue/a-null-nixpkgs-attribute-is-always-explained" (
  let
    entries = lib.concatMap lib.attrValues [
      cat.daemon
      cat.tools
      cat.architectures
    ];
  in
  lib.all (t: (t.nixpkgs or null) != null || (t.viaLibvirtd or false)) entries
) "every row without a nixpkgs attribute must say how NixOS gets it instead")
