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
      };
    }
  ];
  # nixpkgs only declares libvirtd.socket into sockets.target by default;
  # libvirtd-ro and libvirtd-admin are absent unless this module adds them,
  # and libvirtd.service keeps its multi-user.target wantedBy.
  roWantedBy =
    if cfg.systemd.sockets ? "libvirtd-ro" then cfg.systemd.sockets.libvirtd-ro.wantedBy else null;
  adminWantedBy =
    if cfg.systemd.sockets ? "libvirtd-admin" then
      cfg.systemd.sockets.libvirtd-admin.wantedBy
    else
      null;
  roInSocketsTarget = roWantedBy != null && lib.elem "sockets.target" roWantedBy;
  adminInSocketsTarget = adminWantedBy != null && lib.elem "sockets.target" adminWantedBy;
in
(check "host-socket-activated/default-off"
  (
    !cfg.nixvm.host.socketActivated
    && cfg.systemd.services.libvirtd.wantedBy != [ ]
    && !roInSocketsTarget
    && !adminInSocketsTarget
  )
  "got socketActivated=${builtins.toJSON cfg.nixvm.host.socketActivated} libvirtd.wantedBy=${builtins.toJSON cfg.systemd.services.libvirtd.wantedBy} libvirtd-ro.wantedBy=${builtins.toJSON roWantedBy} libvirtd-admin.wantedBy=${builtins.toJSON adminWantedBy}"
)
