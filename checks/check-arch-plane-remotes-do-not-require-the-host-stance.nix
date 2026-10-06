# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, arch-remote-only, ... }:
(check "arch-plane/remotes-do-not-require-the-host-stance" (
  (arch-remote-only.environment.etc ? "libvirt/libvirt.conf")
  && arch-remote-only.nixvm.host.archPackages == [ ]
) "arch packages: ${builtins.toJSON arch-remote-only.nixvm.host.archPackages}")
