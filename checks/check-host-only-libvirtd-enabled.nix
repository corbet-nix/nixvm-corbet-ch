# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-host-only, ... }:
(check "host-only/libvirtd-enabled" cfg-host-only.virtualisation.libvirtd.enable
  "got: ${builtins.toJSON cfg-host-only.virtualisation.libvirtd.enable}"
)
