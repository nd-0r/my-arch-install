#!/usr/bin/env bash
#
# Copyright (C) 2020 David Runge <dvzrv@archlinux.org>
#
# SPDX-License-Identifier: GPL-3.0-or-later
#
# A simple script to run an archiso image using qemu. The image can be booted
# using BIOS or UEFI.
#
# Modified 2026 by Andrew Orals <ahuman@andreworals.com> to run on MacOS.
#
# Requirements:
# - qemu
# - docker

set -eu

print_help() {
    local usagetext
    IFS='' read -r -d '' usagetext <<EOF || true
Usage:
    ${app_name} [options]

Options:
    -A [arch]       change architecture (defaults to the host architecture; supports: x86_64, i686, aarch64 and riscv64)
    -a              set accessibility support using brltty
    -b              set boot type to 'BIOS'
    -d              set image type to hard disk instead of optical disc
    -h              print help
    -i [image]      image to boot into
    -m              use the provided directory as a 9p device
    -s              use Secure Boot (only relevant when using UEFI)
    -t              use provided file as target for install disk
    -u              set boot type to 'UEFI' (default)
    -v              use VNC display (instead of default SDL)
    -x              set size of target for install disk
    -c [image]      attach an additional optical disc image (e.g. for cloud-init)

Example:
    Run an image using UEFI:
    $ run_archiso -i archiso-2020.05.23-x86_64.iso
EOF
    printf '%s' "${usagetext}"
}

cleanup_working_dir() {
    if [[ -d "${working_dir}" && "${workdir_clean}" == 1 ]]; then
        rm -rf -- "${working_dir}"
    fi
}

get_ovmf_files() {
  local edk2_dir="${working_dir}/edk2"
  if [[ ! -d "${edk2_dir}" ]]; then
    mkdir "${edk2_dir}"
    docker buildx build -f ./Dockerfile.edk2 --output type=local,dest="${edk2_dir}" . || rmdir "${edk2_dir}"
  fi
}

create_hdd() {
    if [[ ! -e "${target_disk_file}" ]]; then
        printf "Creating new target_disk_file: %s" "${target_disk_file}" >&2
        qemu-img create -f qcow2 "${target_disk_file}" "${target_disk_size}"
    else
        printf "Using existing target_disk_file: %s" "${target_disk_file}" >&2
    fi
}

check_architecture() {
    if [[ "$boot_type" == 'bios' ]]; then
        if [[ "$arch" != @('i686'|'x86_64') ]]; then
            printf '[%s] Error: Unsupported architecture for the BIOS boot method: %s\n' "$app_name" "$arch" >&2
            printf '[%s] Error: The BIOS boot method is supported on: %s\n' "$app_name" 'x86_64 i686' >&2
            exit 1
        fi
    else
        if ! [[ -v ovmf_code["$arch"] && -v ovmf_vars["$arch"] ]]; then
            printf '[%s] Error: Unsupported architecture for the UEFI boot method: %s\n' "$app_name" "$arch" >&2
            printf '[%s] Error: The UEFI boot method is supported on: %s\n' "$app_name" "${!ovmf_code[*]}" >&2
            exit 1
        elif ! [[ -f "${ovmf_code[$arch]}" && -f "${ovmf_vars[$arch]}" ]]; then
            printf '[%s] ERROR: %s not found. Install OVMF for %s.\n' "$app_name" "${ovmf_vars[$arch]}" "$arch" >&2
            exit 1
        fi
    fi

    case "$arch" in
        i686) qemu_command='qemu-system-i386' ;;
        *) qemu_command="qemu-system-${arch}" ;;
    esac
    if ! command -v "$qemu_command" %>/dev/null; then
        printf '[%s] ERROR: %s not found. Install QEMU for %s.\n' "$app_name" "$qemu_command" "$arch" >&2
        exit 1
    fi
}

check_image() {
    if [[ -z "$image" ]]; then
        printf '[%s] WARNING: Image name is empty.\n' "$app_name" >&2
    fi
    if [[ ! -z "$image" && ! -f "$image" ]]; then
        printf '[%s] ERROR: Image file (%s) does not exist.\n' "$app_name" "$image" >&2
        exit 1
    fi
}

run_image() {
    local -a qemu_options

    # Set default qemu options
    qemu_options=(
        -boot 'order=d,menu=on,reboot-timeout=5000'
        -m "size=3072,slots=0,maxmem=$((3072*1024*1024))"
        -cpu max
        -smp 4
        -k en-us
        -name 'archiso'
        -device 'virtio-scsi-pci,id=scsi0'
        -display "${display}"
        -device ich9-intel-hda
        -device 'hda-output,audiodev=snd0'
        -audiodev 'coreaudio,id=snd0'
        -device 'virtio-net-pci,romfile=,netdev=net0'
        -netdev 'user,id=net0,hostfwd=tcp::60022-:22'
        -device qemu-xhci
        -device usb-kbd
        -device usb-mouse
        -device usb-tablet
        -serial stdio
        -no-reboot
    )

    if [[ -n "${image}" ]]; then
        qemu_options+=(
            -device "scsi-${mediatype%rom},bus=scsi0.0,drive=${mediatype}0"
            -drive "id=${mediatype}0,if=none,format=raw,media=${mediatype/hd/disk},read-only=on,file=${image}"
        )
    fi

    # Use Hypervisor.framework acceleration if possible
    if [[ "$arch" == "$(uname -m)" || ( "$arch" == 'i686' && "$(uname -m)" == 'x86_64' ) ]]; then
        qemu_options+=(-accel hvf)
    fi

    # Set architecture-specific options
    case "$arch" in
        x86_64|i686)
            qemu_options=(
                -machine "type=q35,usb=on"
                -global ICH9-LPC.disable_s3=1
                -vga virtio
                "${qemu_options[@]}"
            )
            ;;
        aarch64|riscv64)
            qemu_options=(
                -machine "type=virt,usb=on,acpi=on"
                -device 'virtio-gpu-pci,id=video0'
                "${qemu_options[@]}"
            )
            ;;
    esac

    if [[ "$boot_type" == 'uefi' ]]; then
        # Doesn't matter if we copy the ovmf files because we copy from docker if they don't exist.
        qemu_options+=(
            '-drive' "if=pflash,format=raw,unit=0,file=${ovmf_code[$arch]},read-only=on"
            '-drive' "if=pflash,format=raw,unit=1,file=${ovmf_vars[$arch]}"
        )

        if (( secure_boot )); then
            printf '[%s] Using Secure Boot\n' "$app_name"
            qemu_options+=('-global' 'driver=cfi.pflash01,property=secure,value=on')
        else
            qemu_options+=('-global' 'driver=cfi.pflash01,property=secure,value=off')
        fi
    fi

    if (( accessibility )); then
        qemu_options+=(
            '-chardev' 'braille,id=brltty'
            '-device' 'usb-braille,id=usbbrl,chardev=brltty'
        )
    fi

    if [[ -n "${oddimage}" ]]; then
        qemu_options+=(
            '-device' 'scsi-cd,bus=scsi0.0,drive=cdrom1'
            '-drive' "id=cdrom1,if=none,format=raw,media=cdrom,read-only=on,file=${oddimage}"
        )
    fi

    if (( use_vnc )); then
        qemu_options+=(-vnc 'vnc=0.0.0.0:13,vnc=[::]:0')
    fi

    if [[ -n "${mount_dir}" ]]; then
        qemu_options+=('-virtfs' local,path="${mount_dir}",security_model=none,mount_tag=hostshare)
    fi


    # Mount a boot disk for the installation
    qemu_options+=(
        -drive file="${target_disk_file}",format=qcow2,if=none,id=disk0
        -device ahci,id=ahci
        -device ide-hd,drive=disk0,bus=ahci.0
    )

    "$qemu_command" "${qemu_options[@]}"
}

readonly app_name="${0##*/}"
arch="$(uname -m)"
image=''
oddimage=''
declare -i accessibility=0
boot_type='uefi'
mediatype='cdrom'
declare -i secure_boot=0
declare -i use_vnc=0
display='cocoa'
qemu_command=''
working_dir="$(mktemp -dt run_archiso.XXXXXXXXXX)"
declare -i workdir_clean=1
declare -A ovmf_code=(['x86_64']="${working_dir}/edk2/x64/OVMF_CODE.fd")
declare -A ovmf_vars=(['x86_64']="${working_dir}/edk2/x64/OVMF_VARS.fd")
mount_dir=''
target_disk_file="${working_dir}/sda.qcow2"
target_disk_size='50G'
trap cleanup_working_dir EXIT

if (( ${#@} > 0 )); then
    while getopts 'A:abc:dhi:m:suvw:' flag; do
        case "$flag" in
            A)
                arch="${OPTARG,,}"
                ;;
            a)
                accessibility=1
                ;;
            b)
                boot_type='bios'
                ;;
            c)
                oddimage="$OPTARG"
                ;;
            d)
                mediatype='hd'
                ;;
            h)
                print_help
                exit 0
                ;;
            i)
                image="$OPTARG"
                ;;
            m)
                mount_dir="$OPTARG"
                ;;
            u)
                boot_type='uefi'
                ;;
            s)
                secure_boot=1
                ;;
            x)
                target_disk_size="$OPTARG"
                ;;
            v)
                display='none'
                use_vnc=1
                ;;
            w)
                rmdir "${working_dir}"
                working_dir="${OPTARG:-./run}"
                mkdir -p "${working_dir}"
                workdir_clean=0
                target_disk_file="${working_dir}/disk.qcow2"
                ovmf_code=(['x86_64']="${working_dir}/edk2/x64/OVMF_CODE.fd")
                ovmf_vars=(['x86_64']="${working_dir}/edk2/x64/OVMF_VARS.fd")
                ;;
            *)
                printf '[%s] Error: Wrong option. Try "%s -h".\n' "$app_name" "$app_name" >&2
                exit 1
                ;;
        esac
    done
else
    print_help
    exit 1
fi

get_ovmf_files
create_hdd
check_architecture
check_image
run_image

