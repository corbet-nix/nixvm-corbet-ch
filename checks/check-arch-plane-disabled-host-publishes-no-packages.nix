# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, arch-disabled, ... }:
(check "arch-plane/disabled-host-publishes-no-packages"
  (arch-disabled.nixvm.host.archPackages == [ ] && arch-disabled.nixvm.host.aurPackages == [ ])
  "a host that never enabled the stance must publish an empty list, not the catalogue. got: ${builtins.toJSON arch-disabled.nixvm.host.archPackages}"
)

# A null reaching the pacman list is not a cosmetic defect: `pacman -S` is handed a literal
# "null", fails on "target not found", and takes every other package in the same converge
# down with it.
