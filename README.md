# BlackPi2 Homelab - Raspberry Pi 5 Private Cloud and Local AI

> A production-hardened, self-hosted homelab on a single **Raspberry Pi 5 (8 GB)**: private cloud, photos, media, smart home, DNS ad blocking, and a local AI agent, all reachable from an iPhone over **Tailscale HTTPS**, firewalled with **UFW**, backed up **nightly**, and able to **recover on its own after a power loss**.

![Raspberry Pi 5](https://img.shields.io/badge/Raspberry%20Pi%205-8%20GB-C51A4A?logo=raspberrypi&logoColor=white)
![Debian 13](https://img.shields.io/badge/Debian-13%20trixie-A81D33?logo=debian&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Tailscale](https://img.shields.io/badge/Tailscale-HTTPS%20Serve-242424?logo=tailscale)
![Ollama](https://img.shields.io/badge/Ollama-local%20LLM-000000)

## Highlights

- **Streamlined to 8 containers + a local LLM on 8 GB of RAM.** Retiring 7 overlapping apps (Open WebUI, SearXNG, Homepage, Uptime Kuma, Dockge, FileBrowser, Syncthing) in favor of one front door, [Gabriel](https://github.com/ispence2/gabriel-pi-agent), took available RAM from **1.9 GiB to about 2.6-2.9 GiB** and reclaimed **~12 GB** on the SD card.
- **Tuned Ollama** (`q8_0` KV cache, flash attention, `OLLAMA_KEEP_ALIVE=-1`, localhost-only) and **tuned Immich Postgres** (`shared_buffers` 512 MB -> 128 MB). Benchmarks: [docs/ollama-pi5-tuning.md](docs/ollama-pi5-tuning.md)
- **Zero open ports to the internet and a default-deny firewall:** web UIs bind to `127.0.0.1` and are published only to the tailnet with **Tailscale Serve**; UFW allows only the tailnet, SSH, DNS, and WireGuard. Guide: [docs/hardening.md](docs/hardening.md)
- **Nightly off-USB backups** of Vaultwarden, the Immich database, and Gabriel to the SD card (03:00, 7-day retention) plus **unattended security upgrades**.
- **512 GB USB data drive** formatted `ext4` and mounted with `nofail`, so the Pi always boots, even with the drive unplugged.
- **Power-loss resilient:** a USB-aware `homelab-boot.service` brings every stack back in order after a cold boot.
- **Taildrop to USB:** files shared from an iPhone land on the USB drive and are auto-sorted by [Maid Bot](https://github.com/ispence2/maid-bot).

## Architecture

```mermaid
flowchart TB
    subgraph Clients["Tailnet devices"]
        IP["iPhone (Tailscale + Gabriel PWA)"]
        LT["Laptop"]
    end
    subgraph Pi["Raspberry Pi 5 · 8 GB · Debian 13 · UFW default-deny"]
        TSS["Tailscale Serve<br/>HTTPS, tailnet-only"]
        subgraph Host["Host services (systemd)"]
            OL["Ollama<br/>llama3.2:3b · 127.0.0.1 only"]
            GB["Gabriel agent<br/>one front door"]
            MB["Maid Bot"]
            TD["taildrop-usb"]
            HB["homelab-boot"]
            BK["homelab-backup.timer<br/>03:00 nightly"]
        end
        subgraph Core["stacks/core"]
            HA["Home Assistant"]
            AG["AdGuard Home"]
        end
        subgraph Cloud["stacks/private-cloud"]
            VW["Vaultwarden"]
            JF["Jellyfin"]
            IM["Immich + ML + Postgres + Valkey"]
        end
        USB[("512 GB USB ext4<br/>/mnt/usbdata nofail")]
        SD[("SD card<br/>nightly backups")]
    end
    IP --> TSS
    LT --> TSS
    TSS --> GB
    TSS --> Core
    TSS --> Cloud
    GB --> OL
    GB --> Core
    GB --> Cloud
    MB --> OL
    TD --> USB
    MB --> USB
    Cloud --> USB
    BK --> SD
    HB -.-> Core
    HB -.-> Cloud
```

## Repository layout

```text
stacks/
  core/compose.yaml            Home Assistant, AdGuard Home (admin on 127.0.0.1)
  private-cloud/compose.yaml   Vaultwarden, Jellyfin, Immich x4 (USB-backed, tuned Postgres)
  */.env.example               Placeholders only; real .env files are git-ignored
scripts/
  nightly_backup.sh            Vaultwarden + Immich DB + Gabriel DB -> SD card, 7-day retention
systemd/
  homelab-boot.service         USB-aware ordered startup after boot or power loss
  homelab-backup.service/.timer  Nightly 03:00 backup (Persistent=true)
  taildrop-usb.service         Receives Taildrop files straight onto the USB drive
  ollama-override.conf         Pi 5 Ollama tuning (localhost-only)
  99-wifi-powersave-off.conf   Keeps Wi-Fi awake for stable SSH/Tailscale
docs/
  hardening.md                 UFW, localhost binds, unattended-upgrades, backups, permissions
  ollama-pi5-tuning.md         Benchmarks and reasoning
```

## Tailscale HTTPS routing

Every UI is published with `tailscale serve --bg --https=<port> http://127.0.0.1:<local>` and is reachable only from devices on the tailnet. Gabriel is the single front door: its System tab lists every app below with status, **Open**, **Logs**, and **Restart**.

| App | Tailnet URL | Local upstream |
| --- | --- | --- |
| Gabriel agent | `https://your-pi.your-tailnet.ts.net` (and `:8889`) | `127.0.0.1:8888` |
| Immich | `https://your-pi.your-tailnet.ts.net:2284` | `127.0.0.1:2283` |
| Jellyfin | `https://your-pi.your-tailnet.ts.net:8097` | `127.0.0.1:8096` |
| Vaultwarden | `https://your-pi.your-tailnet.ts.net:8223` | `127.0.0.1:8222` |
| Home Assistant | `https://your-pi.your-tailnet.ts.net:8124` | `127.0.0.1:8123` |
| AdGuard Home | `https://your-pi.your-tailnet.ts.net:8084` | `127.0.0.1:8083` |

Vaultwarden requires HTTPS for its web vault, which Tailscale Serve provides without exposing anything publicly.

## USB data drive (`ext4` + `nofail`)

```bash
sudo mkfs.ext4 -L usbdata /dev/sda1          # double-check the device name first
sudo mkdir -p /mnt/usbdata
sudo blkid /dev/sda1                          # copy the UUID
# /etc/fstab
UUID=<uuid> /mnt/usbdata ext4 defaults,noatime,nofail,x-systemd.device-timeout=10 0 2
sudo systemctl daemon-reload && sudo mount -a
```

`nofail` plus a 10 s device timeout means a missing or slow drive never blocks boot, and `noatime` cuts needless writes.

## Cold-boot / power-loss hardening checklist

- [x] Every container uses `restart: unless-stopped`.
- [x] Docker, Tailscale, Ollama, Gabriel, Maid Bot, and Taildrop are enabled systemd units.
- [x] USB drive mounts with `nofail`; the Pi boots cleanly without it.
- [x] `homelab-boot.service` waits for `docker.service` and `mnt-usbdata.mount`, starts the core stack, and starts the USB-backed private cloud **only if the drive is mounted**.
- [x] `taildrop-usb.service` uses `RequiresMountsFor=/mnt/usbdata`, so it never writes to the SD card by mistake.
- [x] Wi-Fi power saving is disabled through NetworkManager to stop SSH and Tailscale drops.
- [x] Ollama keeps its model resident (`OLLAMA_KEEP_ALIVE=-1`) so the AI agent is ready right after boot.
- [x] Secrets live only in git-ignored `.env` files.
- [x] UFW default-deny firewall; Ollama and every web UI bound to `127.0.0.1`.
- [x] Nightly off-USB backups (`homelab-backup.timer`, `Persistent=true` catches up after an outage) and unattended security upgrades.

## Deploy

```bash
git clone https://github.com/ispence2/blackpi2-homelab ~/homelab-repo
mkdir -p ~/homelab/stacks && cp -r ~/homelab-repo/stacks/* ~/homelab/stacks/
for s in core private-cloud; do cp ~/homelab/stacks/$s/.env.example ~/homelab/stacks/$s/.env; done   # then edit
for f in homelab-boot taildrop-usb; do sed "s/<USER>/$USER/g" ~/homelab-repo/systemd/$f.service | sudo tee /etc/systemd/system/$f.service; done
sudo mkdir -p /etc/systemd/system/ollama.service.d
sudo cp ~/homelab-repo/systemd/ollama-override.conf /etc/systemd/system/ollama.service.d/override.conf
sudo cp ~/homelab-repo/systemd/99-wifi-powersave-off.conf /etc/NetworkManager/conf.d/
sudo systemctl daemon-reload && sudo systemctl enable --now homelab-boot taildrop-usb && sudo systemctl restart ollama
```

Then follow [docs/hardening.md](docs/hardening.md) for the firewall, unattended upgrades, and the nightly backup timer.

## Hardware

| Part | Spec |
| --- | --- |
| Board | Raspberry Pi 5 Model B, 8 GB RAM |
| Boot | 256 GB microSD, Raspberry Pi OS 64-bit (Debian 13 "trixie") |
| Data | 512 GB USB drive, `ext4` |
| Cooling | Case with active fan |
| Access | Headless: SSH, Raspberry Pi Connect, Tailscale |

## Related projects

- [gabriel-pi-agent](https://github.com/ispence2/gabriel-pi-agent) - local AI agent and iPhone PWA hub for this Pi
- [maid-bot](https://github.com/ispence2/maid-bot) - local AI file auto-sorter for the USB drive

## License

MIT
