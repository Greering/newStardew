// ============================================
// Stardew Valley Server - Web Management Panel
// Express + Dockerode + Socket.IO
// ============================================

const express = require('express');
const http = require('http');
const { Server } = require('socket.io');
const Docker = require('dockerode');
const path = require('path');
const fs = require('fs');

const app = express();
const server = http.createServer(app);
const io = new Server(server);

// --- Configuration ---
const PORT = process.env.PORT || 3000;
const PANEL_PASSWORD = process.env.PANEL_PASSWORD || 'admin123';
const GAME_CONTAINER = process.env.GAME_CONTAINER || 'stardew-server';
const SAVES_DIR = process.env.SAVES_DIR || '/data/saves';

// --- Docker Client ---
const docker = new Docker({ socketPath: process.env.DOCKER_SOCKET || '/var/run/docker.sock' });

// --- Middleware ---
app.use(express.json());
app.use(express.static(path.join(__dirname, 'public')));

// Simple auth middleware
function authenticate(req, res, next) {
    const authHeader = req.headers.authorization;
    const password = req.headers['x-panel-password'] || req.query.password;

    if (password === PANEL_PASSWORD) {
        return next();
    }

    if (authHeader) {
        const encoded = authHeader.split(' ')[1];
        if (encoded) {
            const decoded = Buffer.from(encoded, 'base64').toString();
            const [, pass] = decoded.split(':');
            if (pass === PANEL_PASSWORD) {
                return next();
            }
        }
    }

    // For browser UI - allow first visit without auth, panel handles it client-side
    if (req.path === '/' || req.path.startsWith('/assets') || req.path.endsWith('.css') || req.path.endsWith('.js') || req.path.endsWith('.ico')) {
        return next();
    }

    res.status(401).json({ error: 'Unauthorized. Provide password via x-panel-password header.' });
}

app.use('/api', authenticate);

// --- Helper: Get container info ---
async function getContainerInfo() {
    try {
        const container = docker.getContainer(GAME_CONTAINER);
        const info = await container.inspect();

        const state = info.State;
        let status = 'offline';
        if (state.Running) status = 'online';
        else if (state.Restarting) status = 'restarting';
        else if (state.Paused) status = 'paused';

        return {
            status,
            uptime: state.StartedAt,
            health: state.Health?.Status || null,
            image: info.Config.Image,
            ports: info.NetworkSettings?.Ports || {},
            memory: info.HostConfig?.Memory || 0,
            created: info.Created,
            name: info.Name.replace('/', ''),
        };
    } catch (err) {
        if (err.statusCode === 404) {
            return { status: 'not_found', error: 'Container not found. Run: docker compose up -d' };
        }
        return { status: 'error', error: err.message };
    }
}

// --- Helper: Get container stats ---
async function getContainerStats() {
    try {
        const container = docker.getContainer(GAME_CONTAINER);
        const stats = await container.stats({ stream: false });

        // Calculate CPU usage
        const cpuDelta = stats.cpu_stats.cpu_usage.total_usage - stats.precpu_stats.cpu_usage.total_usage;
        const systemDelta = stats.cpu_stats.system_cpu_usage - stats.precpu_stats.system_cpu_usage;
        const numCpus = stats.cpu_stats.online_cpus || 1;
        const cpuPercent = systemDelta > 0 ? ((cpuDelta / systemDelta) * numCpus * 100).toFixed(1) : 0;

        // Memory usage
        const memUsage = stats.memory_stats.usage || 0;
        const memLimit = stats.memory_stats.limit || 0;
        const memPercent = memLimit > 0 ? ((memUsage / memLimit) * 100).toFixed(1) : 0;

        return {
            cpu: parseFloat(cpuPercent),
            memory: {
                used: memUsage,
                limit: memLimit,
                percent: parseFloat(memPercent),
                usedMB: (memUsage / 1024 / 1024).toFixed(0),
                limitMB: (memLimit / 1024 / 1024).toFixed(0),
            },
            network: {
                rx: Object.values(stats.networks || {}).reduce((acc, n) => acc + (n.rx_bytes || 0), 0),
                tx: Object.values(stats.networks || {}).reduce((acc, n) => acc + (n.tx_bytes || 0), 0),
            }
        };
    } catch {
        return null;
    }
}

// --- API Routes ---

// GET /api/status - Server status + stats
app.get('/api/status', async (req, res) => {
    const info = await getContainerInfo();
    let stats = null;

    if (info.status === 'online') {
        stats = await getContainerStats();
    }

    res.json({ ...info, stats });
});

// POST /api/start - Start the server
app.post('/api/start', async (req, res) => {
    try {
        const container = docker.getContainer(GAME_CONTAINER);
        await container.start();
        res.json({ success: true, message: 'Server starting...' });
    } catch (err) {
        res.status(500).json({ success: false, error: err.message });
    }
});

// POST /api/stop - Stop the server
app.post('/api/stop', async (req, res) => {
    try {
        const container = docker.getContainer(GAME_CONTAINER);
        await container.stop({ t: 15 }); // 15s grace period
        res.json({ success: true, message: 'Server stopped.' });
    } catch (err) {
        res.status(500).json({ success: false, error: err.message });
    }
});

// POST /api/restart - Restart the server
app.post('/api/restart', async (req, res) => {
    try {
        const container = docker.getContainer(GAME_CONTAINER);
        await container.restart({ t: 15 });
        res.json({ success: true, message: 'Server restarting...' });
    } catch (err) {
        res.status(500).json({ success: false, error: err.message });
    }
});

// GET /api/logs - Get recent logs
app.get('/api/logs', async (req, res) => {
    try {
        const lines = parseInt(req.query.lines) || 100;
        const container = docker.getContainer(GAME_CONTAINER);
        const logs = await container.logs({
            stdout: true,
            stderr: true,
            tail: lines,
            timestamps: true,
        });

        // Docker logs have 8-byte header per frame, strip it
        const output = logs.toString('utf8')
            .split('\n')
            .map(line => {
                // Remove Docker stream header (8 bytes)
                if (line.length > 8) {
                    return line.substring(8);
                }
                return line;
            })
            .filter(line => line.trim())
            .join('\n');

        res.json({ logs: output });
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// GET /api/saves - List save files
app.get('/api/saves', async (req, res) => {
    try {
        if (!fs.existsSync(SAVES_DIR)) {
            return res.json({ saves: [] });
        }

        const entries = fs.readdirSync(SAVES_DIR, { withFileTypes: true });
        const saves = entries
            .filter(e => e.isDirectory())
            .map(e => {
                const savePath = path.join(SAVES_DIR, e.name);
                const saveFile = path.join(savePath, e.name);
                let lastModified = null;

                try {
                    const stat = fs.statSync(fs.existsSync(saveFile) ? saveFile : savePath);
                    lastModified = stat.mtime;
                } catch { }

                return {
                    name: e.name,
                    lastModified,
                };
            });

        res.json({ saves });
    } catch (err) {
        res.status(500).json({ error: err.message });
    }
});

// --- WebSocket: Live Logs ---
io.on('connection', (socket) => {
    console.log(`[Panel] Client connected: ${socket.id}`);
    let logStream = null;

    socket.on('subscribe-logs', async () => {
        try {
            const container = docker.getContainer(GAME_CONTAINER);
            logStream = await container.logs({
                follow: true,
                stdout: true,
                stderr: true,
                tail: 50,
                timestamps: true,
            });

            logStream.on('data', (chunk) => {
                const text = chunk.toString('utf8');
                const lines = text.split('\n').filter(l => l.trim());
                lines.forEach(line => {
                    // Strip Docker 8-byte header
                    const clean = line.length > 8 ? line.substring(8) : line;
                    socket.emit('log', clean);
                });
            });

            logStream.on('end', () => {
                socket.emit('log', '[Stream ended]');
            });

            logStream.on('error', (err) => {
                socket.emit('log', `[Error: ${err.message}]`);
            });
        } catch (err) {
            socket.emit('log', `[Cannot connect to container: ${err.message}]`);
        }
    });

    socket.on('disconnect', () => {
        console.log(`[Panel] Client disconnected: ${socket.id}`);
        if (logStream && typeof logStream.destroy === 'function') {
            logStream.destroy();
        }
    });
});

// --- Periodic status broadcast ---
setInterval(async () => {
    const info = await getContainerInfo();
    let stats = null;
    if (info.status === 'online') {
        stats = await getContainerStats();
    }
    io.emit('status-update', { ...info, stats });
}, 5000);

// --- Start server ---
server.listen(PORT, '0.0.0.0', () => {
    console.log('');
    console.log('============================================');
    console.log('  Stardew Valley - Management Panel');
    console.log(`  Running on http://localhost:${PORT}`);
    console.log(`  Container:  ${GAME_CONTAINER}`);
    console.log('============================================');
    console.log('');
});
