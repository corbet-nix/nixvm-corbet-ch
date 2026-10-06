# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-facts-no-nixhost-at-all, ... }:
(check "fact-wiring/no-nixhost-composed-has-no-warnings"
  (cfg-facts-no-nixhost-at-all.warnings == [ ])
  "got warnings=${builtins.toJSON cfg-facts-no-nixhost-at-all.warnings}, expected none: state (a) -- nixhost never imported at all -- must stay silent even though the SEPARATE, pre-existing memoryRequiredAssertions correctly still fails this guest's build for its own, unrelated reason"
)
