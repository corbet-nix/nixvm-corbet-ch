# SPDX-License-Identifier: MIT OR Apache-2.0
{ check, planeEvalFails, ... }:
(check "arch-plane/stub-rejects-a-virtualisation-option"
  (planeEvalFails [ { virtualisation.libvirtd.enable = true; } ])
  "the system-manager stand-in accepted virtualisation.libvirtd.enable, so every arch-plane check below is vacuous"
)
