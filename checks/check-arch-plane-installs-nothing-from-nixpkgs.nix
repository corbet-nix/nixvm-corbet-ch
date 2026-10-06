# SPDX-License-Identifier: MIT OR Apache-2.0
{
  check,
  arch-host,
  arch-tools,
  arch-foreign,
  ...
}:
(check "arch-plane/installs-nothing-from-nixpkgs"
  (
    arch-tools.environment.systemPackages == [ ]
    && arch-foreign.environment.systemPackages == [ ]
    && arch-host.environment.systemPackages == [ ]
  )
  "on a live Arch host /usr/sbin precedes the system-manager Nix profile on PATH, so a nixpkgs copy of a package pacman also has is never the one that runs. got: ${
    builtins.toJSON (map (p: p.pname or p.name or "?") arch-tools.environment.systemPackages)
  }"
)
