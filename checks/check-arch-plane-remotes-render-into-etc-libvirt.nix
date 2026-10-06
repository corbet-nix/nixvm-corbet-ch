# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, arch-remote-only, ... }:
(check "arch-plane/remotes-render-into-etc-libvirt"
  (arch-remote-only.environment.etc ? "libvirt/libvirt.conf")
  "a distro libvirt is built with --sysconfdir=/etc, so this is the file it reads. environment.etc keys: ${builtins.toJSON (builtins.attrNames arch-remote-only.environment.etc)}"
)
