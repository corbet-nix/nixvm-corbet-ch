# SPDX-License-Identifier: MIT OR Apache-2.0
{
  stubs,
  check,
  buildFails,
  ...
}:
(check "envelope/matching-kind-builds-fine"
  (
    !(buildFails [
      stubs.hostEnvStub
      {
        nixvm.host = {
          enable = true;
          bridge = "examplebr0";
        };
        nixhost.environments.example-guest = {
          kind = "vm";
          resources.ram.limitMiB = 2048;
        };
        nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
      }
    ])
  )
  "kind = vm agreeing with a libvirt guest must not fire -- the check is about disagreement, not about nixhost being present"
)

# --- kind check must not raw-crash when a REAL nixhost-shaped `kind` is left unset ----
# Unlike `stubs.hostEnvStub` (whose `kind` carries a default purely for fixture
# convenience), the real nixhost's `kind` option has NO default at all -- reading it
# when unset raises NixOS's own "option ... accessed but has no value defined" error,
# which a bare `or null` does NOT catch (that idiom only catches a missing ATTRIBUTE,
# not a `throw` raised while computing one that exists but was never given a value).
# This fixture mirrors that real shape exactly (no default on `kind`) to prove the
# `builtins.tryEval` guard in `declaredKind` earns its keep: ram.limitMiB IS set here,
# so the ONLY thing standing between this guest and a clean build is whether reading
# the unset `kind` crashes raw -- it must not.
