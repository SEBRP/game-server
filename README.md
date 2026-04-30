# Deploy — GMod Servers

Docker Compose stack for running multiple GMod backend servers using the [IPS-Hosting](https://github.com/IPS-Hosting) base image.

- Connection to Proxy:

```mermaid
graph TB
    Internet["Internet"] --> Proxy["sv-proxy :27015<br/>(public)"]
    Proxy --> B1["lobby :27016<br/>default=true, GSLT"]
    Proxy --> B2["darkrp-1 :27017<br/>sv_lan 1"]
    Proxy --> B3["darkrp-2 :27018<br/>sv_lan 1"]

    style Proxy stroke:#333,stroke-width:2px
    style B1 stroke:#393,stroke-width:1px
    style B2 stroke:#393,stroke-width:1px
    style B3 stroke:#393,stroke-width:1px
```

---

## Directory Layout

```bash
deploy/
  docker-compose.yml          # Proxy + server definitions
  .env.example                # GSLT token template (copy to .env)
  certs/                      # folder for certificate stuff
  gmod-server/
    Dockerfile                # Extends ipshosting/game-gmod:v3
    entrypoint-wrapper.sh     # Runtime file sync + arg injection
    addons/                   # .gma files or legacy folder addons
    cfg/                      # server.cfg, autoexec.cfg overrides
```

---

## Addon & Config Lifecycle

The base IPS image declares `VOLUME /home/ips-hosting`, which means files `COPY`'d there at build time get ignored once the volume exists. To work around this, the custom Dockerfile stages files into `/ips-hosting/staged/` (outside the volume). On every container start, `entrypoint-wrapper.sh` syncs them into the running server with `rsync`:

| Path | rsync flags | Semantics |
| --- | --- | --- |
| `addons/` | `--delete` | **Image = source of truth.** Added, updated, and deleted addons in the image are reflected in the volume. |
| `cfg/` | *(overlay)* | Your config files overwrite existing ones, but server-generated files (`banned_user.cfg`, etc.) are preserved. |

---

## Adding a Server

1. Copy a server block in `docker-compose.yml`, change name / ports / env, add certs

---

## Environment Variables

Each server is configured entirely via env vars (`GAME_PORT`, `MAP`, `GAMEMODE`, `GSLT`, etc.) — see the compose file for the full list.

| Variable | Source | Description |
| --- | --- | --- |
| `GAME_PORT`, `MAP`, `GAMEMODE`, `MAX_PLAYERS`, `GSLT`, `TICKRATE`, … | IPS base image | Standard SRCDS settings |
| `EXTRA_ARGS` | Wrapper entrypoint | Arbitrary extra srcds launch arguments (e.g. `+sv_lan 1`) |

---

## Notes

- **Async stdout**: `-condebug` blocks the main thread on every console print (synchronous file I/O + flush). If this becomes a bottleneck with chatty addons, consider [gmsv_async_stdout](https://github.com/WilliamVenner/gmsv_async_stdout) — it offloads console.log writes to a background thread (~95% faster). Trade-off: `docker logs` and `docker attach` output go silent once the module loads; use `tail -f console.log` instead.
