# esp32-rust-devbox: adds real USB-flashing capability, from inside the
# container, to Espressif's own espressif/idf-rust image. That base image
# already bundles the Rust+xtensa (or riscv) toolchain, ESP-IDF, and even
# espflash/web-flash -- see README.md's "Why this exists" section for why
# this repo deliberately does NOT reinvent that layer, and only adds the
# few things idf-rust leaves out: sudo (for the recurring serial-device
# chmod -- see scripts/container-flash-runner.sh) and nothing else.
#
# Build with the chip-specific idf-rust tag your project targets, e.g.:
#   docker build --build-arg IDF_RUST_TAG=esp32s3_latest -t my-project-dev .
# See https://hub.docker.com/r/espressif/idf-rust/tags for the full list
# (esp32_latest, esp32s3_latest, esp32c3_latest, all_latest, ...).
ARG IDF_RUST_TAG=esp32s3_latest
FROM espressif/idf-rust:${IDF_RUST_TAG}

USER root

# idf-rust's default user (`esp`) is created via `adduser
# --disabled-password`, so it has no usable password -- plain `sudo`
# would fail auth outright, not just prompt awkwardly. There's also no
# dialout/uucp group set up (and adding one wouldn't help anyway -- see
# README.md's "Why sudo, not a dialout group" section: the docker-desktop
# WSL distro Windows users attach through has no udev, so nothing would
# ever apply that group to a freshly re-enumerated device node). This
# narrowly-scoped, passwordless rule is what lets
# scripts/container-flash-runner.sh re-chmod the serial device node
# before each flash without needing `esp` to be root for the whole build.
RUN apt-get update && apt-get install -y --no-install-recommends sudo \
    && rm -rf /var/lib/apt/lists/* \
    && echo 'esp ALL=(root) NOPASSWD: /bin/chmod 666 /dev/ttyACM*, /bin/chmod 666 /dev/ttyUSB*' \
       > /etc/sudoers.d/esp-serial \
    && chmod 440 /etc/sudoers.d/esp-serial

USER esp
