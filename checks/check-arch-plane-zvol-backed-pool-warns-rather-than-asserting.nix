# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-pool-zvol,
  ...
}:
(check "arch-plane/zvol-backed-pool-warns-rather-than-asserting" (
  lib.any (w: lib.hasInfix "nossd" w && lib.hasInfix "on-zvol" w) arch-pool-zvol.warnings
  && lib.filter (a: !a.assertion) arch-pool-zvol.assertions == [ ]
) "warnings: ${builtins.toJSON arch-pool-zvol.warnings}")
