# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  arch-tools,
  ...
}:
(check "arch-plane/pacman-lists-cover-every-selected-entry"
  (
    let
      c = arch-tools.nixvm.host;
      named = lib.unique (map (t: t.arch) (lib.filter (t: t.arch != null) c.want));
    in
    lib.sort (a: b: a < b) (c.archPackages ++ c.aurPackages) == lib.sort (a: b: a < b) named
    && lib.length c.want > 0
  )
  "archPackages ++ aurPackages: ${
    builtins.toJSON (arch-tools.nixvm.host.archPackages ++ arch-tools.nixvm.host.aurPackages)
  }"
)

# The NixOS half of the same invariant, on the real catalogue: the libvirtd-delivered rows are
# excluded from the install list even though every one of them names a real nixpkgs attribute.
