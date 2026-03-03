FROM python AS zipapp-build

WORKDIR /build

COPY ./installer ./installer

RUN python -m zipapp installer \
    -o installer.pyz \
    -p "/usr/bin/env python3"


FROM scratch AS zipapp

COPY --from=zipapp-build /build/installer.pyz .


FROM archlinux AS makepkg-build

# Source: https://github.com/zaggash/docker-makepkg/blob/master/Dockerfile
RUN --mount=type=cache,target=/var/cache/pacman/pkg \
    --mount=type=cache,target=/var/lib/pacman/sync \
        pacman -Sy --noconfirm --needed \
          archlinux-keyring \
          base-devel \
          sudo \
          fakeroot
RUN --mount=type=cache,target=/var/cache/pacman/pkg \
    --mount=type=cache,target=/var/lib/pacman/sync \
    --mount=type=bind,source=./PKGBUILD,target=/mnt/PKGBUILD \
      pacman -Sy --noconfirm \
        $(pacman --deptest $(source ./mnt/PKGBUILD && echo ${depends[@]} ${checkdepends[@]} ${makedepends[@]}))
RUN useradd -m builder && \
  echo "builder ALL=(ALL) NOPASSWD: ALL" > /etc/sudoers.d/builder
USER builder
# END

WORKDIR /build

COPY PKGBUILD .
COPY installer.install .
COPY --from=zipapp-build /build/installer.pyz .
COPY installer.service .

RUN --mount=type=cache,target=/var/cache/pacman/pkg \
    --mount=type=cache,target=/var/lib/pacman/sync \
      makepkg -f -Cs


FROM scratch AS pkg

COPY --from=makepkg-build /build/*.pkg.tar.zst .
