# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  resolve,
  check,
  qemuOf,
  cfg-nixos-default-arch,
  ...
}:
(check "arch-select/default-is-the-host-cpu-only-qemu"
  ((qemuOf cfg-nixos-default-arch).pname == "qemu-host-cpu-only")
  "expected the empty foreignArchitectures default to resolve to pkgs.qemu_kvm (pname qemu-host-cpu-only), which has a binary cache behind it; got pname: ${(qemuOf cfg-nixos-default-arch).pname}"
)

# Equality, not "does not contain aarch64": the default must be the host's own targets and
# NOTHING else, and only an exact comparison says that about all thirty of them at once.
