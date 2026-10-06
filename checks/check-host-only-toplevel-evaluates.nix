# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  cfg-host-only,
  ...
}:
(check "host-only/toplevel-evaluates"
  (builtins.tryEval (
    builtins.seq (builtins.unsafeDiscardStringContext cfg-host-only.system.build.toplevel.drvPath) true
  )).success
  "expected a host with nixvm.host.enable + bridge set to evaluate cleanly"
)
