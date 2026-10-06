# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/graphics-block-absent-when-disabled"
  (
    !(lib.hasInfix "<graphics" (
      render (
        baseGuest
        // {
          graphics = baseGuest.graphics // {
            enable = false;
          };
        }
      )
    ))
  )
  "rendered: ${
    render (
      baseGuest
      // {
        graphics = baseGuest.graphics // {
          enable = false;
        };
      }
    )
  }"
)
