# SPDX-License-Identifier: MIT OR Apache-2.0
{ resolve, check, ... }:
(check "resolve/qemu-targets-keep-the-native-ones-and-deduplicate"
  (
    resolve.qemuTargets
      [ "i386-softmmu" "x86_64-softmmu" ]
      [
        {
          name = "a";
          qemuTargets = [ "aarch64-softmmu" ];
        }
        {
          name = "b";
          qemuTargets = [
            "aarch64-softmmu"
            "arm-softmmu"
          ];
        }
      ] == [
      "i386-softmmu"
      "x86_64-softmmu"
      "aarch64-softmmu"
      "arm-softmmu"
    ]
  )
  "got: ${
    builtins.toJSON (
      resolve.qemuTargets
        [ "i386-softmmu" "x86_64-softmmu" ]
        [
          {
            name = "a";
            qemuTargets = [ "aarch64-softmmu" ];
          }
          {
            name = "b";
            qemuTargets = [
              "aarch64-softmmu"
              "arm-softmmu"
            ];
          }
        ]
    )
  }"
)
