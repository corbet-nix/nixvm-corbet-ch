# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, buildFails, ... }:
(check "envelope/memory-required-fails-without-nixhost-at-all"
  (buildFails [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
      };
      nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
    }
  ])
  "expected a guest with no nixhost import at all to fail evaluation -- a libvirt domain cannot omit <memory>, so unlike nixlxc's identical-looking ceiling this one has no safe absent-state"
)

# The same fixture again, but reading `config.assertions` directly instead of
# `buildFails`'s bare boolean -- proving the CONFIG ITSELF (assertions included)
# evaluates cleanly, through to a friendly, NAMED failure, rather than crashing on
# a raw Nix attribute/type error the moment `config.nixhost` is read on a host that
# never imported it at all. This is the literal, checked form of "a guest still
# evaluates on a host which never imported nixhost": it evaluates far enough to
# produce this exact message, it just never reaches a successful toplevel.
