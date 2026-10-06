# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, planeEvalFails, ... }:
(check "arch-plane/stub-rejects-filesystems"
  (planeEvalFails [
    {
      fileSystems."/mnt/x" = {
        device = "/dev/sdz1";
        fsType = "btrfs";
      };
    }
  ])
  "the system-manager stand-in accepted fileSystems -- the option the zvol/nossd assertion reads, and the reason that assertion is NixOS-only"
)

# The whole NixOS backend, against the same stub. It must fail, because it is the module that
# legitimately does set NixOS-only options -- this is the negative control for the positive
# check immediately after it.
