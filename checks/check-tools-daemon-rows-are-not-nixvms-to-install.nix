# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  system,
  check,
  cfg-nixos-tools,
  ...
}:
(check "tools/daemon-rows-are-not-nixvms-to-install"
  (
    let
      ns = cfg-nixos-tools.nixvm.host.nixpkgsPackages;
    in
    !(lib.elem "libvirt" ns)
    && !(lib.elem "qemu" ns)
    && !(lib.elem "qemu_kvm" ns)
    && !(lib.elem "swtpm" ns)
    && !(lib.elem "dnsmasq" ns)
  )
  "a daemon row appearing here would be a SECOND copy of a package virtualisation.libvirtd already delivers, and a second owner for one fact. got: ${builtins.toJSON cfg-nixos-tools.nixvm.host.nixpkgsPackages}"
)

# ...and the other half of the same claim, which is the one that makes the null a positive
# statement rather than a hole: they are on the system anyway, from the libvirtd module.
