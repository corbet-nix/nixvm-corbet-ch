# SPDX-License-Identifier: MIT OR Apache-2.0
# nixvm-golden: the versions of a golden VM image (the daily update: open = the freeze / close / rollback / closed; base; prune; accept / accepted / current / wait); see the
# header of nixvm-golden.sh. It runs the host's `zfs` from PATH (a
# pinned one here could disagree with the loaded kernel module), so it brings only the shell tools it uses.
{
  writeShellApplication,
  coreutils,
  gawk,
  gnugrep,
  inotify-tools,
}:
writeShellApplication {
  name = "nixvm-golden";
  runtimeInputs = [
    coreutils
    gawk
    gnugrep
    inotify-tools
  ];
  text = builtins.readFile ./nixvm-golden.sh;
}
