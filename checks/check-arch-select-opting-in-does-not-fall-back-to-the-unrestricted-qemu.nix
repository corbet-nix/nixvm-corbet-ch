# SPDX-License-Identifier: MIT OR Apache-2.0
{
  check,
  qemuOf,
  targetListOf,
  cfg-nixos-foreign-arch,
  ...
}:
(check "arch-select/opting-in-does-not-fall-back-to-the-unrestricted-qemu"
  (targetListOf cfg-nixos-foreign-arch != [ ])
  "a qemu with no --target-list flag at all is the build-everything qemu; got flags: ${
    builtins.toJSON ((qemuOf cfg-nixos-foreign-arch).configureFlags or [ ])
  }"
)
