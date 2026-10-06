# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-one-guest,
  xmlTextOf,
  ...
}:
(check "one-guest/xml-contains-memory" (lib.hasInfix "<memory unit='MiB'>8192</memory>" (
  xmlTextOf cfg-one-guest "example-guest"
)) "text: ${xmlTextOf cfg-one-guest "example-guest"}")
