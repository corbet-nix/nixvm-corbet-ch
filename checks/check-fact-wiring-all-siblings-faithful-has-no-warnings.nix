# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-one-guest, ... }:
(check "fact-wiring/all-siblings-faithful-has-no-warnings" (cfg-one-guest.warnings == [ ])
  "got warnings=${builtins.toJSON cfg-one-guest.warnings}, expected none: nixhost composed with its real, un-renamed shape and a full envelope must produce zero warnings"
)
