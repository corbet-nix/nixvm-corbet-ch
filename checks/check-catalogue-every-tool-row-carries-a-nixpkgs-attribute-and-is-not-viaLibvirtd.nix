# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  resolve,
  check,
  ...
}:
(check "catalogue/every-tool-row-carries-a-nixpkgs-attribute-and-is-not-viaLibvirtd"
  (lib.all (t: (t.nixpkgs or null) != null && !(t.viaLibvirtd or false)) (lib.attrValues cat.tools))
  "a selectable tool with no nixpkgs attribute would resolve to silence on the NixOS plane; one marked viaLibvirtd would be withheld from the install list and never arrive at all"
)
