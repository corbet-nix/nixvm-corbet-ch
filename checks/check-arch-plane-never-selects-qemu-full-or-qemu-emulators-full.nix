# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-host,
  arch-foreign,
  ...
}:
(check "arch-plane/never-selects-qemu-full-or-qemu-emulators-full"
  (
    let
      ps = arch-host.nixvm.host.archPackages ++ arch-foreign.nixvm.host.archPackages;
    in
    !(lib.elem "qemu-full" ps) && !(lib.elem "qemu-emulators-full" ps)
  )
  "got: ${
    builtins.toJSON (arch-host.nixvm.host.archPackages ++ arch-foreign.nixvm.host.archPackages)
  }"
)
