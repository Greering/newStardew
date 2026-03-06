# ============================================
# Stardew Valley Dedicated Server
# Docker Image - Ubuntu 22.04 based
# ============================================
FROM ubuntu:22.04

LABEL maintainer="StardewServer"
LABEL description="Headless Stardew Valley Dedicated Multiplayer Server"

# Prevent interactive prompts during build
ENV DEBIAN_FRONTEND=noninteractive

# ---- Install Dependencies ----
RUN dpkg --add-architecture i386 && \
    apt-get update && \
    apt-get install -y --no-install-recommends \
        # Virtual display
        xvfb \
        # VNC server
        x11vnc \
        # Window manager (lightweight)
        openbox \
        # SteamCMD dependencies
        lib32gcc-s1 \
        ca-certificates \
        # .NET / Mono (for SMAPI)
        libicu70 \
        libssl3 \
        # Networking & utilities
        curl \
        wget \
        unzip \
        jq \
        procps \
        locales \
        # Audio stub (game expects audio)
        libsdl2-2.0-0 \
        libsdl2-image-2.0-0 \
        libsdl2-ttf-2.0-0 \
        pulseaudio \
    && rm -rf /var/lib/apt/lists/*

# Set locale
RUN locale-gen en_US.UTF-8
ENV LANG=en_US.UTF-8
ENV LANGUAGE=en_US:en
ENV LC_ALL=en_US.UTF-8

# ---- Create steam user ----
RUN useradd -m -s /bin/bash steam && \
    mkdir -p /home/steam/stardewvalley && \
    mkdir -p /home/steam/steamcmd && \
    mkdir -p /home/steam/.config && \
    chown -R steam:steam /home/steam

# ---- Install SteamCMD ----
RUN curl -sqL "https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz" | \
    tar -xzC /home/steam/steamcmd && \
    chown -R steam:steam /home/steam/steamcmd

# ---- Install SMAPI ----
ENV SMAPI_VERSION=4.3.2
RUN cd /tmp && \
    curl -L -o smapi.zip "https://github.com/Pathoschild/SMAPI/releases/download/${SMAPI_VERSION}/SMAPI-${SMAPI_VERSION}-installer.zip" && \
    unzip smapi.zip -d smapi && \
    rm smapi.zip && \
    chown -R steam:steam /tmp/smapi

# ---- Download Mods ----
# Always On Server
RUN mkdir -p /home/steam/mods/AlwaysOnServer && \
    cd /tmp && \
    curl -L -o aos.zip "https://github.com/funny-snek/Always-On-Server-for-Multiplayer/releases/latest/download/AlwaysOnServer.zip" || true && \
    if [ -f aos.zip ]; then unzip -o aos.zip -d /home/steam/mods/AlwaysOnServer || true; rm aos.zip; fi

# ---- Copy entrypoint ----
COPY server/entrypoint.sh /home/steam/entrypoint.sh
RUN chmod +x /home/steam/entrypoint.sh && \
    chown steam:steam /home/steam/entrypoint.sh

# ---- Expose Ports ----
# 24642/udp = Stardew Valley multiplayer
# 5900/tcp  = VNC for initial setup
EXPOSE 24642/udp
EXPOSE 5900/tcp

# ---- Volume mounts ----
VOLUME ["/home/steam/stardewvalley"]
VOLUME ["/home/steam/.config/StardewValley/Saves"]

# ---- Run as steam user ----
USER steam
WORKDIR /home/steam

ENTRYPOINT ["/home/steam/entrypoint.sh"]
