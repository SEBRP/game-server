# ─── GMod server image with custom entrypoint ───
#
# Extends the IPS-Hosting gmod image with a wrapper entrypoint that:
#   - Downloads CS:S content to a shared volume (once across all containers)
#   - Syncs addons, cfg, lua_bin, and certs from external-shared mounts
#   - Sets a ready flag for healthcheck-based boot sequencing
#
# Build:
#   docker build -t ghcr.io/sebrp/gmod-server:latest game-server/
#
# Runtime mounts (see docker-compose.yml)

FROM ipshosting/game-gmod:v3

# Pre-create mount points so the entrypoint doesn't need mkdir
# (avoids permission errors when volumes are mounted as root)
RUN mkdir -p /ips-hosting/shared-content/raw /ips-hosting/shared-content/cstrike \
    && chown -R ips-hosting:ips-hosting /ips-hosting/shared-content

COPY --chown=ips-hosting:ips-hosting --chmod=777 entrypoint-wrapper.sh /ips-hosting/entrypoint-wrapper.sh

ENTRYPOINT ["/bin/bash", "/ips-hosting/entrypoint-wrapper.sh"]
