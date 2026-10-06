# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  system,
  check,
  arch-remote-only,
  ...
}:
(check "arch-plane/remotes-render-the-declared-uri-as-an-alias" (
  let
    t = arch-remote-only.environment.etc."libvirt/libvirt.conf".text;
  in
  lib.hasInfix "uri_aliases" t && lib.hasInfix ''"vmhost=qemu+ssh://root@vmhost.example/system"'' t
) "got: ${arch-remote-only.environment.etc."libvirt/libvirt.conf".text}")

# Driving someone else's hypervisor and being one are separate capabilities: this fixture
# sets `remotes` with `enable` left false, and must get the alias file and NO packages.
