#!/usr/bin/env bash

set -e
set -x

# SYSLINUX MBR (isohybrid) and El Torito
_add_xorrisofs_options_bios.syslinux() {
    xorrisofs_options+=(
        # El Torito boot image for x86 BIOS
        '-eltorito-boot' 'boot/syslinux/isolinux.bin'
        # El Torito boot catalog file
        '-eltorito-catalog' 'boot/syslinux/boot.cat'
        # Required options to boot with ISOLINUX
        '-no-emul-boot' '-boot-load-size' '4' '-boot-info-table'
        # SYSLINUX MBR bootstrap code; does not work without "-eltorito-boot syslinux/isolinux.bin"
        '-isohybrid-mbr' "${_ISOFS_DIR}/boot/syslinux/isohdpfx.bin"
        # When GPT is used, create an additional partition in the MBR (besides 0xEE) for sectors 0–1 (MBR
        # bootstrap code area) and mark it as bootable
        # May allow booting on some systems
        # https://wiki.archlinux.org/title/Partitioning#Tricking_old_BIOS_into_booting_from_GPT
        '--mbr-force-bootable'
        # Move the first partition away from the start of the ISO to match the expectations of partition editors
        # May allow booting on some systems
        # https://dev.lovelyhq.com/libburnia/libisoburn/src/branch/master/doc/partition_offset.wiki
        '-partition_offset' '16'
    )
}

# UEFI boot loader in an attached EFI system partition and El Torito
_add_common_xorrisofs_options_uefi() {
    # Move the first partition away from the start of the ISO, otherwise the GPT will not be valid and ISO 9660
    # partition will not be mountable
    # shellcheck disable=SC2076
    [[ " ${xorrisofs_options[*]} " =~ ' -partition_offset ' ]] || xorrisofs_options+=('-partition_offset' '16')
    # Attach efiboot.img as a second partition and set its partition type to "EFI system partition"
    xorrisofs_options+=('-append_partition' '2' 'C12A7328-F81F-11D2-BA4B-00A0C93EC93B' "${_EFIBOOTIMG}")

    # NOTE: My ISO was booting fine using the "isohybrid-gpt-basdat" and I can't make arrays with my Dockerfile.
    xorrisofs_options+=('-isohybrid-gpt-basdat')
    # MARK: Disabled
    # Ensure GPT is used as some systems do not support UEFI booting without it
    # shellcheck disable=SC2076
    # if [[ ! " ${bootmodes[*]} " =~ ' bios.syslinux ' ]]; then
        # Use valid GPT if BIOS booting support will not be required
        # xorrisofs_options+=('-appended_part_as_gpt')
    # else
        # A valid GPT prevents BIOS booting on some systems, use an invalid GPT instead.
        # If '-isohybrid-gpt-basdat' is specified before '-e', then the appended EFI system partition will have the
        # EFI system partition type ID/GUID in both MBR and GPT. If '-isohybrid-gpt-basdat' is specified after '-e',
        # the appended EFI system partition will have the Microsoft basic data type GUID in GPT.
        # xorrisofs_options+=('-isohybrid-gpt-basdat')
    # fi
    # MARK: End disabled
    # systemd-boot in an attached EFI system partition via El Torito
    xorrisofs_options+=(
        # Start a new El Torito boot entry for UEFI
        '-eltorito-alt-boot'
        # Set the second partition as the El Torito UEFI boot image
        '-e' '--interval:appended_partition_2:all::'
        # Boot image is not emulating floppy or hard disk; required for all known boot loaders
        '-no-emul-boot'
    )

    # Specify where to save the El Torito boot catalog file in case it is not already set by bios.syslinux
    # shellcheck disable=SC2076
    # NOTE: This should not be necessary because the Dockerfile always uses both EFI and BIOS methods.
    # MARK: Disabled
    # [[ " ${bootmodes[*]} " =~ ' bios.' ]] || xorrisofs_options+=('-eltorito-catalog' 'EFI/boot.cat')
    # MARK: End disabled
}

# GRUB in an attached EFI system partition and El Torito
_add_xorrisofs_options_uefi.grub() {
    _add_common_xorrisofs_options_uefi
}

_build_iso_image() {
    local xorriso_options=() xorrisofs_options=()
    local bootmode

    # Do not read xorriso startup files to prevent interference and unintended behavior.
    # For it to work, -no_rc must be the first argument passed to xorriso.
    xorriso_options=('-no_rc')


    # MARK: Disabled
    # if [[ "${quiet}" == "y" ]]; then
        # The when xorriso is run in mkisofs compatibility mode (xorrisofs), the mkisofs option -quiet is interpreted
        # too late (e.g. messages about SOURCE_DATE_EPOCH still get shown).
        # Instead use native xorriso option to silence the output.
        # xorriso_options+=('-report_about' 'SORRY')
    # fi
    # MARK: End disabled

    # Add required xorrisofs options for each boot mode
    _add_xorrisofs_options_bios.syslinux
    _add_xorrisofs_options_uefi.grub

    # Remove 300 KiB padding needed for CDs if the ISO exceeds the max size of a CD
    if (( $(du -s --apparent-size -B1M "${_ISOFS_DIR}/" | awk '{ print $1 }') > 900 )); then
        xorrisofs_options+=('-no-pad')
    fi

    if [[ -e "${_OUTDIR}/${IMAGE_NAME}" ]]; then
        rootfs_name="$(xorriso -indev "${_OUTDIR}/${IMAGE_NAME}" -ls "${ISO_NAME}/${ARCH}" 2>/dev/null \
            | egrep "airootfs.(erofs|sfs)" \
            | tr -d \')"

        xorriso -indev "${_OUTDIR}/${IMAGE_NAME}" \
          -outdev "${_OUTDIR}/${IMAGE_NAME}" \
          -map "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/${rootfs_name}" "/${ISO_NAME}/${ARCH}/${rootfs_name}" \
          -commit
    else
        xorriso "${xorriso_options[@]}" -as mkisofs \
            -iso-level 3 \
            -full-iso9660-filenames \
            -joliet \
            -joliet-long \
            -rational-rock \
            -volid "${ISO_LABEL}" \
            -appid "${ISO_NAME}" \
            -publisher "${ISO_PUBLISHER}" \
            -preparer "prepared by ${ISO_NAME}" \
            "${xorrisofs_options[@]}" \
            -output "${_OUTDIR}/${IMAGE_NAME}" \
            "${_ISOFS_DIR}/"
    fi
    du -h -- "${_OUTDIR}/${IMAGE_NAME}"
}


