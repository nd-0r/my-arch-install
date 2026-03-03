ARG SOURCE_DATE_EPOCH="" # REQUIRED
ARG ISO_VERSION="" # REQUIRED
ARG ISO_UUID="" # REQUIRED
ARG ISO_NAME="arch"
ARG ISO_PUBLISHER="nd-0r"
ARG ISO_LABEL="ARCH"
ARG IMAGE_NAME="" # REQUIRED
ARG BUILD_MODE="release"
ARG _OUTDIR="/var/run/out"

FROM archlinux AS base

# Passthrough
ARG SOURCE_DATE_EPOCH
ARG ISO_VERSION
ARG ISO_UUID
ARG ISO_NAME
ARG ISO_PUBLISHER
ARG ISO_LABEL
ARG IMAGE_NAME
ARG _OUTDIR
# End passthrough

ARG PACMAN_CONF_SOURCE="./pacman.conf"
ARG AIROOTFS_SOURCE="./airootfs"
ARG SYSLINUX_SOURCE="./syslinux"
ARG GRUB_SOURCE="./grub"
ARG SCRIPTS_SOURCE="./scripts"
ARG ARCH="x86_64"
ARG BASE_PACKAGES="base cloud-init linux syslinux mkinitcpio-archiso mkinitcpio pv"
ARG PACKAGES="openssh qemu-guest-agent archinstall efibootmgr"
ARG AIROOTFS_IMAGE_TYPE="squashfs"

ARG _PACKAGES="arch-install-scripts awk dosfstools e2fsprogs erofs-utils findutils grub gzip libarchive libisoburn mtools openssl pacman sed squashfs-tools"
ARG _BUILD_WORKDIR="/archiso"
ARG _PACSTRAP_DIR="${_BUILD_WORKDIR}/${ARCH}/airootfs"
ARG _PACMAN_CONF_STAGING="/tmp/pacman.conf"
ARG _PACMAN_CACHE_DIR="/var/cache/pacman"
ARG _PACMAN_CONF_DEST="${_BUILD_WORKDIR}/pacman.conf"
ARG _SYSLINUX_STAGING_DIR="/tmp/syslinux"
ARG _GRUB_STAGING_DIR="/tmp/grub"
ARG _ISOFS_DIR="${_BUILD_WORKDIR}/iso"
ARG _SEARCH_FILENAME="${_ISOFS_DIR}/boot/${ISO_UUID}.uuid"
ARG _EFIBOOTIMG="${_BUILD_WORKDIR}/efiboot.img"

ARG UCODES="intel-uc.img intel-ucode.img amd-uc.img amd-ucode.img early_ucode.cpio microcode.cpio"

RUN --mount=type=cache,target=/var/cache/pacman \
    --mount=type=cache,target=/var/lib/pacman/sync \
        pacman -Sy --noconfirm --needed ${_PACKAGES}


FROM base AS create-pacstrap-dir

WORKDIR "${_BUILD_WORKDIR}"

COPY "${PACMAN_CONF_SOURCE}" "${_PACMAN_CONF_STAGING}"

RUN install -d -m 0755 -o 0 -g 0 -- "${_PACSTRAP_DIR}"

RUN --mount=type=bind,source="${AIROOTFS_SOURCE}",target=/mnt cp -af --no-preserve=ownership,mode -- "/mnt/." "${_PACSTRAP_DIR}"

RUN pacman-conf --config "${_PACMAN_CONF_STAGING}" \
        | sed "/CacheDir/d;/DBPath/d;/HookDir/d;/LogFile/d;/RootDir/d;/\[options\]/a CacheDir = ${_PACMAN_CACHE_DIR}/\[options\]/a HookDir = ${_PACSTRAP_DIR}/etc/pacman.d/hooks/" > "${_PACMAN_CONF_DEST}"

RUN chown 0:0 "${_PACSTRAP_DIR}/etc/shadow" || true
RUN chmod 400 "${_PACSTRAP_DIR}/etc/shadow" || true


FROM create-pacstrap-dir AS pacstrap

RUN --mount=type=cache,target=/var/cache/pacman \
    --mount=type=cache,target=/var/lib/pacman/sync \
    --security=insecure \
        env -u TMPDIR pacstrap -C "${_PACMAN_CONF_DEST}" -c -K -M -- "${_PACSTRAP_DIR}" ${BASE_PACKAGES}


FROM pacstrap AS write-versions

RUN install -d -m 0755 -- "${_ISOFS_DIR}/${ISO_NAME}"
RUN printf '%s\n' "${ISO_VERSION}" >"${_ISOFS_DIR}/${ISO_NAME}/version"

# GRUB environment block
RUN rm -f -- "${isofs_dir}/${install_dir}/grubenv" && \
        printf '%.1024s' "$(printf '# GRUB Environment Block\nNAME=%s\nVERSION=%s\n%s' \
        "${ISO_NAME}" "${ISO_VERSION}" "$(printf '%0.1s' "#"{1..1024})")" \
                > "${_ISOFS_DIR}/${ISO_NAME}/grubenv"

RUN install -d -m 755 -- "${_ISOFS_DIR}/boot" && touch "${_SEARCH_FILENAME}"

# Set OS release and version
RUN ${SHELL} <<EOF
_os_release=\"$(realpath -- ${_PACSTRAP_DIR}/etc/os-release)\"
if [[ ! -e \"${_PACSTRAP_DIR}/etc/os-release\" && -e \"${_PACSTRAP_DIR}/usr/lib/os-release\" ]]; then
        _os_release=\"$(realpath -- ${_PACSTRAP_DIR}/usr/lib/os-release)\"
fi
if [[ \"${_os_release}\" = \"${_PACSTRAP_DIR}\"* && -e \"${_os_release}\" ]]; then
        sed -i '/^IMAGE_ID=/d;/^IMAGE_VERSION=/d' \"${_os_release}\"
        printf 'IMAGE_ID=%s\nIMAGE_VERSION=%s\n' \"${ISO_NAME}\" \"${ISO_VERSION}\" >>\"${_os_release}\"
fi
EOF
RUN rm -f -- "${_PACSTRAP_DIR}/version" && printf '%s\n' "${ISO_VERSION}" > "${_PACSTRAP_DIR}/version"


FROM write-versions AS set-clock-epoch

# Set OS time hint (time is set by Docker SOURCE_DATE_EPOCH)
RUN touch -m -d "@${SOURCE_DATE_EPOCH}" "${_PACSTRAP_DIR}/usr/lib/clock-epoch"


FROM set-clock-epoch AS write-package-list

RUN pacman -Q --sysroot "${_PACSTRAP_DIR}" >"${_ISOFS_DIR}/${ISO_NAME}/packages.${ARCH}.txt"


FROM write-package-list AS copy-kernel-initramfs

RUN install -d -m 0755 -- "${_ISOFS_DIR}/${ISO_NAME}/boot/${ARCH}"
RUN install -m 0644 \
  "${_PACSTRAP_DIR}/boot/vmlinuz-linux" \
  "${_PACSTRAP_DIR}/boot/initramfs-linux.img" \
  "${_ISOFS_DIR}/${ISO_NAME}/boot/${ARCH}/"


FROM copy-kernel-initramfs AS copy-external-microcode

RUN --mount=type=bind,source="${SCRIPTS_SOURCE}",target=/mnt source /mnt/copy_ucode.sh; _copy_ucode


FROM copy-external-microcode AS setup-bios-syslinux

RUN mkdir -p "${_SYSLINUX_STAGING_DIR}/configs"

COPY "${SYSLINUX_SOURCE}"/*.cfg "${_SYSLINUX_STAGING_DIR}/configs"

COPY "${SYSLINUX_SOURCE}"/splash.png "${_SYSLINUX_STAGING_DIR}/syslinux-splash.png"

RUN --mount=type=bind,source="${SCRIPTS_SOURCE}",target=/mnt source /mnt/make_bootmode_bios.sh; _make_bootmode_bios.syslinux


FROM setup-bios-syslinux AS setup-uefi-grub

RUN mkdir -p "${_GRUB_STAGING_DIR}/configs"

COPY "${GRUB_SOURCE}"/*.cfg "${_GRUB_STAGING_DIR}/configs"

RUN --mount=type=bind,source="${SCRIPTS_SOURCE}",target=/mnt source /mnt/make_bootmode_uefi.sh; _make_bootmode_uefi.grub


FROM setup-uefi-grub AS install-packages

ARG PACKAGES

RUN --mount=type=cache,target=/var/cache/pacman \
    --mount=type=cache,target=/var/lib/pacman/sync \
    --security=insecure \
        env -u TMPDIR pacstrap -C "${_PACMAN_CONF_DEST}" -c -K -M -- "${_PACSTRAP_DIR}" ${PACKAGES}


FROM install-packages AS install-installer

ARG INSTALLER_PKG_FILE
ARG BUILD_MODE

COPY "${INSTALLER_PKG_FILE}" /tmp/installer.pkg.tar.zst

RUN if [[ "${BUILD_MODE}" == "release" ]]; then pacman --noconfirm --needed --sysroot "${_PACSTRAP_DIR}" -U /tmp/installer.pkg.tar.zst; fi


FROM install-installer AS cleanup-pacstrap-dir

RUN --mount=type=bind,source="${SCRIPTS_SOURCE}",target=/mnt source /mnt/cleanup_pacstrap_dir.sh; _cleanup_pacstrap_dir


FROM cleanup-pacstrap-dir AS prepare-airootfs-image

RUN --mount=type=bind,source="${SCRIPTS_SOURCE}",target=/mnt source /mnt/prepare_airootfs_image.sh; _prepare_airootfs_image


FROM prepare-airootfs-image AS build-iso-image

RUN mkdir -p "${_OUTDIR}"

RUN --mount=type=bind,source="${SCRIPTS_SOURCE}",target=/mnt \
      source /mnt/build_iso_image.sh; _build_iso_image


FROM scratch

ARG IMAGE_NAME
ARG _OUTDIR

COPY --from=build-iso-image "${_OUTDIR}/${IMAGE_NAME}" "${IMAGE_NAME}"
