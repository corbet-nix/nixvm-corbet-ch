# SPDX-License-Identifier: MIT OR Apache-2.0
{
  resolve,
  check,
  repoEntry,
  ...
}:
(check "resolve/nixpkgs-list-drops-entries-with-no-nixpkgs-attribute"
  (
    resolve.nixpkgsPackages [
      repoEntry
      {
        name = "noattr";
        arch = "noattr";
        nixpkgs = null;
      }
    ] == [ "repo" ]
  )
  "got: ${
    builtins.toJSON (
      resolve.nixpkgsPackages [
        repoEntry
        {
          name = "noattr";
          arch = "noattr";
          nixpkgs = null;
        }
      ]
    )
  }"
)
