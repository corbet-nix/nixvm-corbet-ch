# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-host,
  ...
}:
(check "arch-plane/default-installs-no-foreign-arch-package" (
  !(lib.any (p: lib.hasPrefix "qemu-system-" p) arch-host.nixvm.host.archPackages)
) "got: ${builtins.toJSON arch-host.nixvm.host.archPackages}")

# Named explicitly rather than left to the prefix check above: these two are the packages a
# host acquires the full emulator set THROUGH, and `qemu-full` does not match `qemu-system-*`.
