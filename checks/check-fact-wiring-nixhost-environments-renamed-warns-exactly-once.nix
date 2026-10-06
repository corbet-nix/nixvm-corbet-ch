# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  stubs,
  resolve,
  check,
  buildFails,
  quietGuest,
  cfg-facts-nixhost-renamed,
  render,
  ...
}:
(check "fact-wiring/nixhost-environments-renamed-warns-exactly-once"
  (
    let
      w = cfg-facts-nixhost-renamed.warnings;
    in
    lib.length w == 1
    && lib.hasInfix "nixhost.environments" (lib.head w)
    && lib.hasInfix "nixhost" (lib.head w)
  )
  "got warnings=${builtins.toJSON cfg-facts-nixhost-renamed.warnings}, expected exactly one, naming nixhost.environments -- the decoy renames it to nixhost.workloads while nixhost itself IS composed. This is the one this whole group exists for: before lib.probeFact, this exact case was indistinguishable from state (a) above -- both silently produced the same ambiguous assertion message and no way to tell them apart"
)
