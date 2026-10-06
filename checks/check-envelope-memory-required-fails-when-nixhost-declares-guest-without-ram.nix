# SPDX-License-Identifier: MIT OR Apache-2.0
{
  stubs,
  check,
  buildFails,
  ...
}:
(check "envelope/memory-required-fails-when-nixhost-declares-guest-without-ram"
  (buildFails [
    stubs.hostEnvStub
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
      };
      nixhost.environments.example-guest = { };
      nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
    }
  ])
  "expected a guest declared in nixhost.environments but with no ram.limitMiB set to fail evaluation, but it succeeded"
)

# --- a fully-declared envelope renders memory AND vcpu (positive direction) -----
# (also proven above by one-guest/xml-contains-memory + one-guest/xml-contains-vcpu,
# restated here under the envelope/* group for discoverability)
