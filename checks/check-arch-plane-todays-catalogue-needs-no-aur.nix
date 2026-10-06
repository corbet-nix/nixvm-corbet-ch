# SPDX-License-Identifier: MIT OR Apache-2.0
{
  check,
  arch-tools,
  arch-foreign,
  ...
}:
(check "arch-plane/todays-catalogue-needs-no-aur" (
  arch-tools.nixvm.host.aurPackages == [ ] && arch-foreign.nixvm.host.aurPackages == [ ]
) "got: ${builtins.toJSON arch-tools.nixvm.host.aurPackages}")

# ── the Arch plane's own delivery of pools and remotes ────────────────────────────────────
