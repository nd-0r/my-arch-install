### BASE
FROM archlinux AS base

RUN --mount=type=cache,target=/var/cache/pacman,sharing=locked pacman -Sy

RUN --mount=type=cache,target=/var/cache/pacman,sharing=locked pacman -S --noconfirm --needed archiso grub


### BUILD
FROM base AS build

WORKDIR /archiso

RUN mkdir /outiso
