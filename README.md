# 🌾 Stardew Valley Dedicated Server

A Docker-based dedicated multiplayer server for Stardew Valley with a Node.js web management panel. Run your own 24/7 server — just like Shockbyte!

## ✨ Features

- **24/7 Dedicated Server** — runs headlessly without needing the game window open
- **Web Management Panel** — beautiful dashboard at `http://localhost:3000`
- **Real-time Monitoring** — CPU, memory, uptime, and live server logs
- **One-Click Controls** — start, stop, restart from your browser
- **Cross-Platform Play** — PC, Mac, Linux, iOS, Android can all join
- **Auto-Save Loading** — automatically loads your save on restart
- **VNC Access** — remotely view the game screen for initial setup

## 📋 Prerequisites

1. **Docker Desktop** — [Download here](https://www.docker.com/products/docker-desktop/)
2. **Steam Account** — Must own Stardew Valley on Steam
3. **System Requirements:**
   - CPU: 1+ cores (2+ recommended)
   - RAM: 2 GB minimum (4 GB recommended)
   - Disk: 2 GB free space

## 🚀 Quick Start

### Step 1: Configure Credentials

```bash
# Copy the environment template
cp .env.example .env

# Edit .env with your Steam credentials
# Open .env in any text editor and fill in:
#   STEAM_USERNAME=your_username
#   STEAM_PASSWORD=your_password
```

### Step 2: Start the Server

```bash
docker compose up -d
```

This will:

- Build the Docker images (~5 min first time)
- Download Stardew Valley via SteamCMD (~1.5 GB)
- Install SMAPI and mods
- Start the game server
- Start the web management panel

### Step 3: Initial Setup (First Run Only)

1. Connect to VNC at `localhost:5900` (password: `stardew123`)
   - Use any VNC client (e.g., [RealVNC Viewer](https://www.realvnc.com/en/connect/download/viewer/))
2. In the game, create a new farm or load an existing save
3. The **Always On Server** mod will take over from here

### Step 4: Connect & Play!

1. Open **Stardew Valley**
2. Click **Co-op** → **Join LAN Game**
3. Enter your server's IP address
4. Default port: `24642`

## 🖥️ Web Panel

Access the management panel at **http://localhost:3000**

Default password: `admin123` (change in `.env`)

Features:

- Server status with real-time CPU/memory graphs
- Start / Stop / Restart buttons
- Live server console log viewer
- Save file browser
- Connection info and instructions

## 📁 Project Structure

```
StardewServer/
├── Dockerfile              # Game server image
├── docker-compose.yml      # Service orchestration
├── .env.example            # Configuration template
├── .gitignore
├── server/
│   └── entrypoint.sh       # Server startup script
├── panel/
│   ├── Dockerfile          # Panel image
│   ├── package.json
│   ├── server.js           # Express + Dockerode + Socket.IO
│   └── public/
│       └── index.html      # Dashboard UI
└── data/                   # Created at runtime (persistent)
    ├── game/               # Game files
    ├── saves/              # Save files
    └── steam/              # Steam cache
```

## ⚙️ Configuration

### Ports

| Port  | Protocol | Purpose                    |
| ----- | -------- | -------------------------- |
| 24642 | UDP      | Stardew Valley multiplayer |
| 5900  | TCP      | VNC remote access          |
| 3000  | TCP      | Web management panel       |

### Environment Variables (`.env`)

| Variable         | Default      | Description             |
| ---------------- | ------------ | ----------------------- |
| `STEAM_USERNAME` | —            | Your Steam username     |
| `STEAM_PASSWORD` | —            | Your Steam password     |
| `ENABLE_VNC`     | `true`       | Enable VNC server       |
| `VNC_PASSWORD`   | `stardew123` | VNC connection password |
| `PANEL_PASSWORD` | `admin123`   | Web panel password      |

### Steam Guard

If your account has Steam Guard enabled, on first run:

```bash
docker attach stardew-server
# Paste your Steam Guard code and press Enter
# Press Ctrl+P then Ctrl+Q to detach (NOT Ctrl+C!)
```

## 🔧 Common Commands

```bash
# View server logs
docker logs -f stardew-server

# Stop everything
docker compose down

# Restart everything
docker compose restart

# Rebuild after changes
docker compose up -d --build

# Access server shell
docker exec -it stardew-server bash
```

## 📜 License

MIT License. You must own Stardew Valley on Steam. This is NOT a piracy tool.

## 🙏 Credits

- [Stardew Valley](https://www.stardewvalley.net/) by ConcernedApe
- [SMAPI](https://smapi.io/) by Pathoschild
- [Always On Server](https://github.com/funny-snek/Always-On-Server-for-Multiplayer) mod
- [Docker](https://www.docker.com/)
