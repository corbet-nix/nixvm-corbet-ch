# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  check,
  ...
}:
(check "catalogue/every-entry-names-itself-on-both-channels"
  (
    let
      entries = lib.concatMap lib.attrValues [
        cat.daemon
        cat.tools
        cat.architectures
      ];
    in
    lib.all (t: (t ? arch) && (t ? nixpkgs)) entries
  )
  "both fields must be PRESENT on every row even when one of them is null -- an absent field is a question nobody answered, a null is an answer"
)
