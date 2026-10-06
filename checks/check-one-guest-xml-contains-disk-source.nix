# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-one-guest,
  xmlTextOf,
  ...
}:
(check "one-guest/xml-contains-disk-source" (lib.hasInfix "/dev/zvol/pool/example-guest" (
  xmlTextOf cfg-one-guest "example-guest"
)) "text: ${xmlTextOf cfg-one-guest "example-guest"}")
