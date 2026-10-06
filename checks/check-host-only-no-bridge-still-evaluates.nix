# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, buildFails, ... }:
(check "host-only/no-bridge-still-evaluates" (!(buildFails [ { nixvm.host.enable = true; } ]))
  "expected a hypervisor host with no bridge and no guests to evaluate cleanly -- a host with nothing to bridge onto is a real, correct configuration, not a half-finished one"
)

# --- guests-need-a-host (failing direction) ------------------------------------
