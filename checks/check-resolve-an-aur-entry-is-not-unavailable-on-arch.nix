# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  resolve,
  check,
  allEntries,
  ...
}:
(check "resolve/an-aur-entry-is-not-unavailable-on-arch" (
  !(lib.elem "aurthing" (resolve.unavailableOnArch allEntries))
) "got: ${builtins.toJSON (resolve.unavailableOnArch allEntries)}")
