# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-one-guest,
  xmlTextOf,
  ...
}:
(check "one-guest/xml-defaults-to-localtime-clock" (lib.hasInfix "<clock offset='localtime'/>" (
  xmlTextOf cfg-one-guest "example-guest"
)) "text: ${xmlTextOf cfg-one-guest "example-guest"}")
