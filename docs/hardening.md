# Hardening guide

What this Pi runs with after the December 2026 hardening pass, and how to reproduce it.

## 1. Bind everything to localhost, publish with Tailscale Serve

| Service | Listens on | Reached from |
| --- | --- | --- |
| Ollama API (no auth) | `127.0.0.1:11434` | Host only (Gracie, Maid Bot) |
| AdGuard Home admin | `127.0.0.1:8083` | `https://your-pi.your-tailnet.ts.net:8084` |
| AdGuard Home DNS | `0.0.0.0:53` tcp/udp | Home LAN + tailnet |
| Home Assistant | host network `:8123` (LAN blocked by UFW) | `https://your-pi.your-tailnet.ts.net:8124` |
| Immich / Jellyfin / Vaultwarden / Gracie | `127.0.0.1` | Tailscale Serve HTTPS |

Ollama: set `Environment="OLLAMA_HOST=127.0.0.1:11434"` in `/etc/systemd/system/ollama.service.d/override.conf`, then `sudo systemctl daemon-reload && sudo systemctl restart ollama` and check `ss -tuln | grep 11434`.

## 2. UFW firewall

Configure the rules **before** enabling so SSH never drops:

```bash
sudo apt-get install -y ufw
sudo ufw default deny incoming
sudo ufw default allow outgoing
sudo ufw allow in on tailscale0 comment 'Tailnet'
sudo ufw allow 22/tcp comment 'SSH'
sudo ufw allow 53/tcp comment 'AdGuard DNS'
sudo ufw allow 53/udp comment 'AdGuard DNS'
sudo ufw allow 41641/udp comment 'Tailscale WireGuard'
sudo ufw --force enable
sudo ufw status verbose
```

This closes LAN access to VNC (`:5900`), `rpcbind` (`:111`), and Home Assistant's raw `:8123`, while everything on the tailnet keeps working.

> Note: ports that Docker publishes on `0.0.0.0` bypass UFW (Docker writes its own iptables rules). That's why every web UI here binds to `127.0.0.1` in compose and only DNS (`53`) is published to the LAN.

## 3. Automatic security updates

```bash
sudo apt-get install -y unattended-upgrades apt-listchanges
printf 'APT::Periodic::Update-Package-Lists "1";\nAPT::Periodic::Unattended-Upgrade "1";\n' | sudo tee /etc/apt/apt.conf.d/20auto-upgrades
sudo systemctl enable --now unattended-upgrades
```

## 4. Nightly off-USB backups

The data drive is a single USB stick, so the password vault and photo database are copied to the SD card every night at 03:00:

```bash
cp scripts/nightly_backup.sh ~/homelab/scripts/ && chmod 700 ~/homelab/scripts/nightly_backup.sh   # edit OWNER first
sed "s/<USER>/$USER/g" systemd/homelab-backup.service | sudo tee /etc/systemd/system/homelab-backup.service
sudo cp systemd/homelab-backup.timer /etc/systemd/system/
sudo systemd-analyze verify /etc/systemd/system/homelab-backup.{service,timer}
sudo systemctl daemon-reload && sudo systemctl enable --now homelab-backup.timer
sudo systemctl start homelab-backup.service     # test run now
```

Each night writes `~/homelab/backups/nightly/YYYY-MM-DD/` (folder `700`, files `600`):

- `vaultwarden.tar.gz` + `vaultwarden-db.sqlite3.gz` (online SQLite snapshot)
- `immich-postgres.sql.gz` (`pg_dumpall`)
- `gracie.db.gz` (online SQLite snapshot; the old `gabriel.db.gz` name is kept only if a legacy `gabriel.db` file is still present)

Folders older than 7 days are pruned. For real disaster recovery, also copy these off the Pi now and then.

## 5. File permissions

```bash
chmod 600 ~/homelab/gracie/gracie.db*
sudo chmod 600 ~/homelab/data/homeassistant/secrets.yaml
```

## 6. Home Assistant Bluetooth

In a container, HA's Bluetooth integration needs the host's D-Bus to reach BlueZ. Without it HA logs `Failed to force stop scanner ... 'NoneType' object has no attribute 'send'` every few minutes. Mount `/run/dbus:/run/dbus:ro` (see `stacks/core/compose.yaml`).

## Still on the to-do list

- Add an SSH key, then set `PasswordAuthentication no` (only after confirming key login works).
