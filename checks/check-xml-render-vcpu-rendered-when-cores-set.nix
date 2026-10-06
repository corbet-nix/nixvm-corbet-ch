# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/vcpu-rendered-when-cores-set" (lib.hasInfix "<vcpu placement='static'>2</vcpu>" (
  render baseGuest
)) "rendered: ${render baseGuest}")
