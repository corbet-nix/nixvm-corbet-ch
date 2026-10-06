# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-host,
  ...
}:
(check "arch-plane/default-installs-the-x86-only-qemu"
  (lib.elem "qemu-desktop" arch-host.nixvm.host.archPackages)
  "got: ${builtins.toJSON arch-host.nixvm.host.archPackages}"
)
