# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-host,
  ...
}:
(check "arch-plane/daemon-stance-carries-libvirts-nat-dependency"
  (
    let
      ps = arch-host.nixvm.host.archPackages;
    in
    lib.elem "libvirt" ps && lib.elem "swtpm" ps && lib.elem "dnsmasq" ps
  )
  "libvirt shells out to dnsmasq by name for its default NAT network -- the only network a bridge-less host has -- and it is an OPTIONAL pacman dependency, so nothing else will have pulled it in. got: ${builtins.toJSON arch-host.nixvm.host.archPackages}"
)
