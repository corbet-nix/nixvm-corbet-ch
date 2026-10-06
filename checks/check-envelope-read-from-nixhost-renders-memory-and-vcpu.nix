# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-one-guest,
  xmlTextOf,
  ...
}:
(check "envelope/read-from-nixhost-renders-memory-and-vcpu"
  (
    let
      text = xmlTextOf cfg-one-guest "example-guest";
    in
    lib.hasInfix "<memory unit='MiB'>8192</memory>" text
    && lib.hasInfix "<vcpu placement='static'>4</vcpu>" text
  )
  "the ceiling must come from nixhost.environments.<name>.resources, matched by name -- this module declares no envelope of its own"
)

# --- cpu.quotaCores absent: the <vcpu> element is omitted, not defaulted --------
