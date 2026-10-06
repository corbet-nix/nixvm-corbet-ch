# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/tpm-block-absent-by-default" (
  !(lib.hasInfix "<tpm" (render baseGuest))
) "rendered: ${render baseGuest}")
