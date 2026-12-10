# SPDX-License-Identifier: MIT OR Apache-2.0
# nixvm-seat: a disk that follows its golden's current version (follow / back / release / kept / status); see the header of nixvm-seat.sh. Like
# nixvm-golden it runs the host's `zfs`, `fuser` and `udevadm` from PATH; it brings the golden tool (the current version) and the shell tools it uses.
{
  writeShellApplication,
  coreutils,
  nixvm-golden,
}:
writeShellApplication {
  name = "nixvm-seat";
  runtimeInputs = [
    coreutils
    nixvm-golden
  ];
  text = builtins.readFile ./nixvm-seat.sh;
}
