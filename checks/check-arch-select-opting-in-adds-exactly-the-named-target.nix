# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  targetListOf,
  targetListStr,
  cfg-nixos-foreign-arch,
  ...
}:
(check "arch-select/opting-in-adds-exactly-the-named-target"
  (
    let
      tl = targetListStr cfg-nixos-foreign-arch;
    in
    lib.hasInfix "s390x-softmmu" tl && !(lib.hasInfix "riscv" tl) && !(lib.hasInfix "mips" tl)
  )
  "one architecture was named; the others in the catalogue must not come along with it. got: ${builtins.toJSON (targetListOf cfg-nixos-foreign-arch)}"
)

# ── selecting `images` must not widen the DECLARED architecture stance ────────────────────
#
# `guestfs-tools` pulls libguestfs, which pulls the top-level all-targets `qemu` (~965 MiB)
# into the closure -- measured, and accepted on a host with the space for it. What must NOT
# follow from that is the hypervisor quietly running it: libvirtd execs
# `virtualisation.libvirtd.qemu.package`, and that stays the x86-only build regardless of what
# a tool drags in beside it. The two facts are independent and this check is what keeps them
# that way -- a future backend that "simplified" by pointing libvirtd at the qemu already in
# the closure would pass every other check here.
