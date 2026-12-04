# Valheim Dedicated Server — Chromebox LXC + playit.gg

Runs on the Chromebox (Proxmox) as a Debian LXC container.

## 1. Create the LXC Container

In the Proxmox GUI:

1. Download a **Debian 12** CT template: local → CT Templates → Templates → download `debian-12-standard`
2. Create CT:
   - **General:** hostname `valheim`, set a root password
   - **Template:** the Debian 12 template you just downloaded
   - **Disks:** storage = `local-lvm`, size = **20 GB**
   - **CPU:** 2 cores
   - **Memory:** 6144 MB (6 GB), swap 512 MB
   - **Network:** DHCP or static IP on your LAN bridge (vmbr0)
   - **DNS:** use host settings
3. Start the container

## 2. Initial Setup

```bash
# enter the container (from Proxmox shell, or SSH)
pct enter <CTID>

apt update && apt upgrade -y
apt install -y curl wget lib32gcc-s1 software-properties-common
```

## 3. Create a Non-Root User

```bash
useradd -m -s /bin/bash steam
```

## 4. Install SteamCMD

```bash
dpkg --add-architecture i386
apt update
apt install -y steamcmd
```

## 5. Install Valheim Dedicated Server

```bash
su - steam

steamcmd +@sSteamCmdForcePlatformType linux \
  +force_install_dir /home/steam/valheim \
  +login anonymous \
  +app_update 896660 validate \
  +quit
```

## 6. Configure the Server

```bash
# still as steam user
cat > /home/steam/valheim/start_server.sh << 'EOF'
#!/bin/bash
export templdpath=$LD_LIBRARY_PATH
export LD_LIBRARY_PATH=./linux64:$LD_LIBRARY_PATH
export SteamAppId=892970

./valheim_server.x86_64 \
  -name "YOUR_SERVER_NAME" \
  -port 2456 \
  -world "YourWorldName" \
  -password "YOUR_PASSWORD" \
  -crossplay \
  -public 0

export LD_LIBRARY_PATH=$templdpath
EOF

chmod +x /home/steam/valheim/start_server.sh
```

Change `YOUR_SERVER_NAME`, `YourWorldName`, and `YOUR_PASSWORD` (password must be ≥5 chars and not contain the server name).

`-public 0` keeps it off the server browser (friends connect via playit.gg address directly).

`-crossplay` enables crossplay support — omit if all players are on Steam.

## 7. Systemd Service

```bash
# back as root (exit from steam user)
cat > /etc/systemd/system/valheim.service << 'EOF'
[Unit]
Description=Valheim Dedicated Server
After=network.target

[Service]
Type=simple
User=steam
WorkingDirectory=/home/steam/valheim
ExecStart=/home/steam/valheim/start_server.sh
Restart=on-failure
RestartSec=10
LimitNOFILE=100000

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now valheim
```

Check it's running:

```bash
systemctl status valheim
journalctl -u valheim -f
```

Wait for `"Game server connected"` in the logs — first boot takes a minute or two to generate the world.

## 8. Install playit.gg

```bash
# as root
curl -SsL https://playit.gg/downloads/playit-linux-amd64 -o /usr/local/bin/playit
chmod +x /usr/local/bin/playit
```

### First run (interactive — sets up your account link)

```bash
playit
```

This prints a URL — open it in your browser, sign in / create a playit.gg account, and claim the agent.

### Create a tunnel

In the playit.gg web dashboard (<https://playit.gg/account/tunnels>):

1. **Add Tunnel**
2. Game type: **Valheim** (or custom UDP)
3. Port: **2456**
4. Protocol: **UDP**
5. It assigns you a public address like `something.at.playit.gg:12345`

### Systemd service for playit

```bash
cat > /etc/systemd/system/playit.service << 'EOF'
[Unit]
Description=playit.gg tunnel agent
After=network.target

[Service]
Type=simple
ExecStart=/usr/bin/playitd
Restart=on-failure
RestartSec=5

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable --now playit
```

## 9. Connect

Friends add the server in Valheim:

- **Join Game → Add Server**
- Enter the `something.at.playit.gg:12345` address from playit dashboard
- Enter the server password

## 10. Mods (BepInEx)

The server runs **BepInEx 5** (doorstop-based), so any Thunderstore mod works.

> **Important:** every player joining must have BepInEx + the same mods installed
> locally. Vanilla clients will be rejected by a modded server (and vice versa).

### Install BepInEx

```bash
systemctl stop valheim
apt install -y unzip

cd /tmp
curl -sL -o bepinex.zip https://thunderstore.io/package/download/denikson/BepInExPack_Valheim/5.4.2351/
unzip -oq bepinex.zip -d /tmp/bepinex
cp -r /tmp/bepinex/BepInExPack_Valheim/. /home/steam/valheim/
```

This drops `BepInEx/`, `doorstop_libs/`, `doorstop_config.ini` and the
`start_*_bepinex.sh` helpers into the server root.

### Add mods

Each mod's DLL goes in `<mod name>/` under `BepInEx/plugins/`:

```bash
cd /tmp
# Smoothbrain/Network 1.0.2 — raises the network send/receive limits
curl -sL -o network.zip https://thunderstore.io/package/download/Smoothbrain/Network/1.0.2/
mkdir -p /home/steam/valheim/BepInEx/plugins/Network
unzip -oq network.zip Network.dll -d /home/steam/valheim/BepInEx/plugins/Network/

# Marf/FuelEternal 1.2.1 — fires/braziers/ovens never run out of fuel
curl -sL -o fueleternal.zip https://thunderstore.io/package/download/Marf/FuelEternal/1.2.1/
mkdir -p /home/steam/valheim/BepInEx/plugins/FuelEternal
unzip -oq fueleternal.zip FuelEternal.dll -d /home/steam/valheim/BepInEx/plugins/FuelEternal/

chown -R steam:steam /home/steam/valheim
```

| Mod | Version | Client required? | Config file |
| --- | --- | --- | --- |
| [Smoothbrain/Network](https://thunderstore.io/c/valheim/p/Smoothbrain/Network/) | 1.0.2 | **Yes** — server + all clients | none |
| [Marf/FuelEternal](https://thunderstore.io/c/valheim/p/Marf/FuelEternal/) | 1.2.1 | **Yes** — server + all clients | `BepInEx/config/Marfinator.FuelEternal.cfg` |
| [Sarkastic_gg/Dedicated_Simulation](https://thunderstore.io/c/valheim/p/Sarkastic_gg/Dedicated_Simulation/) | 1.23.2 | No (clients stay vanilla) | `BepInEx/config/MVP.Valheim_Serverside_Simulations.cfg` |

FuelEternal's config is generated on first run. `AllowCampFire`, `AllowBonfire`,
`AllowHearth`, `AllowSconce`, `AllowStoneOven`, `AllowHotTub` are on by default;
`AllowSmelter`, `AllowBlastFurnace`, `AllowEitrRefinery` are off by default.
It can also manage custom pieces via the comma-separated `CustomItems` value.

**FuelEternal is not server-side-only.** Loading it on the server just means the
assembly loads; the actual refuelling patches run on the client that owns the
fireplace. If only the server has it, torches and campfires still burn down.
Install FuelEternal on the server **and every client** (it loads fine on a
server too, but it does not replace the client copy). This is a known upstream
issue: [thejhoffman/FuelEternal#1](https://github.com/thejhoffman/FuelEternal/issues/1).

FuelEternal 1.2.1 was last updated in April 2023; if it still fails after
installing on clients, check `BepInEx/LogOutput.log` for Harmony patch errors —
the mod may be incompatible with Valheim 1.0.20.

### Server-side world simulation

The mod published as `mvp/Serverside_Simulations` (1.1.9, Sep 2025) targets
Valheim **0.220.5** and is unmaintained — its zone-ownership patches break on
Valheim 1.0 (upstream issue: `Vector2i` → `Vector2s` API change). Use the
maintained fork instead, which is updated for Valheim 1.0.20:

```bash
cd /tmp
curl -sL -o dedicated_simulation.zip https://thunderstore.io/package/download/Sarkastic_gg/Dedicated_Simulation/1.23.2/
unzip -oq dedicated_simulation.zip 'plugins/*' -d /home/steam/valheim/BepInEx/
chown -R steam:steam /home/steam/valheim/BepInEx
```

It is a **drop-in replacement** — it deliberately keeps the original plugin GUID
`MVP.Valheim_Serverside_Simulations`, so it reuses the same config file and the two
packages must never be installed together (BepInEx would load one plugin twice).

Notable config keys in `BepInEx/config/MVP.Valheim_Serverside_Simulations.cfg`:

| Section: key | Default | Notes |
| --- | --- | --- |
| `General: Enabled` | `true` | master switch |
| `MaxObjectsPerFrame: MaxObjects` | `100` | raise to load areas faster, more CPU |
| `Networking: Enabled` | `true` | overlaps `Smoothbrain/Network` — run only one of the two |
| `Server: UnityJobWorkers` | auto | caps idle Unity job threads |
| `Performance: MaxZonesPerTick` | — | zone generation rate |

Cost: roughly 0.8 of a core with one player and 15–25% of a core while empty,
1.6 GB RAM empty and 2–2.6 GB with players. Worth giving the CT **4 cores**
instead of 2 if it feels sluggish. Also back up the world before first enabling it.

### Hook BepInEx into `start_server.sh`

The `start_server_bepinex.sh` shipped in the pack hardcodes its own
`-name`/`-world`/`-password` and gets overwritten by SteamCMD updates, so keep the
existing `start_server.sh` and add the doorstop environment to it instead:

```bash
cd /home/steam/valheim
cp start_server.sh start_server.sh.bak

# 1. doorstop env right after the shebang
sed -i '1a\
# --- BepInEx (doorstop) ---\
export DOORSTOP_ENABLED=1\
export DOORSTOP_TARGET_ASSEMBLY=./BepInEx/core/BepInEx.Preloader.dll\
export LD_LIBRARY_PATH="./doorstop_libs:$LD_LIBRARY_PATH"\
export LD_PRELOAD="libdoorstop_x64.so:$LD_PRELOAD"\
# --- Valheim ---' start_server.sh

# 2. add the resource-rate world modifier as the FIRST argument
#    (inserted right after the `./valheim_server.x86_64 \` line, so the
#     existing `\` continuation is reused and nothing else is disturbed)
sed -i '/valheim_server\.x86_64/a\  -modifier resources muchmore \\' start_server.sh

cat start_server.sh   # verify: doorstop block on top, `-modifier` under the exec line
```

The resulting script:

```bash
#!/bin/bash
# --- BepInEx (doorstop) ---
export DOORSTOP_ENABLED=1
export DOORSTOP_TARGET_ASSEMBLY=./BepInEx/core/BepInEx.Preloader.dll
export LD_LIBRARY_PATH="./doorstop_libs:$LD_LIBRARY_PATH"
export LD_PRELOAD="libdoorstop_x64.so:$LD_PRELOAD"
# --- Valheim ---
export templdpath=$LD_LIBRARY_PATH
export LD_LIBRARY_PATH=./linux64:$LD_LIBRARY_PATH
export SteamAppId=892970

./valheim_server.x86_64 \
  -modifier resources muchmore \
  -name "YOUR_SERVER_NAME" \
  -port 2456 \
  -world "YourWorldName" \
  -password "YOUR_PASSWORD" \
  -crossplay \
  -public 0

export LD_LIBRARY_PATH=$templdpath
```

### Increasing the resource rate

Resource rate is a stock Valheim **world modifier** (no mod needed). It is set with
the `-modifier` server argument and applied when the world loads:

| Value | Rate |
| --- | --- |
| `muchless` | 0.5x |
| `less` | 0.75x |
| `more` | 1.5x |
| `muchmore` | 2x |
| `most` | 3x |

Resource rate rounds up, so 1.5x behaves like 2x for most drops; it does not affect
fish, trophies or boss drops. `-preset <normal|casual|easy|hard|hardcore|immersive|hammer>`
can be combined, but must come **before** any `-modifier` (a preset resets modifiers).

### Verify

```bash
systemctl start valheim
journalctl -u valheim -f
```

Look for BepInEx's `BepInEx 5.4.2351` banner followed by:

```text
Loading [Network 1.0.2]
Loading [Fuel Eternal 1.2.1]
```

Then `"Game server connected"` as usual. The full log is at
`/home/steam/valheim/BepInEx/LogOutput.log`.

## 11. Updating the Server

```bash
systemctl stop valheim

su - steam -c 'steamcmd +@sSteamCmdForcePlatformType linux \
  +force_install_dir /home/steam/valheim \
  +login anonymous \
  +app_update 896660 validate \
  +quit'

systemctl start valheim
```

`app_update ... validate` leaves `BepInEx/` and your plugins alone, but a Valheim
version bump can break BepInEx itself. If the server crashes on start or the mods
stop loading after an update, re-run the BepInEx install step (§10) with the latest
`BepInExPack_Valheim` version from Thunderstore, then check
`BepInEx/LogOutput.log`.

## 12. Backups

World saves live at `/home/steam/.config/unity3d/IronGate/Valheim/worlds_local/`.

Simple cron backup:

```bash
# as root
cat > /etc/cron.d/valheim-backup << 'EOF'
0 */6 * * * steam tar czf /home/steam/valheim-worlds-backup-$(date +\%Y\%m\%d-\%H\%M).tar.gz -C /home/steam/.config/unity3d/IronGate/Valheim worlds_local
EOF
```

## Resource Usage

- **Disk:** ~3 GB server + world saves — well within 20 GB
- **RAM:** 2–4 GB typical for a small group (6 GB allocation gives headroom)
- **CPU:** light — Valheim server is not CPU-intensive
- **Network:** negligible (<100 Kbps even with 10 players)

## To update the server version

```bash
systemctl stop valheim

su - steam -c 'steamcmd +@sSteamCmdForcePlatformType linux \
  +force_install_dir /home/steam/valheim \
  +login anonymous \
  +app_update 896660 validate \
  +quit'

systemctl start valheim
journalctl -u valheim -f

```
