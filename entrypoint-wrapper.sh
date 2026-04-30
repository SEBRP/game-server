#!/bin/bash

# Entrypoint for docker-compose managed GMod servers.
# Always: install/update → sync files → start server.
# No argument dispatch — compose always runs the full lifecycle.
set -o errexit
set -o pipefail

SERVER_DIR="/home/ips-hosting/garrysmod"
READY_FLAG="/tmp/gmod-ready"
SHARED_CONTENT="/ips-hosting/shared-content"

# Clear ready flag so healthcheck reports unhealthy during setup
rm -f "$READY_FLAG"

function ensure_steamcmd() {
    mkdir -vp /tmp/steamcmd
    cd /tmp/steamcmd

    if [ ! -f "./steamcmd.sh" ]; then
        wget https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz
        tar -xvzf steamcmd_linux.tar.gz
        rm steamcmd_linux.tar.gz
        # First run triggers self-update which exits with "Missing configuration" — let it finish
        ./steamcmd.sh +quit || true
    fi

    # Workaround: SteamCMD needs this dir or app_update fails with disk write error
    mkdir -vp /home/ips-hosting/steamapps
}

function install_or_update() {
    ensure_steamcmd
    cd /tmp/steamcmd

    # Always install from the x86-64 beta branch — we run the 64-bit srcds binary.
    # Validate only on first install (srcds_run_x64 missing), otherwise just update.
    if [ ! -f "/home/ips-hosting/srcds_run_x64" ]; then
        echo "[wrapper] First install — running update with validate (x86-64 branch)..."
        ./steamcmd.sh +force_install_dir /home/ips-hosting +login anonymous +app_update 4020 -beta x86-64 validate +quit
    else
        echo "[wrapper] Server already installed — running update (no validate, x86-64 branch)..."
        ./steamcmd.sh +force_install_dir /home/ips-hosting +login anonymous +app_update 4020 -beta x86-64 +quit
    fi

    # Copy steamclient.so for S_API compatibility
    # Fixes: [S_API FAIL] SteamAPI_Init() failed; unable to locate a running instance of Steam,or a local steamclient.so.
    if [ ! -f "/home/ips-hosting/.steam/sdk32/steamclient.so" ]; then
        mkdir -vp /home/ips-hosting/.steam/sdk32
        cp -v /tmp/steamcmd/linux32/steamclient.so /home/ips-hosting/.steam/sdk32/steamclient.so
    fi
    # Fixes: [S_API] SteamAPI_Init(): Sys_LoadModule failed to load: /home/ips-hosting/.steam/sdk64/steamclient.so
    if [ ! -f "/home/ips-hosting/.steam/sdk64/steamclient.so" ]; then
        mkdir -vp /home/ips-hosting/.steam/sdk64
        cp -v /tmp/steamcmd/linux64/steamclient.so /home/ips-hosting/.steam/sdk64/steamclient.so
    fi
}

function download_content() {
    local content_dir="$SHARED_CONTENT/cstrike"

    # Skip if VPKs already exist in the shared volume
    if [ -d "$content_dir" ] && ls "$content_dir"/*.vpk 1>/dev/null 2>&1; then
        echo "[wrapper] CS:S content already present, skipping download."
        return 0
    fi

    echo "[wrapper] Downloading CS:S content to shared volume..."
    local raw_dir="$SHARED_CONTENT/raw"
    ensure_steamcmd
    cd /tmp/steamcmd
    ./steamcmd.sh +force_install_dir "$raw_dir" +login anonymous +app_update 232330 validate +quit

    rsync \
        --verbose --recursive --human-readable --progress --stats \
        --delete --prune-empty-dirs \
        --include "*/" --include "*.vpk*" --exclude "*" \
        "$raw_dir/cstrike/" "$content_dir"

    rm -rf "$raw_dir"
}

# Sync a directory from the external-shared mount into the server
# Usage: sync_dir <source_subdir> <target_subdir> [--delete]
sync_dir() {
    local source_subdir="$1"
    local target_subdir="$2"
    local delete_flag="$3"

    local shared_source="/ips-hosting/external-shared/$source_subdir"
    local target_dir="$SERVER_DIR/$target_subdir"

    mkdir -p "$target_dir"

    if [ -d "$shared_source" ] && [ "$(ls -A "$shared_source" 2>/dev/null)" ]; then
        echo "[wrapper] Syncing $source_subdir into $target_dir..."
        rsync -a $delete_flag "$shared_source/" "$target_dir/"
    fi
}

function sync_certs() {
    local staged="/ips-hosting/staged-certs"
    local target="$SERVER_DIR/certs"

    if [ -d "$staged" ] && [ "$(ls -A "$staged" 2>/dev/null)" ]; then
        mkdir -p "$target"
        echo "[wrapper] Copying certs into $target..."
        rsync -a "$staged/" "$target/"
    fi
}

function sync_files() {
    sync_dir "addons" "addons" --delete
    sync_dir "lua_bin" "lua/bin" --delete
    sync_dir "lua_autorun_sv" "lua/autorun/server" --delete
    sync_dir "cfg" "cfg" ""
    sync_certs
    echo "[wrapper] File sync complete."
}

function rotate_console_log() {
    local log_file="$SERVER_DIR/console.log"
    local log_dir="$SERVER_DIR/logs/console"

    if [ -f "$log_file" ] && [ -s "$log_file" ]; then
        mkdir -p "$log_dir"
        # Name the rotated log after the time span it covers (file modification timestamps)
        local start_ts end_ts
        start_ts=$(stat -c '%Y' "$log_file" 2>/dev/null)
        end_ts=$(date +%s)
        local start_str end_str
        start_str=$(date -d "@$start_ts" '+%Y-%m-%d_%H-%M-%S' 2>/dev/null || date '+%Y-%m-%d_%H-%M-%S')
        end_str=$(date -d "@$end_ts" '+%Y-%m-%d_%H-%M-%S' 2>/dev/null || date '+%Y-%m-%d_%H-%M-%S')
        mv "$log_file" "$log_dir/console_${start_str}_to_${end_str}.log"
        echo "[wrapper] Rotated console.log → $log_dir/console_${start_str}_to_${end_str}.log"
    fi
}

function start() {
    local cmd="./srcds_run_x64"

    cmd="$cmd -game garrysmod"
    cmd="$cmd -ip ${HOST:-0.0.0.0}"
    cmd="$cmd -port ${GAME_PORT:-27015}"
    cmd="$cmd -strictportbind"
    cmd="$cmd +maxplayers ${MAX_PLAYERS:-10}"
    cmd="$cmd -tickrate ${TICKRATE:-66}"
    cmd="$cmd +map ${MAP:-gm_construct}"
    cmd="$cmd +gamemode ${GAMEMODE:-sandbox}"
    [ -n "$HOST_WORKSHOP_COLLECTION" ] && cmd="$cmd +host_workshop_collection ${HOST_WORKSHOP_COLLECTION}"
    [ -n "$GSLT" ] && cmd="$cmd +sv_setsteamaccount ${GSLT}"
    cmd="$cmd -nohltv -norestart -condebug"

    [ "$INSECURE" == "true" ] && cmd="$cmd -insecure"
    [ "$NOBOTS" == "true" ] && cmd="$cmd -nobots"
    [ "$NOWORKSHOP" == "true" ] && cmd="$cmd -noworkshop"
    [ "$NOADDONS" == "true" ] && cmd="$cmd -noaddons"
    [ "${DISABLELUAREFRESH:-true}" == "true" ] && cmd="$cmd -disableluarefresh"
    [ -n "$EXTRA_ARGS" ] && cmd="$cmd $EXTRA_ARGS"

    cd /home/ips-hosting
    echo "[wrapper] Starting: $cmd"
    # exec replaces the wrapper as PID 1 so srcds receives signals directly.
    # stdbuf -oL -eL forces line-buffered stdout/stderr, otherwise srcds_linux
    # detects the non-TTY pipe and switches to block buffering, hiding logs.
    exec stdbuf -oL -eL $cmd
}

# ── Main lifecycle ──
# the steps should only be done if the content eg doesnt already exist
install_or_update
download_content
sync_files
rotate_console_log
touch "$READY_FLAG"
start
