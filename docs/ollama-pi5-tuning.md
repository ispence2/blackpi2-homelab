# Ollama tuning on a Raspberry Pi 5 (8 GB)

Goal: keep one useful local model **always ready** for an AI agent and a file-sorting daemon, while about 15 Docker containers share the same 8 GB of RAM.

## Final configuration

`/etc/systemd/system/ollama.service.d/override.conf`:

```ini
[Service]
Environment="OLLAMA_HOST=127.0.0.1:11434"
Environment="OLLAMA_MAX_LOADED_MODELS=1"
Environment="OLLAMA_NUM_PARALLEL=1"
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
Environment="OLLAMA_KEEP_ALIVE=-1"
```

Client-side options used by every caller (Gabriel and Maid Bot):

```json
{ "model": "llama3.2:3b", "keep_alive": -1, "options": { "num_thread": 3, "num_ctx": 4096 } }
```

| Setting | Why |
| --- | --- |
| `OLLAMA_HOST=127.0.0.1:11434` | No login on the Ollama API, so it listens on localhost only; Gabriel and Maid Bot run on the host. |
| `OLLAMA_KEEP_ALIVE=-1` | The model never unloads, so there is no long cold load before an answer. |
| `OLLAMA_MAX_LOADED_MODELS=1` | Only one model can occupy RAM; no surprise second copy. |
| `OLLAMA_NUM_PARALLEL=1` | One request at a time keeps the KV cache small and predictable. |
| `OLLAMA_FLASH_ATTENTION=1` + `OLLAMA_KV_CACHE_TYPE=q8_0` | Roughly halves KV-cache memory versus f16 with no noticeable quality loss at 4K context. |
| `num_ctx` 4096 on **every** client | Different context sizes force Ollama to reload the model; aligning all clients avoids reloads. |
| `num_thread` 3 | Faster than 4 on a busy Pi (see benchmark). |

## Benchmark: 3 threads vs 4 threads

Model `llama3.2:3b`, same prompt, Pi 5 8 GB running the full homelab:

| Threads | Generation speed |
| --- | --- |
| 4 | about **2.7 tok/s** |
| **3** | **3.2-3.6 tok/s** (about 35% faster) |

With every core busy, inference threads compete with Docker, Tailscale, and the OS. Leaving one core free removes that contention, so fewer threads produce tokens faster.

## Model pruning

Larger and duplicate models (a 7B general model, a 3B coder model, and an extra 3B variant) were removed. One general 3B chat model fits the use case (the small embedding model was removed later once Open WebUI was retired) and cut swap use from about 1.6 GiB to about 1.1-1.3 GiB while keeping the model resident full time.

## Verify

```bash
ollama ps                                # model listed with UNTIL "Forever"
systemctl show ollama -p Environment
curl -s localhost:11434/api/generate \
  -d '{"model":"llama3.2:3b","prompt":"hi","stream":false,"options":{"num_thread":3,"num_ctx":4096}}' \
  | jq '.eval_count / (.eval_duration / 1e9)'   # tokens per second
```
