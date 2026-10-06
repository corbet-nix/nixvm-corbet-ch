# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/vcpu-omitted-when-cores-null"
  (
    !(lib.hasInfix "<vcpu" (
      render (
        baseGuest
        // {
          cpu = baseGuest.cpu // {
            cores = null;
          };
        }
      )
    ))
  )
  "rendered: ${
    render (
      baseGuest
      // {
        cpu = baseGuest.cpu // {
          cores = null;
        };
      }
    )
  }"
)
