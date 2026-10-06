# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-host-only,
  ...
}:
(check "host-only/no-guest-apply-services" (
  !(lib.any (n: lib.hasPrefix "nixvm-guest-" n) (lib.attrNames cfg-host-only.systemd.services))
) "systemd.services keys: ${builtins.toJSON (builtins.attrNames cfg-host-only.systemd.services)}")

# --- a hypervisor with NO bridge is a complete configuration ---------------------
# The requirement used to sit on `nixvm.host.enable` itself, which made the one host shape
# this repo's second plane exists for -- a laptop on wireless, with no bridge to offer and
# libvirt's own NAT network instead -- impossible to declare truthfully. See
# modules/guests/default.nix's `bridgeAssertions` for the full reasoning, and the
# guest-bridge/* pair below for where the requirement went.
