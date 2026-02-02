#!/usr/bin/env bash
# shellcheck disable=SC2034
iso_name="andor_arch"
iso_label=""
iso_publisher="Andrew Orals <https://andreworals.com>"
iso_application=""
iso_version=$(date '+%Y_%m_%d')
install_dir="arch"
buildmodes=('iso')
bootmodes=('bios.syslinux'
           'uefi.grub')
pacman_conf="pacman.conf"
airootfs_image_type="erofs"
airootfs_image_tool_options=('-zlzma,109' -E 'ztailpacking')
bootstrap_tarball_compression=(zstd -c -T0 --long -19)
file_permissions=(
  ["/etc/shadow"]="0:0:400"
)
