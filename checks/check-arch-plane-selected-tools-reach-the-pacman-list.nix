# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-tools,
  ...
}:
(check "arch-plane/selected-tools-reach-the-pacman-list" (
  let
    ps = arch-tools.nixvm.host.archPackages;
  in
  lib.all (p: lib.elem p ps) [
    "virt-manager"
    "virt-install"
    "virt-viewer"
    "guestfs-tools"
    "cloud-image-utils"
    "osinfo-db"
  ]
) "got: ${builtins.toJSON arch-tools.nixvm.host.archPackages}")
