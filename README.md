# BlackPi2 Homelab - Raspberry Pi 5 Private Cloud and Local AI

> A production-hardened, self-hosted homelab on a single **Raspberry Pi 5 (8 GB)**: private cloud, media, smart home, DNS ad blocking, monitoring, and a local AI agent, all reachable from an iPhone over **Tailscale HTTPS** and able to **recover on its own after a power loss**.

![Raspberry Pi 5](https://img.shields.io/badge/Raspberry%20Pi%205-8%20GB-C51A4A?logo=raspberrypi&logoColor=white)
![Debian 13](https://img.shields.io/badge/Debian-13%20trixie-A81D33?logo=debian&logoColor=white)
![Docker](https://img.shields.io/badge/Docker-Compose-2496ED?logo=docker&logoColor=white)
![Tailscale](https://img.shields.io/badge/Tailscale-HTTPS%20Serve-242424?logo=tailscale)
![Ollama](https://img.shields.io/badge/Ollama-local%20LLM-000000)

## Highlights

- **15 containers + a local LLM on 8 GB of RAM** with a tuned Ollama (`q8_0` KV cache, flash attention, `OLLAMA_KEEP_ALIVE=-1`). Benchmarked **3 threads at 3.2-3.6 tok/s vs 2.7 tok/s on 4 threads**. Details: [docs/ollama-pi5-tuning.md](docs/ollama-pi5-tuning.md)
- **Zero open ports to the internet:** web UIs bind to localhost or the LAN and are published only to the tailnet with **Tailscale Serve** (automatic HTTPS certificates).
- **512 GB USB data drive** formatted `ext4` and mounted with `nofail`, so the Pi always boots, even with the drive unplugged.
- **Power-loss resilient:** a USB-aware `homelab-boot.service` brings every stack back in order after a cold boot.
- **Taildrop to USB:** files shared from an iPhone land on the USB drive and are auto-sorted by [Maid Bot](https://github.com/ispence2/maid-bot).
- **Local AI agent:** [Gabriel](https://github.com/ispence2/gabriel-pi-agent), a zero-dependency Python agent (about 33 MB of RAM) with an iPhone PWA that monitors and manages this whole stack.

## Architecture

```mermaid
flowchart TB
    subgraph Clients["Tailnet devices"]
        IP["iPhone (Tailscale + PWAs)"]
        LT["Laptop"]
    end
    subgraph Pi["Raspberry Pi 5 · 8 GB · Debian 13"]
        TSS["Tailscale Serve<br/>HTTPS, tailnet-only"]
        subgraph Host["Host services (systemd)"]
            OL["Ollama<br/>llama3.2:3b kept hot"]
            GB["Gabriel agent"]
            MB["Maid Bot"]
            TD["taildrop-usb"]
            HB["homelab-boot"]
        end
        subgraph Core["stacks/core"]
            OW["Open WebUI"]
            HA["Home Assistant"]
            HP["Homepage"]
            AG["AdGuard Home"]
            UK["Uptime Kuma"]
            SX["SearXNG"]
        end
        subgraph Cloud["stacks/private-cloud"]
            VW["Vaultwarden"]
            FB["FileBrowser"]
            ST["Syncthing"]
            JF["Jellyfin"]
            IM["Immich + ML + Postgres + Valkey"]
        end
        DG["Dockge"]
        USB[("512 GB USB ext4<br/>/mnt/usbdata nofail")]
    end
    IP --> TSS
    LT --> TSS
    TSS --> GB
    TSS --> Core
    TSS --> Cloud
    TSS --> DG
    GB --> OL
    MB --> OL
    OW --> OL
    TD --> USB
    MB --> USB
    Cloud --> USB
    HB -.-> DG
    HB -.-> Core
    HB -.-> Cloud
```

## Repository layout

```text
stacks/
  core/compose.yaml            Open WebUI, Home Assistant, Homepage, AdGuard Home, Uptime Kuma, SearXNG
  private-cloud/compose.yaml   Vaultwarden, FileBrowser, Syncthing, Jellyfin, Immich (USB-backed)
  dockge/compose.yaml          Dockge stack manager
  */.env.example               Placeholders only; real .env files are git-ignored
systemd/
  homelab-boot.service         USB-aware ordered startup after boot or power loss
  taildrop-usb.service         Receives Taildrop files straight onto the USB drive
  ollama-override.conf         Pi 5 Ollama tuning
  99-wifi-powersave-off.conf   Keeps Wi-Fi awake for stable SSH/Tailscale
docs/
  ollama-pi5-tuning.md         Benchmarks and reasoning
```

## Tailscale HTTPS routing

Every UI is published with `tailscale serve --bg --https=<port> http://127.0.0.1:<local>` and is reachable only from devices on the tailnet.

| App | Tailnet URL | Local upstream |
| --- | --- | --- |
| Homepage dashboard | `https://pi.example.ts.net` | `127.0.0.1:80` |
| Gabriel agent | `https://pi.example.ts.net:8889` | `127.0.0.1:8888` |
| Immich | `https://pi.example.ts.net:2284` | `127.0.0.1:2283` |
| Jellyfin | `https://pi.example.ts.net:8097` | `127.0.0.1:8096` |
| FileBrowser | `https://pi.example.ts.net:8086` | `127.0.0.1:8085` |
| Vaultwarden | `https://pi.example.ts.net:8223` | `127.0.0.1:8222` |
| Syncthing | `https://pi.example.ts.net:8385` | `127.0.0.1:8384` |
| Open WebUI | `https://pi.example.ts.net:8443` | `127.0.0.1:3000` |
| Home Assistant | `https://pi.example.ts.net:8124` | `127.0.0.1:8123` |
| Uptime Kuma | `https://pi.example.ts.net:3002` | `127.0.0.1:3001` |
| Dockge | `https://pi.example.ts.net:5002` | `127.0.0.1:5001` |
| AdGuard Home | `https://pi.example.ts.net:8084` | `127.0.0.1:8083` |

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
- [x] `homelab-boot.service` waits for `docker.service` and `mnt-usbdata.mount`, starts Dockge and the core stack, and starts the USB-backed private cloud **only if the drive is mounted**.
- [x] `taildrop-usb.service` uses `RequiresMountsFor=/mnt/usbdata`, so it never writes to the SD card by mistake.
- [x] Wi-Fi power saving is disabled through NetworkManager to stop SSH and Tailscale drops.
- [x] Ollama keeps its model resident (`OLLAMA_KEEP_ALIVE=-1`) so the AI agent is ready right after boot.
- [x] Secrets live only in git-ignored `.env` files.

## Deploy

```bash
git clone https://github.com/ispence2/blackpi2-homelab ~/homelab-repo
mkdir -p ~/homelab/stacks && cp -r ~/homelab-repo/stacks/* ~/homelab/stacks/
for s in core private-cloud dockge; do cp ~/homelab/stacks/$s/.env.example ~/homelab/stacks/$s/.env; done   # then edit
for f in homelab-boot taildrop-usb; do sed "s/<USER>/$USER/g" ~/homelab-repo/systemd/$f.service | sudo tee /etc/systemd/system/$f.service; done
sudo mkdir -p /etc/systemd/system/ollama.service.d
sudo cp ~/homelab-repo/systemd/ollama-override.conf /etc/systemd/system/ollama.service.d/override.conf
sudo cp ~/homelab-repo/systemd/99-wifi-powersave-off.conf /etc/NetworkManager/conf.d/
sudo systemctl daemon-reload && sudo systemctl enable --now homelab-boot taildrop-usb && sudo systemctl restart ollama
```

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
