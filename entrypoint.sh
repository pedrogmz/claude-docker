#!/usr/bin/env bash
# Prepara el workspace (identidad de git y clone inicial) y, opcionalmente,
# activa el firewall. El contenedor ya corre como el usuario "claude".
set -euo pipefail

log() { printf '[entrypoint] %s\n' "$*"; }

# Git puede ver el workspace como "dubious ownership" en bind mounts.
git config --global --add safe.directory /workspace

if [ -n "${GIT_AUTHOR_NAME:-}" ]; then
    git config --global user.name "${GIT_AUTHOR_NAME}"
fi
if [ -n "${GIT_AUTHOR_EMAIL:-}" ]; then
    git config --global user.email "${GIT_AUTHOR_EMAIL}"
fi

# Token para HTTPS sin dejarlo escrito en disco: git lo pide al helper, que lo
# lee del entorno del proceso.
if [ -n "${GITHUB_TOKEN:-}" ]; then
    git config --global "credential.https://github.com.helper" \
        '!f() { echo username=x-access-token; echo "password=${GITHUB_TOKEN}"; }; f'
fi

# Clone inicial: solo si REPO_URL esta definido y /workspace esta vacio.
if [ -n "${REPO_URL:-}" ]; then
    if [ -d /workspace/.git ]; then
        log "el workspace ya contiene un checkout de git; se omite el clone"
    elif [ -n "$(find /workspace -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]; then
        log "AVISO: /workspace no esta vacio y no tiene .git; se omite el clone"
    else
        clone_args=(clone --origin origin)
        if [ -n "${REPO_BRANCH:-}" ]; then
            clone_args+=(--branch "${REPO_BRANCH}")
        fi
        log "clonando ${REPO_URL} en /workspace"
        git "${clone_args[@]}" "${REPO_URL}" /workspace
    fi
fi

# Firewall de salida opcional. El usuario "claude" solo puede lanzar este
# script por sudo (ver Dockerfile); requiere cap_add NET_ADMIN/NET_RAW.
if [ "${ENABLE_FIREWALL:-0}" = "1" ]; then
    log "activando firewall de salida"
    if [ "$(id -u)" -eq 0 ]; then
        /usr/local/bin/init-firewall.sh
    else
        sudo -n /usr/local/bin/init-firewall.sh
    fi
fi

if [ "$#" -eq 0 ]; then
    set -- sleep infinity
fi

exec "$@"
