# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  evalNixos,
  ...
}:
(check "envelope/absent-nixhost-produces-a-named-assertion-not-a-raw-crash"
  (
    let
      cfg = evalNixos [
        {
          nixvm.host = {
            enable = true;
            bridge = "examplebr0";
          };
          nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
        }
      ];
      failing = builtins.filter (a: !a.assertion) cfg.assertions;
    in
    (builtins.tryEval (builtins.seq (builtins.length failing) true)).success
    && lib.any (
      a: lib.hasInfix "nixhost.environments.example-guest.resources.ram.limitMiB" a.message
    ) failing
  )
  "expected config.assertions itself to evaluate (not raw-crash) and to contain a message naming nixhost.environments.example-guest.resources.ram.limitMiB"
)

# --- nixhost IS imported, but this name's ram.limitMiB is left unset ------------
