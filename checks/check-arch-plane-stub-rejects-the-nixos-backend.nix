# SPDX-License-Identifier: MIT OR Apache-2.0
{
  vmHostModule,
  check,
  planeEvalFails,
  ...
}:
(check "arch-plane/stub-rejects-the-nixos-backend"
  (planeEvalFails [
    vmHostModule
    { nixvm.host.enable = true; }
  ])
  "modules/vm-host/nixos.nix evaluated cleanly on a system-manager option surface, which would mean either the stub is not strict or the NixOS backend is not actually setting virtualisation.*"
)

# ...and the positive direction: the Arch backend, same stub, evaluates.
