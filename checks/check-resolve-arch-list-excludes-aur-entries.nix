# SPDX-License-Identifier: MIT OR Apache-2.0
{
  resolve,
  check,
  allEntries,
  ...
}:
(check "resolve/arch-list-excludes-aur-entries" (
  resolve.archPackages allEntries == [
    "repo"
    "daemonish"
  ]
) "got: ${builtins.toJSON (resolve.archPackages allEntries)}")
