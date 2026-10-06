# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  cfg-zvol-pool-ok,
  ...
}:
(check "zvol-nossd-gotcha/passes-when-nossd-present"
  (builtins.tryEval (
    builtins.seq (builtins.unsafeDiscardStringContext cfg-zvol-pool-ok.system.build.toplevel.drvPath) true
  )).success
  "expected a zvolBacked pool whose filesystem already carries \"nossd\" to evaluate cleanly"
)
