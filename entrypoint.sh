#!/usr/bin/env bash
# Prepara el workspace (identidad de git y clones iniciales) y, opcionalmente,
# activa el firewall. El contenedor ya corre como el usuario "claude".
#
# Modos de workspace:
#   - REPOS: varios repos clonados en subcarpetas de /workspace.
#       REPOS="open-mu=https://github.com/user/open-mu.git mu-main=https://github.com/user/mu-main.git"
#     Formato de cada entrada: [nombre=]url[|rama]. Si se omite el nombre se
#     deriva del repo. REPO_BRANCH es la rama por defecto.
#   - REPO_URL: un unico repo clonado directamente en /workspace (compatibilidad).
#   - Ninguno: se usa /workspace tal cual, por ejemplo con un bind mount.
set -euo pipefail

log() { printf '[entrypoint] %s\n' "$*"; }

# Instala la guia del entorno como memoria de usuario de Claude Code. Se
# refresca en cada arranque para que los cambios de imagen lleguen solos, pero
# se conserva cualquier CLAUDE.md propio mediante un import.
install_claude_memory() {
    local src=/opt/claude-docker/CLAUDE.md
    [ -f "$src" ] || return 0
    local dir="${CLAUDE_CONFIG_DIR:-$HOME/.claude}"
    local doc="$dir/CLAUDE.DOCKER.md"
    local main="$dir/CLAUDE.md"
    mkdir -p "$dir"
    cp "$src" "$doc"
    if [ ! -f "$main" ]; then
        printf '@CLAUDE.DOCKER.md\n' > "$main"
    elif ! grep -qxF '@CLAUDE.DOCKER.md' "$main"; then
        printf '\n# Entorno (claude-docker)\n@CLAUDE.DOCKER.md\n' >> "$main"
    fi
    log "memoria de Claude actualizada en ${doc}"
}

add_safe_dir() {
    local dir="$1"
    [ -d "$dir" ] || return 0
    if ! git config --global --get-all safe.directory | grep -qxF "$dir"; then
        git config --global --add safe.directory "$dir"
    fi
}

# Git puede ver el workspace como "dubious ownership" en bind mounts.
add_safe_dir /workspace
# Con un bind mount, los repos suelen ser subcarpetas (KryonMU/open-mu, etc.).
for d in /workspace/*/; do
    if [ -e "$d/.git" ]; then
        add_safe_dir "${d%/}"
    fi
done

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

clone_repo() {
    local name="$1" url="$2" branch="$3" dest="$4"

    if [ -d "$dest/.git" ]; then
        log "${name}: ya hay un checkout en ${dest}; se omite el clone"
        add_safe_dir "$dest"
        return 0
    fi
    if [ -d "$dest" ] && [ -n "$(find "$dest" -mindepth 1 -maxdepth 1 -print -quit 2>/dev/null)" ]; then
        log "AVISO: ${dest} no esta vacio y no tiene .git; se omite ${name}"
        return 0
    fi

    local clone_args=(clone --origin origin)
    if [ "${REPO_SUBMODULES:-0}" = "1" ]; then
        clone_args+=(--recurse-submodules)
    fi
    if [ -n "$branch" ]; then
        clone_args+=(--branch "$branch")
    fi

    log "clonando ${name} desde ${url} en ${dest}"
    mkdir -p "$(dirname "$dest")"
    git "${clone_args[@]}" "$url" "$dest"
    add_safe_dir "$dest"
}

# Modo multi-repo: cada entrada se clona en /workspace/<nombre>.
if [ -n "${REPOS:-}" ]; then
    # Admite separadores por espacio, coma, punto y coma o salto de linea.
    entries="$(printf '%s' "$REPOS" | tr ',;\n' '   ')"
    IFS=$' \t\n' read -r -a repo_entries <<< "$entries"
    for entry in "${repo_entries[@]}"; do
        [ -n "$entry" ] || continue

        repo_branch="${REPO_BRANCH:-}"
        case "$entry" in
            *"|"*) repo_branch="${entry##*|}"; entry="${entry%%|*}" ;;
        esac

        case "$entry" in
            *"="*) name="${entry%%=*}"; url="${entry#*=}" ;;
            *)     url="$entry"; name="$(basename "$url" .git)" ;;
        esac

        clone_repo "$name" "$url" "$repo_branch" "/workspace/${name}"
    done
fi

# Modo clasico: un solo repo en la raiz de /workspace.
# Si REPOS ya definio varios repos, REPO_URL se ignora para no mezclar modos.
if [ -n "${REPO_URL:-}" ]; then
    if [ -n "${REPOS:-}" ]; then
        log "REPO_URL se ignora porque ya esta definido REPOS"
    else
        clone_repo "$(basename "$REPO_URL" .git)" "$REPO_URL" "${REPO_BRANCH:-}" /workspace
    fi
fi

if [ -z "${REPOS:-}" ] && [ -z "${REPO_URL:-}" ]; then
    log "sin REPOS ni REPO_URL: se usa /workspace tal cual (p. ej. bind mount)"
fi

install_claude_memory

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

# Reenvios TCP locales opcionales, con formato "puerto=host:puerto" separados
# por coma o espacio. Sirven para que el navegador del contenedor use
# http://localhost:<puerto> (contexto seguro: WebGPU solo existe ahi o en
# HTTPS) mientras el servicio real vive en otra red Docker.
#   FORWARD_PORTS="8085=proxy:8085 8090=openmu:8080"
# Requiere socat (ya instalado en la imagen).
if [ -n "${FORWARD_PORTS:-}" ]; then
    forwards="$(printf '%s' "$FORWARD_PORTS" | tr ',;' '  ')"
    IFS=$' \t\n' read -r -a forward_entries <<< "$forwards"
    for fwd in "${forward_entries[@]}"; do
        [ -n "$fwd" ] || continue
        local_port="${fwd%%=*}"
        target="${fwd#*=}"
        if [ "$local_port" = "$fwd" ] || [ -z "$local_port" ] || [ -z "$target" ]; then
            log "AVISO: FORWARD_PORTS ignorado: $fwd (formato puerto=host:puerto)"
            continue
        fi
        log "reenviando 127.0.0.1:${local_port} -> ${target}"
        # Reintenta si el destino aun no existe (el stack puede arrancar despues).
        (
            while true; do
                socat "TCP-LISTEN:${local_port},fork,reuseaddr,bind=127.0.0.1" "TCP:${target}"
                sleep 2
            done
        ) &
        # Tambien en ::1, porque `localhost` puede resolverse primero a IPv6.
        if ip -6 addr show dev lo 2>/dev/null | grep -q "inet6 ::1"; then
            (
                while true; do
                    socat "TCP6-LISTEN:${local_port},fork,reuseaddr,bind=[::1],ipv6only=1" "TCP:${target}" 2>/dev/null
                    sleep 2
                done
            ) &
        fi
    done
fi

if [ "$#" -eq 0 ]; then
    set -- sleep infinity
fi

exec "$@"
