# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/tpm-block-present-when-enabled" (lib.hasInfix "<tpm model='tpm-crb'>" (
  render (baseGuest // { tpm.enable = true; })
)) "rendered: ${render (baseGuest // { tpm.enable = true; })}")
