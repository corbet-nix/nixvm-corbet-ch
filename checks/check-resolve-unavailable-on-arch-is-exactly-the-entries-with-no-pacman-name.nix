# SPDX-License-Identifier: MIT OR Apache-2.0
{
  resolve,
  check,
  allEntries,
  ...
}:
(check "resolve/unavailable-on-arch-is-exactly-the-entries-with-no-pacman-name" (
  resolve.unavailableOnArch allEntries == [ "nowhereonarch" ]
) "got: ${builtins.toJSON (resolve.unavailableOnArch allEntries)}")

# THE ARCH-SIDE ANTI-SHADOWING INVARIANT, as arithmetic: the pacman lists and the
# nixpkgs-only list are disjoint, and between them they account for every selected entry.
# No entry may fall in both (two copies of one tool) or in neither (silently undeliverable).
