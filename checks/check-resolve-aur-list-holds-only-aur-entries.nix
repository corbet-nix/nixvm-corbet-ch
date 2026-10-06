# SPDX-License-Identifier: MIT OR Apache-2.0
{
  resolve,
  check,
  allEntries,
  ...
}:
(check "resolve/aur-list-holds-only-aur-entries" (
  resolve.aurPackages allEntries == [ "aurthing" ]
) "got: ${builtins.toJSON (resolve.aurPackages allEntries)}")

# The AUR is a valid ARCH source, not a fallback to nixpkgs: an `aur = true` entry must go to
# the AUR list and must NOT also be claimed as one Arch cannot deliver.
