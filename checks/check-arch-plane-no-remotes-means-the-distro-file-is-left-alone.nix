# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  resolve,
  check,
  arch-host,
  ...
}:
(check "arch-plane/no-remotes-means-the-distro-file-is-left-alone"
  (!(arch-host.environment.etc ? "libvirt/libvirt.conf"))
  "the path is owned by the distro's own libvirt package -- taking it over unasked would produce a .pacnew on the next upgrade for a host that declared no remote at all. environment.etc keys: ${builtins.toJSON (builtins.attrNames arch-host.environment.etc)}"
)

# ══ lib/resolve.nix, driven with fixtures the real catalogue has no instance of ═══════════
