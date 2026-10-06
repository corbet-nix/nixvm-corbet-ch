# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  resolve,
  check,
  cfg-nixos-tools,
  render,
  ...
}:
(check "tools/no-warning-on-todays-catalogue" (cfg-nixos-tools.warnings == [ ])
  "a warning here means a lib/toolchain.nix nixpkgs attribute does not resolve or does not force -- fix the catalogue, do not pin around it. got: ${builtins.toJSON cfg-nixos-tools.warnings}"
)

# ══ REMOTE CONNECTIONS -- NixOS plane ═════════════════════════════════════════════════════
#
# nixpkgs builds libvirt with `--sysconfdir=/var/lib`, so the client config it reads is
# /var/lib/libvirt/libvirt.conf. A file at /etc/libvirt/libvirt.conf on this plane is read by
# nothing at all -- which is why the wrong-path check below is as load-bearing as the right
# one, and why the two planes render the same text to different places.
