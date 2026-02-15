#!/usr/bin/env bash

set -e

_cleanup_pacstrap_dir() {
    # Delete all files in /boot
    [[ -d "${_PACSTRAP_DIR}/boot" ]] && find "${_PACSTRAP_DIR}/boot" -mindepth 1 -delete
    # Delete pacman database sync cache files (*.tar.gz)
    [[ -d "${_PACSTRAP_DIR}/var/lib/pacman" ]] && find "${_PACSTRAP_DIR}/var/lib/pacman" -maxdepth 1 -type f -delete
    # Delete pacman database sync cache
    [[ -d "${_PACSTRAP_DIR}/var/lib/pacman/sync" ]] && find "${_PACSTRAP_DIR}/var/lib/pacman/sync" -delete
    # Delete pacman package cache
    [[ -d "${_PACSTRAP_DIR}/var/cache/pacman/pkg" ]] && find "${_PACSTRAP_DIR}/var/cache/pacman/pkg" -type f -delete
    # Delete all log files, keeps empty dirs.
    [[ -d "${_PACSTRAP_DIR}/var/log" ]] && find "${_PACSTRAP_DIR}/var/log" -type f -delete
    # Delete all temporary files and dirs
    [[ -d "${_PACSTRAP_DIR}/var/tmp" ]] && find "${_PACSTRAP_DIR}/var/tmp" -mindepth 1 -delete
    # Delete package pacman related files.
    find "${_BUILD_WORKDIR}" \( -name '*.pacnew' -o -name '*.pacsave' -o -name '*.pacorig' \) -delete
    # Create /etc/machine-id with special value 'uninitialized': the final id is
    # generated on first boot, systemd's first-boot mechanism applies (see machine-id(5))
    rm -f -- "${_PACSTRAP_DIR}/etc/machine-id"
    printf 'uninitialized\n' > "${_PACSTRAP_DIR}/etc/machine-id"
}
