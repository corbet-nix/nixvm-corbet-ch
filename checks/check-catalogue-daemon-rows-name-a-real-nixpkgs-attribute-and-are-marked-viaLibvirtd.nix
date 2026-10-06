# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  check,
  ...
}:
(check "catalogue/daemon-rows-name-a-real-nixpkgs-attribute-and-are-marked-viaLibvirtd"
  (lib.all (t: (t.nixpkgs or null) != null && (t.viaLibvirtd or false)) (lib.attrValues cat.daemon))
  "the daemon rows exist in nixpkgs and must say so -- what makes them special is not absence but that virtualisation.libvirtd is what delivers them, which is `viaLibvirtd`, not a null"
)
