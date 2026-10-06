# SPDX-License-Identifier: MIT OR Apache-2.0
{
  stubs,
  check,
  buildFails,
  ...
}:
(check "guests-need-a-host/fails-when-host-disabled"
  (buildFails [
    stubs.hostEnvStub
    {
      nixvm.host.bridge = "examplebr0";
      nixhost.environments.orphan.resources.ram.limitMiB = 1024;
      nixvm.guests.orphan.disks.vda.source = "/dev/zvol/pool/orphan";
    }
  ])
  "expected a guest defined with nixvm.host.enable = false (its own default) to fail evaluation, but it succeeded"
)

# --- guest required fields (failing direction, each named) ---------------------
# Both fixtures below supply a full nixhost envelope so the ONE thing under test --
# disks -- is what actually fails, not a memory ceiling incidentally left unset.
