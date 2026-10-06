# SPDX-License-Identifier: MIT OR Apache-2.0
{
  system,
  check,
  buildFails,
  ...
}:
(check "remotes/bad-alias-name-fails-by-name"
  (buildFails [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        remotes."has a space".uri = "qemu+ssh://root@vmhost.example/system";
      };
    }
  ])
  "libvirt reads an alias up to the first character outside [a-zA-Z0-9_-] and resolves that prefix, so a name with a space fails silently at runtime rather than loudly at eval -- unless this assertion catches it first"
)
