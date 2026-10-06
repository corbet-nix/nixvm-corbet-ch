# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/bios-firmware-omits-firmware-attribute" (
  !(lib.hasInfix "firmware='efi'" (render (baseGuest // { firmware = "bios"; })))
) "rendered: ${render (baseGuest // { firmware = "bios"; })}")
