# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/name-and-bridge-escaped" (
  lib.hasInfix "<name>unit-test-guest</name>" (render baseGuest)
  && lib.hasInfix "<source bridge='examplebr0'/>" (render baseGuest)
) "rendered: ${render baseGuest}")

# --- vcpu is the one field the caller may legitimately hand this file `null` ----
