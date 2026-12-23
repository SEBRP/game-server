# game-server

> **AI usage:** All code in this project was written by hand. The commit that cleaned up this README was made with AI assistance (Claude). Design docs and research notes for this project were created with AI.

Docker Compose stack for running multiple GMod backend servers using the [IPS-Hosting](https://github.com/IPS-Hosting) base image.

```mermaid
graph TB
    Internet["Internet"] --> Proxy["sv-proxy :27015<br/>(public) GSLT"]
    Proxy --> B1["hive_1 :27016<br/>GSLT default=true"]
    Proxy --> B2["hive_2 :27017<br/>GSLT"]
    Proxy --> B3["hive_3 :27018<br/>GSLT"]

    style Proxy stroke:#333,stroke-width:2px
    style B1 stroke:#393,stroke-width:1px
    style B2 stroke:#393,stroke-width:1px
    style B3 stroke:#393,stroke-width:1px
```

## Directory Layout

```text
Dockerfile                # Extends ipshosting/game-gmod:v3
entrypoint-wrapper.sh     # Runtime file sync + arg injection
docker-compose.yml        # Server definitions
.env.example              # GSLT token template (copy to .env)
gmod-server/
  addons/                 # .gma files or legacy folder addons
  cfg/                    # server.cfg, autoexec.cfg overrides
  lua_bin/                # binary modules
  lua_autorun_sv/         # server autorun scripts
```

## Addon & Config Lifecycle

The IPS base image declares `VOLUME /home/ips-hosting`, so files `COPY`'d there at build time are ignored once the volume exists. The Dockerfile stages files into `/ips-hosting/staged/` instead, and `entrypoint-wrapper.sh` syncs them on every container start:

| Path | Flags | Semantics |
| --- | --- | --- |
| `addons/` | `--delete` | Image is source of truth — additions, updates, and deletions are reflected in the volume |
| `lua_bin/` | `--delete` | Same — binary modules are fully managed by the image |
| `lua_autorun_sv/` | `--delete` | Same — server autorun scripts are fully managed by the image |
| `cfg/` | overlay | Config files overwrite existing ones; server-generated files (`banned_user.cfg`, etc.) are preserved |

## Adding a Server

Copy a server block in `docker-compose.yml`, change name / ports / env, add certs.

## Environment Variables

| Variable | Description |
| --- | --- |
| `GAME_PORT`, `MAP`, `GAMEMODE`, `MAX_PLAYERS`, `GSLT`, `TICKRATE`, … | Standard SRCDS settings (IPS base image) |
| `HOST_WORKSHOP_COLLECTION` | Steam Workshop collection ID to mount on startup |
| `EXTRA_ARGS` | Extra srcds launch arguments (e.g. `+sv_lan 1`) |

## Related projects

- [multi-server-stack](https://github.com/SEBRP/multi-server-stack): guide for connecting all of the projects below, with an example compose file.
- [proxy](https://github.com/SEBRP/proxy): the public-facing proxy in front of these servers.
- [gRPC-connector](https://github.com/SEBRP/gRPC-connector): the daemon and the GMod module and addon that the servers use to register (`MULTISERVER_DAEMON_ADDR`, the IP in the compose file is a documentation placeholder).
- [voice-relay](https://github.com/SEBRP/voice-relay): cross-server voice chat.

## Notes

**Async stdout**: `-condebug` blocks the main thread on every console print. With chatty addons, consider [gmsv_async_stdout](https://github.com/WilliamVenner/gmsv_async_stdout) — offloads writes to a background thread. Trade-off: `docker logs`/`docker attach` go silent; use `tail -f console.log` instead.

## License

[MITNC-1.0](LICENSE) (MIT with an exclusion for Anthropic and its affiliates, source-available).
