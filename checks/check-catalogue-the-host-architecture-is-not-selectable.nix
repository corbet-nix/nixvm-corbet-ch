# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  check,
  ...
}:
(check "catalogue/the-host-architecture-is-not-selectable" (
  !(cat.architectures ? x86) && !(cat.architectures ? x86_64) && !(cat.architectures ? i386)
) "architecture keys: ${builtins.toJSON (lib.attrNames cat.architectures)}")
