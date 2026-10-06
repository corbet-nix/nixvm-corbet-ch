# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-guest-own-bridge,
  xmlTextOf,
  ...
}:
(check "guest-own-bridge/xml-uses-guest-override-not-host-default"
  (lib.hasInfix "<source bridge='otherbr0'/>" (xmlTextOf cfg-guest-own-bridge "example-guest"))
  "text: ${xmlTextOf cfg-guest-own-bridge "example-guest"}"
)

# --- autostart = true reaches the apply service without --disable -------------
