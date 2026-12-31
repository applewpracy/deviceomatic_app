# Budowa i próba rdzenia na Linuksie. Biblioteki kodeków z pakietów systemu.
FROM rust:1.81-bookworm
RUN apt-get update && apt-get install -y --no-install-recommends cmake clang nasm yasm pkg-config git python3 \
  libasound2-dev libunwind-dev libgstreamer1.0-dev libgstreamer-plugins-base1.0-dev libgtk-3-dev libpulse-dev \
  libva-dev libvdpau-dev libxcb-randr0-dev libxcb-shape0-dev libxcb-xfixes0-dev libxdo-dev libxfixes-dev \
  libpam0g-dev libvpx-dev libaom-dev libyuv-dev libopus-dev libssl-dev && rm -rf /var/lib/apt/lists/*
# Debian nie dostarcza libyuv.pc
RUN printf 'Name: libyuv\nDescription: libyuv\nVersion: 0\nLibs: -lyuv\nCflags:\n' > /usr/share/pkgconfig/libyuv.pc && pkg-config --libs libyuv vpx aom opus
