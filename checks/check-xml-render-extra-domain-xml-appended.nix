# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/extra-domain-xml-appended" (lib.hasInfix "<serial type='pty'/>" (
  render (baseGuest // { extraDomainXML = "<serial type='pty'/>"; })
)) "rendered: ${render (baseGuest // { extraDomainXML = "<serial type='pty'/>"; })}")
