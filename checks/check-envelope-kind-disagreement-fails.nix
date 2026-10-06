# SPDX-License-Identifier: MIT OR Apache-2.0
{
  stubs,
  check,
  buildFails,
  ...
}:
(check "envelope/kind-disagreement-fails"
  (buildFails [
    stubs.hostEnvStub
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
      };
      nixhost.environments.example-guest = {
        kind = "lxc";
        resources.ram.limitMiB = 2048;
      };
      nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
    }
  ])
  "nixhost calling the same name an lxc container while this module builds a libvirt VM is two declarations disagreeing about what the thing IS -- nixhost would budget an envelope for the wrong kind and this module would read a ceiling meant for something else"
)
