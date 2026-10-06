# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  stubs,
  check,
  evalNixos,
  xmlTextOf,
  ...
}:
(check "envelope/fractional-quota-cores-rounds-up-to-whole-vcpu"
  (lib.hasInfix "<vcpu placement='static'>2</vcpu>" (
    xmlTextOf (evalNixos [
      stubs.hostEnvStub
      {
        nixvm.host = {
          enable = true;
          bridge = "examplebr0";
        };
        nixhost.environments.example-guest = {
          resources.ram.limitMiB = 2048;
          resources.cpu.quotaCores = 1.5;
        };
        nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
      }
    ]) "example-guest"
  ))
  "a libvirt <vcpu> count cannot be fractional, so a 1.5-core ceiling must round UP to 2 whole vCPUs, never down (which would under-provision) and never fail outright"
)

# ── Cross-check: nixhost and this repo must agree on what a name IS ─────────────
