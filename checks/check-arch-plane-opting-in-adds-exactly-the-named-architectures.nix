# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-foreign,
  ...
}:
(check "arch-plane/opting-in-adds-exactly-the-named-architectures" (
  let
    ps = arch-foreign.nixvm.host.archPackages;
  in
  lib.elem "qemu-system-aarch64" ps
  && lib.elem "qemu-system-riscv" ps
  && !(lib.elem "qemu-system-s390x" ps)
  && lib.elem "qemu-desktop" ps
) "got: ${builtins.toJSON arch-foreign.nixvm.host.archPackages}")
