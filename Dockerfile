# syntax=docker/dockerfile:1
ARG NODE_VERSION=22
FROM node:${NODE_VERSION}-bookworm-slim

ARG CLAUDE_CODE_VERSION=latest
ARG USER_UID=1000
ARG USER_GID=1000
# .NET SDK channel installed for building/testing projects (e.g. ASP.NET apps).
# Override at build time with --build-arg DOTNET_SDK_CHANNEL=9.0 if needed.
ARG DOTNET_SDK_CHANNEL=10.0

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends \
        aggregate \
        ca-certificates \
        chromium \
        curl \
        dnsutils \
        fonts-liberation \
        gh \
        git \
        iproute2 \
        ipset \
        iptables \
        jq \
        less \
        libgl1-mesa-dri \
        libicu72 \
        libvulkan1 \
        mesa-vulkan-drivers \
        openssh-client \
        postgresql-client \
        procps \
        ripgrep \
        socat \
        sudo \
        tmux \
        unzip \
    && rm -rf /var/lib/apt/lists/*

# .NET SDK: used to build and test projects inside the container. Installed to
# /usr/local/dotnet so it does not collide with any distro package.
RUN curl -fsSL https://dot.net/v1/dotnet-install.sh -o /tmp/dotnet-install.sh \
    && bash /tmp/dotnet-install.sh --channel "${DOTNET_SDK_CHANNEL}" --install-dir /usr/local/dotnet \
    && ln -s /usr/local/dotnet/dotnet /usr/local/bin/dotnet \
    && rm /tmp/dotnet-install.sh

ENV DOTNET_ROOT=/usr/local/dotnet \
    PATH="/usr/local/dotnet:${PATH}" \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1 \
    DOTNET_SKIP_FIRST_TIME_EXPERIENCE=1 \
    NUGET_XMLDOC_MODE=skip \
    BROWSER_PATH=/usr/bin/chromium

# Version fijada en build time; sube CLAUDE_CODE_VERSION para actualizar.
RUN npm install -g "@anthropic-ai/claude-code@${CLAUDE_CODE_VERSION}" \
    && npm cache clean --force

# Sustituye el usuario "node" de la imagen base por "claude" con UID/GID
# configurables (en Linux conviene alinearlos con tu usuario del host).
RUN userdel --remove node 2>/dev/null || true \
    && groupdel node 2>/dev/null || true \
    && groupadd --gid "${USER_GID}" claude \
    && useradd --uid "${USER_UID}" --gid claude --create-home --shell /bin/bash claude \
    && mkdir -p /workspace /home/claude/.claude /home/claude/.npm /home/claude/.nuget/packages \
    && chown -R claude:claude /workspace /home/claude

COPY entrypoint.sh /usr/local/bin/entrypoint.sh
COPY init-firewall.sh /usr/local/bin/init-firewall.sh
# Memoria que el entrypoint instala en el volumen de config de Claude.
COPY claude-memory.md /opt/claude-docker/CLAUDE.md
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
