#!/usr/bin/env bash

set -e

_copy_ucode() {
  for ucode_image in ${UCODES}; do
      if [[ -e "${_PACSTRAP_DIR}/boot/${ucode_image}" ]]; then
          echo $ucode_image
          install -m 0644 -- "${_PACSTRAP_DIR}/boot/${ucode_image}" "${_ISOFS_DIR}/${ISO_NAME}/boot/"
          # if [[ -e "${_PACSTRAP_DIR}/usr/share/licenses/${ucode_image%.*}/" ]]; then
          #     install -d -m 0755 -- "${_ISOFS_DIR}/${ISO_NAME}/boot/licenses/${ucode_image%.*}/"
          #     install -m 0644 -- "${_PACSTRAP_DIR}/usr/share/licenses/${ucode_image%.*}/"* \
          #         "${_ISOFS_DIR}/${ISO_NAME}/boot/licenses/${ucode_image%.*}/"
          # fi
      fi
  done
}


