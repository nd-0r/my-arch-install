#!/usr/bin/env bash

shopt -s extglob
set -e

readonly -A uefi_arch=(
    ['x86_64']='x64'
    ['aarch64']='AA64'
    ['riscv64']='RISCV64'
    ['loongarch64']='LOONGARCH64'
)
efiboot_files=()

_make_common_bootmode_grub_cfg() {
    local _cfg

    install -d -- "${_BUILD_WORKDIR}/grub"

    # Fill GRUB configuration files
    find "${_GRUB_STAGING_DIR}"/configs -type f | {
        while read _cfg; do
            sed "s|%ARCHISO_LABEL%|${ISO_LABEL}|g;
                 s|%ARCHISO_UUID%|${ISO_UUID}|g;
                 s|%INSTALL_DIR%|${ISO_NAME}|g;
                 s|%ARCH%|${ARCH}|g;
                 s|%ARCHISO_SEARCH_FILENAME%|${_SEARCH_FILENAME}|g" \
                "${_cfg}" >"${_BUILD_WORKDIR}/grub/${_cfg##*/}"
        done
    }

    # Prepare grub.cfg that will be embedded inside the GRUB binaries
    IFS='' read -r -d '' grubembedcfg <<'EOF' || true
if ! [ -d "$cmdpath" ]; then
    # On some firmware, GRUB has a wrong cmdpath when booted from an optical disc. During El Torito boot, GRUB is
    # launched from a case-insensitive FAT-formatted EFI system partition, but it seemingly cannot access that partition
    # and sets cmdpath to the whole cd# device which has case-sensitive ISO 9660 + Rock Ridge + Joliet file systems.
    # See https://gitlab.archlinux.org/archlinux/archiso/-/issues/183 and https://savannah.gnu.org/bugs/?62886
    if regexp --set=1:archiso_bootdevice '^\(([^)]+)\)\/?[Ee][Ff][Ii]\/[Bb][Oo][Oo][Tt]\/?$' "${cmdpath}"; then
        set cmdpath="(${archiso_bootdevice})/EFI/BOOT"
        set ARCHISO_HINT="${archiso_bootdevice}"
    fi
fi

# Prepare a hint for the search command using the device in cmdpath
if [ -z "${ARCHISO_HINT}" ]; then
    regexp --set=1:ARCHISO_HINT '^\(([^)]+)\)' "${cmdpath}"
fi

# Search for the ISO volume
if search --no-floppy --set=archiso_device --file '%ARCHISO_SEARCH_FILENAME%' --hint "${ARCHISO_HINT}"; then
    set ARCHISO_HINT="${archiso_device}"
    if probe --set ARCHISO_UUID --fs-uuid "${ARCHISO_HINT}"; then
        export ARCHISO_UUID
    fi
else
    echo "Could not find a volume with a '%ARCHISO_SEARCH_FILENAME%' file on it!"
fi

# Load grub.cfg
if [ "${ARCHISO_HINT}" == 'memdisk' -o -z "${ARCHISO_HINT}" ]; then
    echo 'Could not find the ISO volume!'
elif [ -e "(${ARCHISO_HINT})/boot/grub/grub.cfg" ]; then
    export ARCHISO_HINT
    set root="${ARCHISO_HINT}"
    configfile "(${ARCHISO_HINT})/boot/grub/grub.cfg"
else
    echo "File '(${ARCHISO_HINT})/boot/grub/grub.cfg' not found!"
fi
EOF
    grubembedcfg="${grubembedcfg//'%ARCHISO_SEARCH_FILENAME%'/"${_SEARCH_FILENAME}"}"
    printf '%s\n' "$grubembedcfg" > "${_BUILD_WORKDIR}/grub-embed.cfg"

    # Write grubenv
    printf '%.1024s' \
        "$(printf '# GRUB Environment Block\nNAME=%s\nVERSION=%s\nARCHISO_LABEL=%s\nINSTALL_DIR=%s\nARCH=%s\nARCHISO_SEARCH_FILENAME=%s\n%s' \
            "${ISO_LABEL}" \
            "${ISO_VERSION}" \
            "${ISO_NAME}" \
            "${ISO_NAME}" \
            "${ARCH}" \
            "${_SEARCH_FILENAME}" \
            "$(printf '%0.1s' "#"{1..1024})")" \
        > "${_BUILD_WORKDIR}/grub/grubenv"
}

_make_efibootimg() {
    local -i imgsize_kib=0
    local mkfs_fat_opts=(-C -n ARCHISO_EFI)

    # Calculate the file size in bytes, convert to KiB and round up to the next full MiB with an additional 8 MiB for
    # reserved sectors, file and directory entries and to allow adding custom files when repacking the ISO.
    imgsize_kib="$(du -bcs -- "${efiboot_files[@]}" 2>/dev/null \
        | awk 'function ceil(x){return int(x)+(x>int(x))}
              function byte_to_kib(x){return x/1024}
              function mib_to_kib(x){return x*1024}
              END {print mib_to_kib(ceil((byte_to_kib($1)+8192)/1024))}'
    )"

    # Use FAT32 as early as possible. mkfs.fat selects FAT32 if the size ≥ 512 MiB, but a FAT32 file system can already
    # be created at 36 MiB size (assuming 512 byte logical sector size).
    if (( imgsize_kib >= 36864 )); then
        mkfs_fat_opts+=(-F 32)
    fi

    # The FAT image must be created with mkfs.fat not mformat, as some systems have issues with mformat made images:
    # https://lists.gnu.org/archive/html/grub-devel/2019-04/msg00099.html
    rm -f -- "${_EFIBOOTIMG}"
    if [[ "${quiet}" == "y" ]]; then
        # mkfs.fat does not have a -q/--quiet option, so redirect stdout to /dev/null instead
        # https://github.com/dosfstools/dosfstools/issues/103
        mkfs.fat "${mkfs_fat_opts[@]}" "${_EFIBOOTIMG}" "${imgsize_kib}" >/dev/null
    else
        mkfs.fat "${mkfs_fat_opts[@]}" "${_EFIBOOTIMG}" "${imgsize_kib}"
    fi

    # Create the default/fallback boot path in which a boot loaders will be placed later.
    mmd -i "${_EFIBOOTIMG}" ::/EFI ::/EFI/BOOT
}

_make_bootmode_uefi.grub() {
    local grub_target grubmodules=() files_to_copy=()

    # Get GRUB-specific architecture name
    case "${ARCH}" in
        'aarch64') grub_target='arm64-efi' ;;
        *) grub_target="${ARCH}-efi" ;;
    esac

    _make_common_bootmode_grub_cfg

    # Create EFI binary
    # Module list from https://bugs.archlinux.org/task/71382#comment202911
    grubmodules=(all_video at_keyboard boot btrfs cat chain configfile echo efifwsetup efinet exfat ext2 f2fs fat font \
                 gfxmenu gfxterm gzio halt hfsplus iso9660 jpeg keylayouts linux loadenv loopback lsefi lsefimmap \
                 minicmd normal ntfs ntfscomp part_apple part_gpt part_msdos png read reboot regexp search \
                 search_fs_file search_fs_uuid search_label serial sleep tpm udf usb usbserial_common usbserial_ftdi \
                 usbserial_pl2303 usbserial_usbdebug video xfs zstd)
    grub-mkstandalone -O "$grub_target" \
        --modules="${grubmodules[*]}" \
        --locales="en@quot" \
        --themes="" \
        --sbat=/usr/share/grub/sbat.csv \
        --disable-shim-lock \
        -o "${_BUILD_WORKDIR}/BOOT${uefi_arch[${ARCH}]}.EFI" "boot/grub/grub.cfg=${_BUILD_WORKDIR}/grub-embed.cfg"
    # Add GRUB to the list of files used to calculate the required FAT image size.
    efiboot_files+=("${_BUILD_WORKDIR}/BOOT${uefi_arch[${ARCH}]}.EFI"
                    "${_PACSTRAP_DIR}/usr/share/edk2-shell/${uefi_arch[${ARCH}],,}/Shell_Full.efi")

    # Create IA32 EFI binary for mixed-mode booting on x86_64 systems with IA32 UEFI
    if [[ "${ARCH}" == 'x86_64' ]]; then
        grub-mkstandalone -O i386-efi \
            --modules="${grubmodules[*]}" \
            --locales="en@quot" \
            --themes="" \
            --sbat=/usr/share/grub/sbat.csv \
            --disable-shim-lock \
            -o "${_BUILD_WORKDIR}/BOOTIA32.EFI" "boot/grub/grub.cfg=${_BUILD_WORKDIR}/grub-embed.cfg"
        efiboot_files+=("${_BUILD_WORKDIR}/BOOTIA32.EFI"
                        "${_PACSTRAP_DIR}/usr/share/edk2-shell/ia32/Shell_Full.efi")
    fi

    _make_efibootimg

    # Additionally set up GRUB in ISO 9660. This allows creating a medium for the live environment by using
    # manual partitioning and simply copying the ISO 9660 file system contents.
    # This is not related to El Torito booting and no firmware uses these files.
    install -d -m 0755 -- "${_ISOFS_DIR}/EFI/BOOT"

    # Copy GRUB EFI binary to the default/fallback boot path
    mcopy -i "${_EFIBOOTIMG}" "${_BUILD_WORKDIR}/BOOT${uefi_arch[${ARCH}]}.EFI" "::/EFI/BOOT/BOOT${uefi_arch[${ARCH}]}.EFI"
    install -m 0644 -- "${_BUILD_WORKDIR}/BOOT${uefi_arch[${ARCH}]}.EFI" "${_ISOFS_DIR}/EFI/BOOT/BOOT${uefi_arch[${ARCH}]}.EFI"
    # Set up mixed mode booting for x86_64 systems with IA32 UEFI
    if [[ "${ARCH}" == 'x86_64' ]]; then
        mcopy -i "${_EFIBOOTIMG}" "${_BUILD_WORKDIR}/BOOTIA32.EFI" ::/EFI/BOOT/BOOTIA32.EFI
        install -m 0644 -- "${_BUILD_WORKDIR}/BOOTIA32.EFI" "${_ISOFS_DIR}/EFI/BOOT/BOOTIA32.EFI"
    fi

    # Copy GRUB files
    files_to_copy+=("${_BUILD_WORKDIR}/grub/"*)
    if compgen -G "${_GRUB_STAGING_DIR}/!(*.cfg)" &>/dev/null; then
        files_to_copy+=("${_GRUB_STAGING_DIR}/"!(*.cfg))
    fi
    install -d -m 0755 -- "${_ISOFS_DIR}/boot/grub"
    cp -r --remove-destination -- "${files_to_copy[@]}" "${_ISOFS_DIR}/boot/grub/"

    # edk2-shell based UEFI shell
    if [[ -e "${_PACSTRAP_DIR}/usr/share/edk2-shell/${uefi_arch[${ARCH}],,}/Shell_Full.efi" ]]; then
        mcopy -i "${_EFIBOOTIMG}" \
            "${_PACSTRAP_DIR}/usr/share/edk2-shell/${uefi_arch[${ARCH}],,}/Shell_Full.efi" "::/shell${uefi_arch[${ARCH}],,}.efi"
        install -m 0644 -- "${_PACSTRAP_DIR}/usr/share/edk2-shell/${uefi_arch[${ARCH}],,}/Shell_Full.efi" \
            "${_ISOFS_DIR}/shell${uefi_arch[${ARCH}],,}.efi"
    fi
    if [[ "${ARCH}" == 'x86_64' ]]; then
        # UEFI shell for x86_64 systems with IA32 UEFI
        if [[ -e "${_PACSTRAP_DIR}/usr/share/edk2-shell/ia32/Shell_Full.efi" ]]; then
            mcopy -i "${_EFIBOOTIMG}" "${_PACSTRAP_DIR}/usr/share/edk2-shell/ia32/Shell_Full.efi" ::/shellia32.efi
            install -m 0644 -- "${_PACSTRAP_DIR}/usr/share/edk2-shell/ia32/Shell_Full.efi" "${_ISOFS_DIR}/shellia32.efi"
        fi

        # Copy Memtest86+
        # Only the x64 binary is built. See https://gitlab.archlinux.org/archlinux/packaging/packages/memtest86plus/-/merge_requests/2
        if [[ -e "${_PACSTRAP_DIR}/boot/memtest86+/memtest.efi" ]]; then
            install -d -m 0755 -- "${_ISOFS_DIR}/boot/memtest86+/"
            install -m 0644 -- "${_PACSTRAP_DIR}/boot/memtest86+/memtest.efi" "${_ISOFS_DIR}/boot/memtest86+/memtest.efi"
            install -m 0644 -- "${_PACSTRAP_DIR}/usr/share/licenses/spdx/GPL-2.0-only.txt" "${_ISOFS_DIR}/boot/memtest86+/LICENSE"
        fi
    fi
}
