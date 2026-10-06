# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-storage-pool,
  ...
}:
(check "storage-pool/autostart-false-reaches-disable-flag" (lib.hasInfix
  "pool-autostart 'file-backed' --disable"
  cfg-storage-pool.systemd.services."nixvm-pool-file-backed-apply".script
) "script: ${cfg-storage-pool.systemd.services."nixvm-pool-file-backed-apply".script}")

# --- the known zvol/btrfs/nossd gotcha, both directions -------------------------
