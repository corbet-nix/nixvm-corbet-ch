# SPDX-License-Identifier: MIT OR Apache-2.0
{
  resolve,
  check,
  allEntries,
  ...
}:
(check "resolve/nixpkgs-list-withholds-libvirtd-delivered-entries" (
  resolve.nixpkgsPackages allEntries == [
    "repo"
    "aurthing"
    "nowhereonarch"
  ]
) "got: ${builtins.toJSON (resolve.nixpkgsPackages allEntries)}")
