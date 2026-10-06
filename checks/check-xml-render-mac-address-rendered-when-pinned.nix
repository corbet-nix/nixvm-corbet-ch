# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/mac-address-rendered-when-pinned"
  (lib.hasInfix "<mac address='52:54:00:12:34:56'/>" (
    render (
      baseGuest
      // {
        network = baseGuest.network // {
          macAddress = "52:54:00:12:34:56";
        };
      }
    )
  ))
  "rendered: ${
    render (
      baseGuest
      // {
        network = baseGuest.network // {
          macAddress = "52:54:00:12:34:56";
        };
      }
    )
  }"
)
