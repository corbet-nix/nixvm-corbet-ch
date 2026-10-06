# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-one-guest, ... }:
(check "one-guest/xml-rendered-to-etc" (
  cfg-one-guest.environment.etc ? "nixvm/guests/example-guest.xml"
) "environment.etc keys: ${builtins.toJSON (builtins.attrNames cfg-one-guest.environment.etc)}")
