# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-guest-autostart,
  render,
  ...
}:
(check "guest-autostart/apply-service-omits-disable-flag" (
  let
    script = cfg-guest-autostart.systemd.services."nixvm-guest-example-guest-apply".script;
  in
  lib.hasInfix "autostart  'example-guest'" script
) "script: ${cfg-guest-autostart.systemd.services."nixvm-guest-example-guest-apply".script}")

# --- storage pools render an idempotent apply service ---------------------------
