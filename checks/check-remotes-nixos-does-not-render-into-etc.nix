# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, cfg-nixos-remote, ... }:
(check "remotes/nixos-does-not-render-into-etc" (
  !(cfg-nixos-remote.environment.etc ? "libvirt/libvirt.conf")
) "environment.etc keys: ${builtins.toJSON (builtins.attrNames cfg-nixos-remote.environment.etc)}")
