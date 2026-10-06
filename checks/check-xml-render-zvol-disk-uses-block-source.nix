# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/zvol-disk-uses-block-source" (
  lib.hasInfix "<disk type='block' device='disk'>" (render baseGuest)
  && lib.hasInfix "<source dev='/dev/zvol/pool/unit-test'/>" (render baseGuest)
) "rendered: ${render baseGuest}")
