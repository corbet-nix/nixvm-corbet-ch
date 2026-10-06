# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  stubs,
  check,
  evalNixos,
  xmlTextOf,
  render,
  ...
}:
(check "envelope/cpu-quota-absent-omits-vcpu-element"
  (
    !(lib.hasInfix "<vcpu" (
      xmlTextOf (evalNixos [
        stubs.hostEnvStub
        {
          nixvm.host = {
            enable = true;
            bridge = "examplebr0";
          };
          nixhost.environments.example-guest.resources.ram.limitMiB = 2048;
          nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
        }
      ]) "example-guest"
    ))
  )
  "with no cpu.quotaCores declared in nixhost there is no ceiling to render: libvirt's own upstream default applies, not a number this module invented"
)
