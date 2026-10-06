# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-storage-pool, ... }:
(check "storage-pool/apply-service-rendered"
  (cfg-storage-pool.systemd.services ? "nixvm-pool-file-backed-apply")
  "systemd.services keys: ${builtins.toJSON (builtins.attrNames cfg-storage-pool.systemd.services)}"
)
