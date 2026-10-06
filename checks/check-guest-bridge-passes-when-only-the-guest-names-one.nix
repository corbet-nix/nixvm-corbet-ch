# SPDX-License-Identifier: MIT OR Apache-2.0
{
  pkgs,
  stubs,
  check,
  buildFails,
  ...
}:
(check "guest-bridge/passes-when-only-the-guest-names-one"
  (
    !(buildFails [
      stubs.hostEnvStub
      {
        nixvm.host.enable = true; # still no host bridge
        nixhost.environments.example-guest.resources.ram.limitMiB = 2048;
        nixvm.guests.example-guest = {
          network.bridge = "guestbr0";
          disks.vda.source = "/dev/zvol/pool/example-guest";
        };
      }
    ])
  )
  "a guest that names its own bridge needs nothing from the host -- the requirement is about the value being resolvable, not about which option supplies it"
)

# ══ ARCHITECTURE SELECTION -- NixOS plane ═════════════════════════════════════════════════
#
# The discriminator is QEMU's own `--target-list=` configure flag, read off the derivation:
# `pkgs.qemu_kvm` carries `--target-list=i386-softmmu,x86_64-softmmu`, an override carries
# exactly what it was given, and the unrestricted top-level `pkgs.qemu` carries NO
# `--target-list` flag at all (that is what "every target" looks like). So a check on the
# flag's CONTENT and a check that the flag EXISTS test two different failure modes.
