# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  cfg-one-guest,
  ...
}:
(check "one-guest/toplevel-evaluates"
  (builtins.tryEval (
    builtins.seq (builtins.unsafeDiscardStringContext cfg-one-guest.system.build.toplevel.drvPath) true
  )).success
  "expected a fully-specified guest, with its envelope declared in nixhost, to evaluate cleanly"
)
