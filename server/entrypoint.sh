#!/bin/bash
# ============================================
# Stardew Valley Dedicated Server - Entrypoint
# ============================================
set -e

GAME_DIR="/home/steam/stardewvalley"
STEAMCMD_DIR="/home/steam/steamcmd"
SAVES_DIR="/home/steam/.config/StardewValley/Saves"
MODS_DIR="${GAME_DIR}/Mods"
SMAPI_DIR="/tmp/smapi"
STARDEW_APPID=413150

echo "============================================"
echo "  Stardew Valley Dedicated Server"
echo "============================================"
echo ""

# ---- Create necessary directories ----
mkdir -p "${SAVES_DIR}"
mkdir -p "${MODS_DIR}"
mkdir -p "${GAME_DIR}"

# ---- Download / Update Stardew Valley via SteamCMD ----
echo "[1/5] Downloading Stardew Valley via SteamCMD..."
if [ -z "${STEAM_USERNAME}" ] || [ -z "${STEAM_PASSWORD}" ]; then
    echo "ERROR: STEAM_USERNAME and STEAM_PASSWORD must be set!"
    echo "Please edit your .env file with your Steam credentials."
    exit 1
fi

${STEAMCMD_DIR}/steamcmd.sh \
    +@sSteamCmdForcePlatformType linux \
    +force_install_dir "${GAME_DIR}" \
    +login "${STEAM_USERNAME}" "${STEAM_PASSWORD}" \
    +app_update ${STARDEW_APPID} validate \
    +quit || {
        echo ""
        echo "================================================"
        echo "  SteamCMD login failed!"
        echo "  If Steam Guard is enabled, run:"
        echo "    docker attach stardew-server"
        echo "  Then enter your Steam Guard code."
        echo "================================================"
        # Try interactive login
        ${STEAMCMD_DIR}/steamcmd.sh \
            +@sSteamCmdForcePlatformType linux \
            +force_install_dir "${GAME_DIR}" \
            +login "${STEAM_USERNAME}" "${STEAM_PASSWORD}" \
            +app_update ${STARDEW_APPID} validate \
            +quit
    }

echo "[1/5] ✓ Game files ready!"

# ---- Fix steamclient.so symlink ----
echo "  Linking Steam client libraries..."
mkdir -p /home/steam/.steam/sdk64
mkdir -p /home/steam/.steam/sdk32

# Find and symlink the 64-bit steamclient.so
STEAMCLIENT64=$(find /home/steam -name "steamclient.so" -path "*/linux64/*" 2>/dev/null | head -1)
if [ -n "${STEAMCLIENT64}" ]; then
    ln -sf "${STEAMCLIENT64}" /home/steam/.steam/sdk64/steamclient.so
    echo "  ✓ steamclient.so (64-bit) linked"
else
    # Fallback: check steamcmd directory
    if [ -f "${STEAMCMD_DIR}/linux64/steamclient.so" ]; then
        ln -sf "${STEAMCMD_DIR}/linux64/steamclient.so" /home/steam/.steam/sdk64/steamclient.so
        echo "  ✓ steamclient.so (64-bit) linked from steamcmd"
    else
        echo "  ⚠ steamclient.so (64-bit) not found - multiplayer may not work"
    fi
fi

# Find and symlink the 32-bit steamclient.so
STEAMCLIENT32=$(find /home/steam -name "steamclient.so" -path "*/linux32/*" 2>/dev/null | head -1)
if [ -n "${STEAMCLIENT32}" ]; then
    ln -sf "${STEAMCLIENT32}" /home/steam/.steam/sdk32/steamclient.so
    echo "  ✓ steamclient.so (32-bit) linked"
fi

# ---- Install SMAPI ----
echo "[2/5] Installing SMAPI..."
if [ ! -f "${GAME_DIR}/StardewModdingAPI" ]; then
    # Find the SMAPI install script
    SMAPI_INSTALLER=$(find ${SMAPI_DIR} -name "install" -path "*/linux/*" -type f 2>/dev/null | head -1)
    
    if [ -z "${SMAPI_INSTALLER}" ]; then
        SMAPI_INSTALLER=$(find ${SMAPI_DIR} -name "install.sh" -type f 2>/dev/null | head -1)
    fi
    
    if [ -z "${SMAPI_INSTALLER}" ]; then
        # Try the internal installer directly
        SMAPI_INSTALLER=$(find ${SMAPI_DIR} -name "unix-install.sh" -type f 2>/dev/null | head -1)
    fi
    
    if [ -n "${SMAPI_INSTALLER}" ]; then
        chmod +x "${SMAPI_INSTALLER}"
        # Non-interactive SMAPI install
        SMAPI_NO_TERMINAL=1 "${SMAPI_INSTALLER}" --install --game-path "${GAME_DIR}" 2>/dev/null || \
        echo "2" | "${SMAPI_INSTALLER}" --install --game-path "${GAME_DIR}" 2>/dev/null || \
        echo "SMAPI install may need manual intervention"
    else
        echo "WARNING: Could not find SMAPI installer. Looking for files..."
        find ${SMAPI_DIR} -type f | head -20
    fi
else
    echo "SMAPI already installed."
fi
echo "[2/5] ✓ SMAPI ready!"

# ---- Install Mods ----
echo "[3/5] Installing mods..."
# Copy bundled mods if they exist
if [ -d "/home/steam/mods/AlwaysOnServer" ] && [ ! -d "${MODS_DIR}/AlwaysOnServer" ]; then
    cp -r /home/steam/mods/AlwaysOnServer "${MODS_DIR}/"
    echo "  ✓ Always On Server mod installed"
fi

# Create AlwaysOnServer config if missing
if [ -d "${MODS_DIR}/AlwaysOnServer" ] && [ ! -f "${MODS_DIR}/AlwaysOnServer/config.json" ]; then
    cat > "${MODS_DIR}/AlwaysOnServer/config.json" <<'EOF'
{
    "PetName": "Server",
    "FarmCaveSetting": 2,
    "CommunityCenterSetting": 1,
    "TimeToSleep": 2400,
    "LockPlayerChests": true,
    "ClientsCanPause": false,
    "CopySaveToComputerOnSave": false,
    "FestivalSetting": 2,
    "EndOfDaySetting": 2
}
EOF
    echo "  ✓ AlwaysOnServer config created"
fi

echo "[3/5] ✓ Mods ready!"

# ---- Start Xvfb (Virtual Display) ----
echo "[4/5] Starting virtual display (Xvfb)..."
DISPLAY_NUM=${DISPLAY_NUM:-99}
export DISPLAY=:${DISPLAY_NUM}

# Kill any existing Xvfb
pkill Xvfb 2>/dev/null || true
sleep 1

Xvfb :${DISPLAY_NUM} -screen 0 1280x720x24 -ac +extension GLX +render -noreset &
XVFB_PID=$!
sleep 2

# Verify Xvfb is running
if ! kill -0 ${XVFB_PID} 2>/dev/null; then
    echo "ERROR: Xvfb failed to start!"
    exit 1
fi
echo "[4/5] ✓ Virtual display ready (DISPLAY=${DISPLAY})"

# ---- Start VNC (optional) ----
if [ "${ENABLE_VNC}" = "true" ]; then
    echo "  Starting VNC server on port 5900..."
    x11vnc -display :${DISPLAY_NUM} \
        -passwd "${VNC_PASSWORD:-stardew}" \
        -forever \
        -noxdamage \
        -shared \
        -rfbport 5900 &
    echo "  ✓ VNC server started (password: ${VNC_PASSWORD:-stardew})"
    echo "  Connect with a VNC client to: <your-ip>:5900"
fi

# ---- Start window manager ----
openbox &
sleep 1

# ---- Configure dummy audio (suppress ALSA errors) ----
mkdir -p /home/steam/.config/pulse
cat > /home/steam/.asoundrc <<'ALSA_EOF'
pcm.!default {
    type null
}
ctl.!default {
    type null
}
ALSA_EOF
echo "  ✓ Audio configured (null sink)"

# ---- Launch Stardew Valley via SMAPI ----
echo "[5/5] Launching Stardew Valley..."
echo ""
echo "============================================"
echo "  Server is starting!"
echo "  Game Port: 24642/UDP"
if [ "${ENABLE_VNC}" = "true" ]; then
echo "  VNC Port:  5900/TCP"
fi
echo ""
echo "  Players can connect via:"
echo "  Co-op → Join LAN Game → Enter IP"
echo "============================================"
echo ""

cd "${GAME_DIR}"

# Use SMAPI launcher if available, otherwise use vanilla
if [ -f "${GAME_DIR}/StardewModdingAPI" ]; then
    chmod +x "${GAME_DIR}/StardewModdingAPI"
    exec "${GAME_DIR}/StardewModdingAPI" --no-terminal
elif [ -f "${GAME_DIR}/StardewValley" ]; then
    chmod +x "${GAME_DIR}/StardewValley"
    exec "${GAME_DIR}/StardewValley"
else
    echo "ERROR: Game executable not found in ${GAME_DIR}"
    echo "Contents:"
    ls -la "${GAME_DIR}"
    exit 1
fi
