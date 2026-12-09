# SPDX-License-Identifier: MIT OR Apache-2.0
# nixvm-golden: the versions of a golden VM image (the daily in-place update: open / close / finish / rollback / closed; base; prune); see the
# header of nixvm-golden.sh. It runs the host's `zfs` from PATH (a
# pinned one here could disagree with the loaded kernel module), so it brings only the shell tools it uses.
{
  writeShellApplication,
  coreutils,
  gawk,
  gnugrep,
}:
writeShellApplication {
  name = "nixvm-golden";
  runtimeInputs = [
    coreutils
    gawk
    gnugrep
  ];
  text = builtins.readFile ./nixvm-golden.sh;
}
