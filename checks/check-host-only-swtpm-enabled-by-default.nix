# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-host-only, ... }:
(check "host-only/swtpm-enabled-by-default" cfg-host-only.virtualisation.libvirtd.qemu.swtpm.enable
  "got: ${builtins.toJSON cfg-host-only.virtualisation.libvirtd.qemu.swtpm.enable}"
)
