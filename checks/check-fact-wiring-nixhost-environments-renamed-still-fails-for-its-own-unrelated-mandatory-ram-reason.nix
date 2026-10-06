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
(check
  "fact-wiring/nixhost-environments-renamed-still-fails-for-its-own-unrelated-mandatory-ram-reason"
  (buildFails [
    stubs.hostEnvironmentsRenamedStub
    (quietGuest "example-guest")
  ])
  "expected the build to still fail here too -- NOT because lib.probeFact ever asserts (it defaults to mode = \"warn\", never \"assert\", for this read) but because nixvm's own memoryRequiredAssertions correctly has nothing to resolve against either way. Adopting lib.probeFact must not have silently loosened that pre-existing requirement"
)

# ══ THE BRIDGE REQUIREMENT, AT ITS POINT OF USE ═══════════════════════════════════════════
#
# Both directions of the assertion that moved out of vm-host and into guests. The failing
# direction is the interesting one: a declared guest with no bridge ANYWHERE must not
# silently render `<source bridge=''/>`.
