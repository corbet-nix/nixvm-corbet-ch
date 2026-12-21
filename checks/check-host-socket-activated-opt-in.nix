# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  evalNixos,
  ...
}:
let
  cfg = evalNixos [
    {
      nixvm.host = {
        enable = true;
        bridge = "examplebr0";
        socketActivated = true;
      };
    }
  ];
  roWantedBy = cfg.systemd.sockets.libvirtd-ro.wantedBy or [ ];
  adminWantedBy = cfg.systemd.sockets.libvirtd-admin.wantedBy or [ ];
in
(check "host-socket-activated/opt-in"
  (
    cfg.nixvm.host.socketActivated
    && cfg.systemd.services.libvirtd.wantedBy == [ ]
    && lib.elem "sockets.target" roWantedBy
    && lib.elem "sockets.target" adminWantedBy
    && cfg.virtualisation.libvirtd.enable
  )
  "got socketActivated=${builtins.toJSON cfg.nixvm.host.socketActivated} libvirtd.wantedBy=${builtins.toJSON cfg.systemd.services.libvirtd.wantedBy} libvirtd-ro.wantedBy=${builtins.toJSON roWantedBy} libvirtd-admin.wantedBy=${builtins.toJSON adminWantedBy} libvirtd.enable=${builtins.toJSON cfg.virtualisation.libvirtd.enable}"
)
