# SPDX-License-Identifier: MIT OR Apache-2.0
{
  stubs,
  check,
  buildFails,
  ...
}:
(check "envelope/cpu-quota-absent-still-builds"
  (
    !(buildFails [
      stubs.hostEnvStub
      {
        nixvm.host = {
          enable = true;
          bridge = "examplebr0";
        };
        nixhost.environments.example-guest.resources.ram.limitMiB = 2048;
        nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
      }
    ])
  )
  "a guest with a declared memory ceiling but no cpu.quotaCores must still evaluate -- CPU, unlike memory, has a safe absent state"
)

# --- a fractional quotaCores rounds UP to the smallest whole vCPU count ---------
