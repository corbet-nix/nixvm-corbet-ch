# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  cat,
  check,
  cfg-nixos-tools,
  ...
}:
(check "tools/no-libvirtd-delivered-row-reaches-the-nixos-install-list"
  (
    let
      viaNames = map (t: t.nixpkgs) (lib.filter (t: t.viaLibvirtd or false) (lib.attrValues cat.daemon));
    in
    viaNames != [ ] && !(lib.any (n: lib.elem n cfg-nixos-tools.nixvm.host.nixpkgsPackages) viaNames)
  )
  "these rows name real nixpkgs attributes -- ${
    builtins.toJSON (map (t: t.nixpkgs) (lib.attrValues cat.daemon))
  } -- and installing them alongside virtualisation.libvirtd would put a second, differently-configured QEMU in the closure that nothing ever execs. got: ${builtins.toJSON cfg-nixos-tools.nixvm.host.nixpkgsPackages}"
)

# ══ The catalogue's own shape, so a future edit cannot silently break the above ═══════════
