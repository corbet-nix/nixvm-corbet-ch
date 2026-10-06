# SPDX-License-Identifier: MIT OR Apache-2.0
{
  stubs,
  check,
  buildFails,
  ...
}:
(check "guest-bridge/fails-when-neither-host-nor-guest-names-one"
  (buildFails [
    stubs.hostEnvStub
    {
      nixvm.host.enable = true; # no bridge
      nixhost.environments.example-guest.resources.ram.limitMiB = 2048;
      nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
    }
  ])
  "expected a declared guest with no bridge on either the host or itself to fail evaluation, but it succeeded"
)
