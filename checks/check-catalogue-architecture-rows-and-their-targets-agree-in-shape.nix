# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  system,
  cat,
  check,
  ...
}:
(check "catalogue/architecture-rows-and-their-targets-agree-in-shape"
  (lib.all (a: lib.all (t: lib.hasSuffix "-softmmu" t) a.qemuTargets) (
    lib.attrValues cat.architectures
  ))
  "a `*-user` target is userspace binary emulation (Arch's qemu-user), a different capability entirely from running a guest machine -- this module selects system emulation only"
)

# x86 is deliberately absent from the architecture table: it is the host's own, always built
# on both planes, and must not be something a host can switch off by omitting it from a list.
