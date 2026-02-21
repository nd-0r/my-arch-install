#!/usr/bin/env bash

set -e

cert_list=()
gpg_sender=
gpg_key=

# Create a squashfs image and place it in the ISO 9660 file system.
# $@: options to pass to mksquashfs
_run_mksquashfs() {
    local mksquashfs_options=() image_path="${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/airootfs.sfs"
    rm -f -- "${image_path}"
    [[ ! "${quiet}" == "y" ]] || mksquashfs_options+=('-no-progress' '-quiet')
    mksquashfs "$@" "${image_path}" -noappend "${airootfs_image_tool_options[@]}" "${mksquashfs_options[@]}"
}

# Create an ext4 image containing the root file system and pack it inside a squashfs image.
# Save the squashfs image on the ISO 9660 file system.
_mkairootfs_ext4+squashfs() {
    local ext4_hash_seed mkfs_ext4_options=()

    ext4_hash_seed="$(uuidgen --sha1 --namespace 93a870ff-8565-4cf3-a67b-f47299271a96 \
        --name "${SOURCE_DATE_EPOCH} ext4 hash seed")"
    mkfs_ext4_options=(
        '-d' "${_PACSTRAP_DIR}"
        '-O' '^has_journal,^resize_inode'
        '-E' "lazy_itable_init=0,root_owner=0:0,hash_seed=${ext4_hash_seed}"
        '-m' '0'
        '-F'
        '-U' 'clear'
    )
    rm -f -- "${_PACSTRAP_DIR}.img"
    mkfs.ext4 "${mkfs_ext4_options[@]}" -- "${_PACSTRAP_DIR}.img" 32G

    install -d -m 0755 -- "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}"
    _run_mksquashfs "${_PACSTRAP_DIR}.img"
    rm -- "${_PACSTRAP_DIR}.img"
}

# Create a squashfs image containing the root file system and saves it on the ISO 9660 file system.
_mkairootfs_squashfs() {
    install -d -m 0755 -- "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}"
    _run_mksquashfs "${_PACSTRAP_DIR}"
}

# Create an EROFS image containing the root file system and saves it on the ISO 9660 file system.
_mkairootfs_erofs() {
    local mkfs_erofs_options=('--quiet')

    install -d -m 0755 -- "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}"
    local image_path="${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/airootfs.erofs"
    rm -f -- "${image_path}"
    mkfs_erofs_options+=('-U' '00000000-0000-0000-0000-000000000000' "${airootfs_image_tool_options[@]}")
    mkfs.erofs "${mkfs_erofs_options[@]}" -- "${image_path}" "${_PACSTRAP_DIR}"
}

# Create checksum file for the rootfs image.
_mkchecksum() {
    cd -- "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}"
    if [[ -e "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/airootfs.sfs" ]]; then
        sha512sum airootfs.sfs > airootfs.sha512
    elif [[ -e "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/airootfs.erofs" ]]; then
        sha512sum airootfs.erofs > airootfs.sha512
    fi
    cd -- "${OLDPWD}"
}

_cms_sign_artifact() {
    local artifact="${1}"
    local openssl_flags=(
        "-sign"
        "-binary"
        "-nocerts"
        "-noattr"
        "-outform" "DER" "-out" "${artifact}.cms.sig"
        "-in" "${artifact}"
        "-signer" "${cert_list[0]}"
        "-inkey" "${cert_list[1]}"
    )

    if (( ${#cert_list[@]} > 2 )); then
        openssl_flags+=("-certfile" "${cert_list[2]}")
    fi

    rm -f -- "${artifact}.cms.sig"

    openssl cms "${openssl_flags[@]}"
}

# GPG sign the root file system image.
_mk_pgp_signature() {
    local gpg_options=()
    local airootfs_image_filename="${1}"
    _msg_info "Signing rootfs image using GPG..."

    rm -f -- "${airootfs_image_filename}.sig"
    # Add gpg sender option if the value is provided
    [[ -z "${gpg_sender}" ]] || gpg_options+=('--sender' "${gpg_sender}")
    # always use the .sig file extension, as that is what mkinitcpio-archiso's hooks expect
    gpg --batch --no-armor --no-include-key-block --output "${airootfs_image_filename}.sig" --detach-sign \
        --default-key "${gpg_key}" "${gpg_options[@]}" "${airootfs_image_filename}"
    _msg_info "Done!"
}

_prepare_airootfs_image() {
    "_mkairootfs_${AIROOTFS_IMAGE_TYPE}"
    _mkchecksum

    if [[ -e "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/airootfs.sfs" ]]; then
        airootfs_image_filename="${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/airootfs.sfs"
    elif [[ -e "${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/airootfs.erofs" ]]; then
        airootfs_image_filename="${_ISOFS_DIR}/${ISO_NAME}/${ARCH}/airootfs.erofs"
    fi

    if [[ -n "${gpg_key}" ]]; then
        _mk_pgp_signature "${airootfs_image_filename}"
    fi
    if [[ -v cert_list ]]; then
        _cms_sign_artifact "${airootfs_image_filename}"
    fi
}


