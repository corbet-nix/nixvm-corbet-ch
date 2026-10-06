# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  system,
  check,
  cfg-nixos-tools,
  pkgNames,
  ...
}:
(check "tools/daemon-rows-arrive-from-the-libvirtd-module-instead"
  (
    let
      names = pkgNames cfg-nixos-tools;
    in
    lib.elem "libvirt" names && lib.elem "qemu-host-cpu-only" names
  )
  "the daemon rows are marked `viaLibvirtd` and therefore withheld from this module's own install list -- which is only safe while virtualisation.libvirtd really does put them on the system. If that stops being true the marking becomes a genuine gap and this module ships a host with no libvirt at all. got: ${builtins.toJSON (pkgNames cfg-nixos-tools)}"
)
