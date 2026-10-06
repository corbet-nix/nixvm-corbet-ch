# SPDX-License-Identifier: MIT OR Apache-2.0
{
  lib,
  check,
  baseGuest,
  render,
  ...
}:
(check "xml-render/file-disk-uses-file-source"
  (
    let
      xml = render (
        baseGuest
        // {
          disks.vda = baseGuest.disks.vda // {
            sourceType = "file";
            source = "/var/lib/libvirt/pools/x/disk0.qcow2";
          };
        }
      );
    in
    lib.hasInfix "<disk type='file' device='disk'>" xml
    && lib.hasInfix "<source file='/var/lib/libvirt/pools/x/disk0.qcow2'/>" xml
  )
  "rendered: ${
    render (
      baseGuest
      // {
        disks.vda = baseGuest.disks.vda // {
          sourceType = "file";
          source = "/var/lib/libvirt/pools/x/disk0.qcow2";
        };
      }
    )
  }"
)
