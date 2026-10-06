# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  stubs,
  check,
  evalNixos,
  ...
}:
(check "guest-bridge/failure-names-the-guest-not-the-host"
  (
    let
      cfg = evalNixos [
        stubs.hostEnvStub
        {
          nixvm.host.enable = true;
          nixhost.environments.example-guest.resources.ram.limitMiB = 2048;
          nixvm.guests.example-guest.disks.vda.source = "/dev/zvol/pool/example-guest";
        }
      ];
      failing = builtins.filter (a: !a.assertion) cfg.assertions;
    in
    lib.any (a: lib.hasInfix "nixvm.guests.example-guest.network.bridge" a.message) failing
  )
  "the message must name the guest that has no bridge -- on a host with several guests, only one of which declines to say, naming the host instead sends the reader to the wrong file"
)
