# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-nixos-remote,
  ...
}:
(check "remotes/nixos-renders-under-var-lib" (lib.any
  (r: lib.hasInfix "L+ /var/lib/libvirt/libvirt.conf" r)
  cfg-nixos-remote.systemd.tmpfiles.rules
) "got tmpfiles rules: ${builtins.toJSON cfg-nixos-remote.systemd.tmpfiles.rules}")
