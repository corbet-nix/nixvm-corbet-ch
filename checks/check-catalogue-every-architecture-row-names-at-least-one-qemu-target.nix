# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  check,
  ...
}:
(check "catalogue/every-architecture-row-names-at-least-one-qemu-target"
  (lib.all (a: (a.qemuTargets or [ ]) != [ ]) (lib.attrValues cat.architectures))
  "the NixOS plane selects architectures by QEMU target, not by package name -- a row with no target adds a pacman package on one plane and nothing at all on the other"
)
