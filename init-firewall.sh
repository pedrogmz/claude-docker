#!/usr/bin/env bash
# Firewall de egreso para el contenedor de Claude Code.
# Adaptado del devcontainer oficial de anthropics/claude-code.
# Requiere capabilities NET_ADMIN y NET_RAW (ver docker-compose.yml).
set -euo pipefail
IFS=$'\n\t'

echo "[firewall] guardando reglas DNS internas de Docker"
DOCKER_DNS_RULES=$(iptables-save -t nat | grep "127\.0\.0\.11" || true)

iptables -F
iptables -X
iptables -t nat -F
iptables -t nat -X
iptables -t mangle -F
iptables -t mangle -X
ipset destroy allowed-domains 2>/dev/null || true

# Restaura solo la resolucion DNS interna de Docker (127.0.0.11).
if [ -n "$DOCKER_DNS_RULES" ]; then
    iptables -t nat -N DOCKER_OUTPUT 2>/dev/null || true
    iptables -t nat -N DOCKER_POSTROUTING 2>/dev/null || true
    echo "$DOCKER_DNS_RULES" | xargs -L 1 iptables -t nat
fi

# Lo basico antes de cerrar la puerta.
iptables -A OUTPUT -p udp --dport 53 -j ACCEPT
iptables -A INPUT -p udp --sport 53 -j ACCEPT
iptables -A OUTPUT -p tcp --dport 22 -j ACCEPT
iptables -A INPUT -p tcp --sport 22 -m state --state ESTABLISHED -j ACCEPT
iptables -A INPUT -i lo -j ACCEPT
iptables -A OUTPUT -o lo -j ACCEPT

ipset create allowed-domains hash:net

echo "[firewall] obteniendo rangos de GitHub"
gh_ranges=$(curl -fsS https://api.github.com/meta)
echo "$gh_ranges" | jq -e '.web and .api and .git' >/dev/null \
    || { echo "[firewall] ERROR: respuesta inesperada de api.github.com/meta"; exit 1; }

while read -r cidr; do
    [[ "$cidr" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}/[0-9]{1,2}$ ]] \
        || { echo "[firewall] ERROR: CIDR invalido: $cidr"; exit 1; }
    ipset add -exist allowed-domains "$cidr"
done < <(echo "$gh_ranges" | jq -r '(.web + .api + .git)[]' | aggregate -q)

for domain in \
    registry.npmjs.org \
    api.anthropic.com \
    console.anthropic.com \
    claude.ai \
    statsig.com \
    sentry.io \
    raw.githubusercontent.com \
    codeload.github.com \
    objects.githubusercontent.com \
    api.nuget.org \
    globalcdn.nuget.org \
    www.nuget.org; do
    echo "[firewall] resolviendo $domain"
    ips=$(dig +noall +answer A "$domain" | awk '$4 == "A" {print $5}')
    if [ -z "$ips" ]; then
        echo "[firewall] AVISO: no se pudo resolver $domain; se omite"
        continue
    fi
    while read -r ip; do
        [[ "$ip" =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] \
            || { echo "[firewall] ERROR: IP invalida para $domain: $ip"; exit 1; }
        ipset add -exist allowed-domains "$ip"
    done <<< "$ips"
done

# Permite las redes Docker a las que esta unido el contenedor (la red de su
# propio recurso y cualquier red compartida, como una red de desarrollo). Asi puede
# alcanzar servicios hermanos por nombre: web, api, postgres...
while read -r iface_subnet; do
    [ -n "$iface_subnet" ] || continue
    echo "[firewall] permitiendo red local ${iface_subnet}"
    iptables -A INPUT -s "$iface_subnet" -j ACCEPT
    iptables -A OUTPUT -d "$iface_subnet" -j ACCEPT
done < <(ip -o -f inet addr show scope global | awk '{print $4}')

# La puerta de enlace del host (DNS de Docker y servicios publicados en el host).
HOST_IP=$(ip route | grep default | cut -d" " -f3)
[ -n "$HOST_IP" ] || { echo "[firewall] ERROR: no se detecto la IP del host"; exit 1; }
HOST_NETWORK=$(echo "$HOST_IP" | sed "s/\.[0-9]*$/.0\/24/")
iptables -A INPUT -s "$HOST_NETWORK" -j ACCEPT
iptables -A OUTPUT -d "$HOST_NETWORK" -j ACCEPT

iptables -P INPUT DROP
iptables -P FORWARD DROP
iptables -P OUTPUT DROP

iptables -A INPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m state --state ESTABLISHED,RELATED -j ACCEPT
iptables -A OUTPUT -m set --match-set allowed-domains dst -j ACCEPT
iptables -A OUTPUT -j REJECT --reject-with icmp-admin-prohibited

echo "[firewall] reglas aplicadas; verificando"
if curl --connect-timeout 5 -fsS https://example.com >/dev/null 2>&1; then
    echo "[firewall] ERROR: se pudo alcanzar example.com (el filtro no funciona)"
    exit 1
fi
if ! curl --connect-timeout 5 -fsS https://api.github.com/zen >/dev/null 2>&1; then
    echo "[firewall] ERROR: no se pudo alcanzar api.github.com"
    exit 1
fi
echo "[firewall] OK"
