# SPDX-License-Identifier: MIT OR Apache-2.0
# nixvm-replica: a golden received from its update host (pull / follow); see the header of nixvm-replica.sh. It runs the host's `zfs` and `ssh` from
# PATH (the host's ssh configuration carries the destination's user, key and proxy) and brings the golden tool and the shell tools it uses.
{
  writeShellApplication,
  coreutils,
  gawk,
  gnugrep,
  nixvm-golden,
}:
writeShellApplication {
  name = "nixvm-replica";
  runtimeInputs = [
    coreutils
    gawk
    gnugrep
    nixvm-golden
  ];
  text = builtins.readFile ./nixvm-replica.sh;
}
