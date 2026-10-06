# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  check,
  ...
}:
(check "catalogue/no-row-is-deliverable-by-nothing" (
  let
    entries = lib.concatMap lib.attrValues [
      cat.daemon
      cat.tools
      cat.architectures
    ];
  in
  lib.all (t: (t.arch or null) != null || (t.nixpkgs or null) != null) entries
) "a row with neither a pacman name nor a nixpkgs attribute resolves to silence on both planes")

# `nixpkgs = null` is only honest when something else on the NixOS plane delivers the entry.
# For the architecture rows that something is the qemu package's own --target-list; a future
# row with neither would be declarable and undeliverable there.
