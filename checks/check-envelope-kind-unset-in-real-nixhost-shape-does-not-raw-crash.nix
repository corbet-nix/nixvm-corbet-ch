# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  buildFails,
  ...
}:
(check "envelope/kind-unset-in-real-nixhost-shape-does-not-raw-crash"
  (
    let
      noDefaultKindStub = { lib, ... }: {
        options.nixhost.environments = lib.mkOption {
          type = lib.types.attrsOf (
            lib.types.submodule {
              options = {
                kind = lib.mkOption { type = lib.types.str; }; # no default -- matches the real nixhost
                resources.ram.limitMiB = lib.mkOption {
                  type = lib.types.nullOr lib.types.ints.positive;
                  default = null;
                };
                resources.cpu.quotaCores = lib.mkOption {
                  type = lib.types.nullOr (lib.types.either lib.types.int lib.types.float);
                  default = null;
                };
              };
            }
          );
          default = { };
        };
      };
    in
    !(buildFails [
      noDefaultKindStub
      {
        nixvm.host = {
          enable = true;
          bridge = "examplebr0";
        };
        nixhost.environments.example-guest.resources.ram.limitMiB = 2048; # kind left unset
        nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
      }
    ])
  )
  "expected an environment declared with a real-nixhost-shaped (no-default) `kind` left unset, but ram.limitMiB set, to evaluate cleanly -- reading `.kind` must never raw-crash the kind cross-check"
)

# ══ fact-wiring: lib.probeFact through the real module, not just lib/facts.nix's own ══
