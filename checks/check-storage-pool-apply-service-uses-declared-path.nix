# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-storage-pool,
  ...
}:
(check "storage-pool/apply-service-uses-declared-path" (lib.hasInfix
  "--target '/var/lib/libvirt/pools/file-backed'"
  cfg-storage-pool.systemd.services."nixvm-pool-file-backed-apply".script
) "script: ${cfg-storage-pool.systemd.services."nixvm-pool-file-backed-apply".script}")
