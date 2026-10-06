# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-one-guest,
  xmlTextOf,
  ...
}:
(check "one-guest/xml-contains-vcpu" (lib.hasInfix "<vcpu placement='static'>4</vcpu>" (
  xmlTextOf cfg-one-guest "example-guest"
)) "text: ${xmlTextOf cfg-one-guest "example-guest"}")
