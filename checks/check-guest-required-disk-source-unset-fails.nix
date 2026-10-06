# SPDX-License-Identifier: MIT OR Apache-2.0
{
  stubs,
  check,
  buildFails,
  ...
}:
(check "guest-required/disk-source-unset-fails" (buildFails [
  stubs.hostEnvStub
  {
    nixvm.host = {
      enable = true;
      bridge = "examplebr0";
    };
    nixhost.environments.example-guest.resources.ram.limitMiB = 2048;
    nixvm.guests.example-guest.disks.vda = { };
  }
]) "expected a disk with no source to fail evaluation, but it succeeded")

# --- the passing guest composes and renders correctly --------------------------
