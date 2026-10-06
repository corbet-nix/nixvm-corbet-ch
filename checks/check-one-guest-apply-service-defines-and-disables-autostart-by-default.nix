# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  cfg-one-guest,
  ...
}:
(check "one-guest/apply-service-defines-and-disables-autostart-by-default" (
  let
    script = cfg-one-guest.systemd.services."nixvm-guest-example-guest-apply".script;
  in
  lib.hasInfix "virsh define /etc/nixvm/guests/example-guest.xml" script
  && lib.hasInfix "autostart --disable 'example-guest'" script
) "script: ${cfg-one-guest.systemd.services."nixvm-guest-example-guest-apply".script}")
