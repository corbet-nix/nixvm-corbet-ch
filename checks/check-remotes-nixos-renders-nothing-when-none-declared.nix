# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-nixos-default-arch,
  ...
}:
(check "remotes/nixos-renders-nothing-when-none-declared"
  (
    !(lib.any (r: lib.hasInfix "libvirt/libvirt.conf" r) cfg-nixos-default-arch.systemd.tmpfiles.rules)
  )
  "a host declaring no remote must not take ownership of libvirt's client config at all. got: ${builtins.toJSON cfg-nixos-default-arch.systemd.tmpfiles.rules}"
)
