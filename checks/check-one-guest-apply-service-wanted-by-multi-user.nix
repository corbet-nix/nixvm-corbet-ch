# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-one-guest,
  ...
}:
(check "one-guest/apply-service-wanted-by-multi-user"
  (lib.elem "multi-user.target"
    cfg-one-guest.systemd.services."nixvm-guest-example-guest-apply".wantedBy
  )
  "wantedBy: ${
    builtins.toJSON cfg-one-guest.systemd.services."nixvm-guest-example-guest-apply".wantedBy
  }"
)

# --- guest network.bridge override wins over the host default ------------------
