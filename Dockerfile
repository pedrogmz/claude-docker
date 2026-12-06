# syntax=docker/dockerfile:1
ARG NODE_VERSION=22
FROM node:${NODE_VERSION}-bookworm-slim

ARG CLAUDE_CODE_VERSION=latest
ARG USER_UID=1000
ARG USER_GID=1000

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        aggregate \
        ca-certificates \
        curl \
        dnsutils \
        gh \
        git \
        iproute2 \
        ipset \
        iptables \
        jq \
        less \
        openssh-client \
        procps \
        ripgrep \
        sudo \
        unzip \
    && rm -rf /var/lib/apt/lists/*

# Version fijada en build time; sube CLAUDE_CODE_VERSION para actualizar.
RUN npm install -g "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" \
    && npm cache clean --force

# Sustituye el usuario "node" de la imagen base por "claude" con UID/GID
# configurables (en Linux conviene alinearlos con tu usuario del host).
RUN userdel --remove node 2>/dev/null || true \
    && groupdel node 2>/dev/null || true \
    && groupadd --gid "${USER_GID}" claude \
    && useradd --uid "${USER_UID}" --gid claude --create-home --shell /bin/bash claude \
    && mkdir -p /workspace /home/claude/.claude /home/claude/.npm \
    && chown -R claude:claude /workspace /home/claude

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY init-firewall.sh /usr/local/bin/init-firewall.sh
RUN chmod +x /usr/local/bin/entrypoint.sh /usr/local/bin/init-firewall.sh \
    && printf 'claude ALL=(root) NOPASSWD: /usr/local/bin/init-firewall.sh\n' \
        > /etc/sudoers.d/claude-firewall \
    && chmod 0440 /etc/sudoers.d/claude-firewall

# El contenedor corre como usuario sin privilegios. Asi `docker compose exec`
# (que no pasa por el entrypoint) tambien ejecuta Claude como "claude" y no
# como root, y --dangerously-skip-permissions sigue siendo valido.
USER claude
ENV HOME=/home/claude \
    CLAUDE_CONFIG_DIR=/home/claude/.claude \
    DISABLE_AUTOUPDATER=1

WORKDIR /workspace

ENTRYPOINT ["/usr/local/bin/entrypoint.sh"]
CMD ["sleep", "infinity"]
