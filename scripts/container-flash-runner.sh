#!/bin/sh
# Cargo runner wrapper for flashing a real ESP32-family board from inside
# this devbox's container. Wire it up per-project via a
# CARGO_TARGET_<your-target-triple>_RUNNER environment variable (see
# docker-compose.snippet.yml) rather than editing the project's own
# .cargo/config.toml -- that way the native/host workflow (where the
# board's serial permissions are handled normally, e.g. a dialout group)
# is untouched, and this override only applies inside the container.
#
# The docker-desktop WSL distro (Windows + Docker Desktop's WSL2 backend)
# has no udev, so a serial device node's permissions reset to a
# restrictive default every time the board re-enumerates on the USB bus
# -- and most ESP32 boards do exactly that mid-flash (DTR/RTS toggling
# into the bootloader). So this chmod is not a one-time fix; it has to
# run before every single flash attempt. See the Dockerfile and
# README.md for the sudoers rule that makes this chmod passwordless.
set -e

for f in /dev/ttyACM* /dev/ttyUSB*; do
    [ -e "$f" ] && sudo chmod 666 "$f"
done

exec espflash flash --monitor "$@"
