# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  resolve,
  check,
  allEntries,
  ...
}:
(check "resolve/every-entry-is-in-exactly-one-arch-channel"
  (
    let
      pac = resolve.archPackages allEntries ++ resolve.aurPackages allEntries;
      only = resolve.unavailableOnArch allEntries;
      named = map (t: t.arch) (lib.filter (t: t.arch != null) allEntries);
    in
    lib.sort (a: b: a < b) pac == lib.sort (a: b: a < b) named
    && lib.length pac + lib.length only == lib.length allEntries
    && !(lib.any (t: (t.arch or null) != null && lib.elem t.name only) allEntries)
  )
  "pacman: ${
    builtins.toJSON (resolve.archPackages allEntries ++ resolve.aurPackages allEntries)
  } nixpkgs-only: ${builtins.toJSON (resolve.unavailableOnArch allEntries)}"
)

# TWO exclusions from the NixOS install list, meaning opposite things: `nixpkgs = null` is an
# entry nixpkgs has no package for; `viaLibvirtd` is one it HAS and that libvirtd already
# delivers. This fixture set has one of the latter and none of the former, so the check below
# pins the viaLibvirtd half specifically.
