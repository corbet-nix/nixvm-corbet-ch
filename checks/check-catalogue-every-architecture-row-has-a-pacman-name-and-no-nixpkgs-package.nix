# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  check,
  ...
}:
(check "catalogue/every-architecture-row-has-a-pacman-name-and-no-nixpkgs-package"
  (lib.all (a: (a.arch or null) != null && (a.nixpkgs or null) == null) (
    lib.attrValues cat.architectures
  ))
  "nixpkgs ships no per-architecture qemu package -- naming one would be inventing a fact; the Arch plane is the only one where a foreign architecture IS a package"
)
