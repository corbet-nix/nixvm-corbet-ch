# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-host,
  ...
}:
(check "arch-plane/backend-sets-no-assertion-of-its-own-when-clean"
  (lib.filter (a: !a.assertion) arch-host.assertions == [ ])
  "got failing assertions: ${
    builtins.toJSON (map (a: a.message) (lib.filter (a: !a.assertion) arch-host.assertions))
  }"
)

# ── the x86-only default, on the plane where the accident is 600 MiB ──────────────────────
