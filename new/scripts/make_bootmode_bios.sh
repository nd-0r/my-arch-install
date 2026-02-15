#!/usr/bin/env bash

shopt -s extglob
set -e

_make_bootmode_bios.syslinux() {
    install -d -m 0755 -- "${_ISOFS_DIR}/boot/syslinux"
    find "${_SYSLINUX_STAGING_DIR}"/configs -type f | {
        while read _cfg; do
            sed "s|%ARCHISO_LABEL%|${ISO_LABEL}|g;
                 s|%ARCHISO_UUID%|${ISO_UUID}|g;
                 s|%INSTALL_DIR%|${ISO_NAME}|g;
                 s|%ARCH%|${ARCH}|g" \
                "${_cfg}" >"${_ISOFS_DIR}/boot/syslinux/${_cfg##*/}"
        done
    }
    install -m 0644 -- "${_SYSLINUX_STAGING_DIR}/syslinux-splash.png" "${_ISOFS_DIR}/boot/syslinux/"
    install -m 0644 -- "${_PACSTRAP_DIR}/usr/lib/syslinux/bios/"*.c32 "${_ISOFS_DIR}/boot/syslinux/"
    install -m 0644 -- "${_PACSTRAP_DIR}/usr/lib/syslinux/bios/lpxelinux.0" "${_ISOFS_DIR}/boot/syslinux/"
    install -m 0644 -- "${_PACSTRAP_DIR}/usr/lib/syslinux/bios/memdisk" "${_ISOFS_DIR}/boot/syslinux/"

    if [[ -e "${_ISOFS_DIR}/boot/syslinux/hdt.c32" ]]; then
        install -d -m 0755 -- "${_ISOFS_DIR}/boot/syslinux/hdt"
        if [[ -e "${_PACSTRAP_DIR}/usr/share/hwdata/pci.ids" ]]; then
            gzip -cn9 "${_PACSTRAP_DIR}/usr/share/hwdata/pci.ids" > \
                "${_ISOFS_DIR}/boot/syslinux/hdt/pciids.gz"
        fi
        find "${_PACSTRAP_DIR}/usr/lib/modules" -name 'modules.alias' -print -exec gzip -cn9 '{}' ';' -quit > \
            "${_ISOFS_DIR}/boot/syslinux/hdt/modalias.gz"
    fi

    # Add other aditional/extra files to ${install_dir}/boot/
    if [[ -e "${_PACSTRAP_DIR}/boot/memtest86+/memtest.bin" ]]; then
        install -d -m 0755 -- "${_ISOFS_DIR}/boot/memtest86+/"
        # rename for PXE: https://wiki.archlinux.org/title/Syslinux#Using_memtest
        install -m 0644 -- "${_PACSTRAP_DIR}/boot/memtest86+/memtest.bin" "${_ISOFS_DIR}/boot/memtest86+/memtest"
        install -m 0644 -- "${_PACSTRAP_DIR}/usr/share/licenses/spdx/GPL-2.0-only.txt" "${_ISOFS_DIR}/boot/memtest86+/LICENSE"
    fi

    install -d -m 0755 -- "${_ISOFS_DIR}/boot/syslinux"
    install -m 0644 -- "${_PACSTRAP_DIR}/usr/lib/syslinux/bios/isolinux.bin" "${_ISOFS_DIR}/boot/syslinux/"
    install -m 0644 -- "${_PACSTRAP_DIR}/usr/lib/syslinux/bios/isohdpfx.bin" "${_ISOFS_DIR}/boot/syslinux/"
}
