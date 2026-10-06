# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-one-guest,
  xmlTextOf,
  ...
}:
(check "one-guest/xml-uses-host-bridge-by-default" (lib.hasInfix "<source bridge='examplebr0'/>" (
  xmlTextOf cfg-one-guest "example-guest"
)) "text: ${xmlTextOf cfg-one-guest "example-guest"}")
