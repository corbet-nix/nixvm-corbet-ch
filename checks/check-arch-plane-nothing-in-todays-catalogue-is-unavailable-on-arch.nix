# SPDX-License-Identifier: MIT OR Apache-2.0
{
  check,
  arch-tools,
  arch-foreign,
  ...
}:
(check "arch-plane/nothing-in-todays-catalogue-is-unavailable-on-arch" (
  arch-tools.nixvm.host.unavailableOnArch == [ ] && arch-foreign.nixvm.host.unavailableOnArch == [ ]
) "got: ${builtins.toJSON arch-tools.nixvm.host.unavailableOnArch}")

# ...and the coverage half of the same claim: the two pacman lists between them name every
# selected entry, so nothing is silently undeliverable on that plane either.
