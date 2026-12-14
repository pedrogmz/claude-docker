# KryonMU (rama `kryonmu`)

Esta rama es `main` más la configuración propia de KryonMU. `main` es genérica;
todo lo que depende de KryonMU vive solo aquí:

| Archivo | Para qué |
| --- | --- |
| `docker-compose.kryonmu.yml` | Compose del recurso de Coolify: red `kryonmu-dev` y carpeta compartida del cliente WASM. |
| `projects/kryonmu.env` | Uso local con la carpeta `KryonMU` del host montada (`docker-compose.host.yml`). |
| `KRYONMU.md` | Esta guía. |

Los archivos genéricos (`Dockerfile`, `entrypoint.sh`, `docker-compose.coolify.yml`,
README…) no se tocan en esta rama. Las mejoras generales se hacen en `main` y se
traen aquí:

```sh
git switch kryonmu
git merge main
git push
```

## Recurso de Coolify

Recurso `claude-docker:kryon-mu` (proyecto KryonMU, entorno development):

| Campo | Valor |
| --- | --- |
| Repo | `pedrogmz/claude-docker` |
| Rama | `kryonmu` |
| Base Directory | `/` |
| Docker Compose Location | `/docker-compose.kryonmu.yml` |

Variables propias además de las generales (`REPOS`/`REPO_URL`, tokens, autor):

```dotenv
DEV_NETWORK=kryonmu-dev
FORWARD_PORTS=8085=proxy:8085 8090=openmu:8080
REPO_SUBMODULES=1   # mu-main usa submódulos
```

## Stack de desarrollo compartido (red `kryonmu-dev`)

```
Coolify / proyecto KryonMU / entorno development
├─ Recurso "open-mu:dev"  (Docker Compose, repo open-mu)
│    postgres + openmu (build desde src/) + proxy (imagen GHCR)
│    red externa: kryonmu-dev
└─ Recurso "claude-docker:kryon-mu" (esta rama)
     red: <su red> + kryonmu-dev
```

1. La red se crea una vez en el servidor: `docker network create kryonmu-dev`.
2. El stack usa el compose de `open-mu` en `/deploy/kryonmu/docker-compose.dev.yml`
   (el de producción está al lado, en `docker-compose.prod.yml`). Construye
   `openmu` en el servidor, usa un volumen `pgdata-dev` propio y el proxy desde
   GHCR con un tag inmutable (`PROXY_TAG`). No reutiliza el `pgdata` ni las
   credenciales de producción.
3. Dentro del contenedor de Claude:

   ```sh
   curl http://proxy:8085/healthz
   curl http://openmu:8080
   # Usuario/clave: SERVICE_USER_POSTGRES / SERVICE_PASSWORD_POSTGRES del
   # recurso dev (pestaña Environment Variables de Coolify).
   psql -h postgres -U <SERVICE_USER_POSTGRES> -d openmu
   ```

   y Chromium abre `http://localhost:8085` (contexto seguro, con WebGPU).

### Carpeta del cliente WASM

`/wasm-client` es la carpeta del host `/data/kryonmu-dev/wasm-client`, que
comparte con el proxy de `kryonmu-dev`. Ahí publica el cliente
`mu-main/scripts/publish-wasm-dev.sh`. Se crea una vez en el servidor:

```sh
mkdir -p /data/kryonmu-dev/wasm-client && chown 1000:1000 /data/kryonmu-dev/wasm-client
```

## Uso local (Windows)

Los repos se necesitan como hermanos: `open-mu-browser-proxy` compila desde
`../open-mu/src` y `mu-main/build-wasm.ps1` lee `../kryon-client-private-data`
por defecto. Por eso en local se monta la carpeta `KryonMU` entera:

```powershell
docker compose -f docker-compose.yml -f docker-compose.host.yml `
  --env-file projects/kryonmu.env up -d --build

docker compose -f docker-compose.yml -f docker-compose.host.yml `
  --env-file projects/kryonmu.env exec claude tmux new -A -s claude claude
```

Claude queda dentro de la sesión de tmux `claude`: cierra la terminal o pulsa
`Ctrl+b` y luego `d` para salir sin cerrarla, y repite el mismo comando para
volver. En Coolify (Terminal o SSH al servidor) el comando es
`docker exec -it <container> tmux new -A -s claude claude`.

Ajusta `HOST_WORKSPACE` en `projects/kryonmu.env` a tu ruta. Dentro del
contenedor quedan `/workspace/open-mu`, `/workspace/mu-main`,
`/workspace/open-mu-browser-proxy` y `/workspace/kryon-client-private-data`.

Sin carpeta del host (Coolify), los repos se clonan con `REPOS`:

```dotenv
REPOS=open-mu=https://github.com/pedrogmz/open-mu.git mu-main=https://github.com/pedrogmz/mu-main.git open-mu-browser-proxy=https://github.com/pedrogmz/open-mu-browser-proxy.git
REPO_BRANCH=main
REPO_SUBMODULES=1
```

Así no hay `.env` del proxy, certificados, WASM compilado ni
`kryon-client-private-data`.
