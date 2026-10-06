# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  stubs,
  check,
  buildFails,
  ...
}:
(check "remotes/a-quote-in-the-uri-fails"
  (buildFails [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        remotes.vmhost.uri = "qemu+ssh://root@vm\"host.example/system";
      };
    }
  ])
  "a double quote would close the string libvirt is parsing, making the generated file mean something different than it reads here"
)

# ══ THE ARCH PLANE ════════════════════════════════════════════════════════════════════════
#
# NON-VACUITY FIRST. Everything below rests on the claim that
# `stubs.systemManagerPlaneStub` refuses an option system-manager does not have. If it
# quietly accepted them, "the Arch backend sets nothing NixOS-only" would pass for a backend
# that set all of them. These three probes are that proof, and they are permanent rather than
# a one-off manual experiment.
