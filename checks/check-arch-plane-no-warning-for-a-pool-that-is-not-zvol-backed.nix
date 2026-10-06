# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  evalArch,
  ...
}:
(check "arch-plane/no-warning-for-a-pool-that-is-not-zvol-backed"
  (
    (evalArch [
      {
        nixvm.host = {
          enable = true;
          storagePools.plain = {
            path = "/var/lib/libvirt/pools/plain";
          };
        };
      }
    ]).warnings == [ ]
  )
  "the warning is about an unCHECKABLE claim, not about pools -- a pool that never claimed zvolBacked has nothing to warn about"
)
