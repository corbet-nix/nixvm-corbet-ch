# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, buildFails, ... }:
(check "zvol-nossd-gotcha/fails-when-nossd-missing"
  (buildFails [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        storagePools.on-zvol = {
          path = "/mnt/zvol-pool";
          zvolBacked = true;
        };
      };
      fileSystems."/mnt/zvol-pool" = {
        device = "/dev/zvol/pool/dataset";
        fsType = "btrfs";
      };
    }
  ])
  "expected a zvolBacked pool on a btrfs filesystem missing \"nossd\" to fail evaluation, but it succeeded"
)
