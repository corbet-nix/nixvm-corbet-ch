# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, planeEvalFails, ... }:
(check "arch-plane/stub-rejects-boot-kernel-modules"
  (planeEvalFails [ { boot.kernelModules = [ "tun" ]; } ])
  "the system-manager stand-in accepted boot.kernelModules, which system-manager has no namespace for at all"
)
