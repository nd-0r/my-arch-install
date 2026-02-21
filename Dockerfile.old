### BASE
FROM archlinux AS base

RUN --mount=type=cache,target=/var/cache/pacman,sharing=locked pacman -Sy

RUN --mount=type=cache,target=/var/cache/pacman,sharing=locked pacman -S --noconfirm --needed archiso grub

RUN --mount=type=cache,target=/var/cache/pacman,sharing=locked pacman -S --noconfirm --needed edk2-aarch64 edk2-arm edk2-ovmf


### BUILD
FROM base AS build

WORKDIR /archiso

RUN mkdir /outiso

RUN sed -i '2i\exec 3>/var/log/mkarchiso.trace.log; BASH_XTRACEFD=3; set -x' /usr/bin/mkarchiso

ENTRYPOINT [ "mkarchiso" ]
