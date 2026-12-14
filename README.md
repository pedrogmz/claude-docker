# Claude Code en Docker

Una instancia de Claude Code por proyecto, aislada del host. El repositorio del
proyecto se clona dentro de un volumen propio y Claude trabaja ahí; para sacar
los cambios se hace commit y push desde el contenedor.

También puedes montar una carpeta con varios repos y trabajar en todos desde una
sola instancia (ver [Varios repos en una sola instancia](#varios-repos-en-una-sola-instancia)).

Para desplegarlo en un servidor con **Coolify**, ver [COOLIFY.md](COOLIFY.md).

## Estructura

```
claude-docker/
├─ docker-compose.yml            # uso local (una instancia por proyecto)
├─ docker-compose.host.yml       # override: montar una carpeta del host
├─ docker-compose.coolify.yml    # Coolify: build desde Git
├─ compose.coolify-image.yml     # Coolify: imagen ya publicada
├─ Dockerfile                    # node 22 + Claude Code + git/gh/iptables
│                                #   + .NET SDK + Chromium (WebGPU)
├─ entrypoint.sh                 # clona el repo (o varios), prepara git y reenvios
├─ init-firewall.sh              # firewall de egreso (opcional)
├─ claude-memory.md              # memoria de entorno que se instala en ~/.claude
├─ COOLIFY.md                    # guia de despliegue en Coolify
├─ projects/
│  ├─ visual-studio-code.env     # ejemplo de configuracion de un proyecto
│  └─ multi-repo.env             # ejemplo: varios repos montados del host
└─ .dockerignore
```

Cada archivo de `projects/` define un proyecto. `PROJECT_NAME` se usa para crear
contenedores y volúmenes distintos, así que puedes tener varias instancias
levantadas a la vez sin que se pisen.

## Requisitos

- Docker Desktop con Compose v2.
- Git.
- Un repositorio Git por cada proyecto en el que quieras trabajar.
- Acceso a Claude: login interactivo, API key o token OAuth.

## Primer arranque

1. Clona el repositorio que contiene estos archivos y entra a la carpeta:

   ```powershell
   git clone https://github.com/pedrogmz/claude-docker.git
   cd claude-docker
   ```

2. Revisa el proyecto de ejemplo. El repo incluye
   `projects/visual-studio-code.env`; puedes usarlo tal cual o copiarlo para
   tu propio proyecto:

   ```powershell
   Copy-Item projects/visual-studio-code.env projects/mi-proyecto.env
   ```

   Edita `PROJECT_NAME`, `REPO_URL`, `REPO_BRANCH`, `GIT_AUTHOR_NAME` y
   `GIT_AUTHOR_EMAIL` en el archivo que vayas a usar.

3. Construye la imagen y levanta la instancia. Los comandos de ejemplo usan el
   proyecto `visual-studio-code`:

   ```powershell
   docker compose --env-file projects/visual-studio-code.env up -d --build
   docker compose --env-file projects/visual-studio-code.env exec claude claude
   ```

   La primera vez Claude pedirá login (`/login`) o tema. Ese estado queda en el
   volumen `claude-config`, así que solo se hace una vez por proyecto.

## Añadir otro proyecto

Cada proyecto es un env-file distinto con un `PROJECT_NAME` único (minúsculas,
sin espacios). Por ejemplo:

```powershell
Copy-Item projects/visual-studio-code.env projects/mi-proyecto.env
# Edita PROJECT_NAME, REPO_URL y el autor en projects/mi-proyecto.env

docker compose --env-file projects/mi-proyecto.env up -d --build
docker compose --env-file projects/mi-proyecto.env exec claude claude
```

Cada `PROJECT_NAME` crea su propio contenedor, su propio workspace clonado y su
propia configuración de Claude. Repite el proceso para tantos proyectos como
necesites. Si lo que quieres es trabajar en varios repos desde **una sola**
instancia, salta a [Varios repos en una sola instancia](#varios-repos-en-una-sola-instancia).

## Autenticación

Elige una opción en el env-file del proyecto:

| Opción | Variable | Cuándo usarla |
| --- | --- | --- |
| Login interactivo | — | Lo más simple: `/login` dentro del contenedor. |
| API key | `ANTHROPIC_API_KEY` | Facturación por API. |
| Token OAuth de larga duración | `CLAUDE_CODE_OAUTH_TOKEN` | Plan Pro/Max; se genera con `claude setup-token`. |

Para generar el token OAuth puedes ejecutar una sesión puntual:

```powershell
docker compose --env-file projects/visual-studio-code.env run --rm claude claude setup-token
```

También puedes definir los secretos como variables de entorno de PowerShell
antes de lanzar Compose (`$env:ANTHROPIC_API_KEY = "..."`); el entorno del shell
tiene prioridad sobre el env-file y así no quedan escritos en disco. No
commitees tokens en `projects/*.env`.

## Uso diario

Los comandos de ejemplo usan `projects/visual-studio-code.env`; cambia la
ruta por la de tu proyecto:

```powershell
# Sesión persistente en tmux: sobrevive aunque cierres la terminal.
# Si ya existe se reengancha; salir sin cerrarla: Ctrl+b y luego d
docker compose --env-file projects/visual-studio-code.env exec claude tmux new -A -s claude claude

# Sesión directa (se cierra al cerrar la terminal; retómala con claude --continue)
docker compose --env-file projects/visual-studio-code.env exec claude claude

# Sesión puntual, se borra al salir (comparte workspace y config)
docker compose --env-file projects/visual-studio-code.env run --rm claude claude

# Prompt no interactivo
docker compose --env-file projects/visual-studio-code.env run --rm claude claude -p "revisa los tests"

# Shell dentro del contenedor
docker compose --env-file projects/visual-studio-code.env exec claude bash

# Logs / apagar
docker compose --env-file projects/visual-studio-code.env logs -f
docker compose --env-file projects/visual-studio-code.env down
```

`docker compose down` **no** borra los volúmenes (el trabajo se conserva). Para
borrarlos: añade `-v` (destructivo).

## Git

- `entrypoint.sh` clona `REPO_URL` en `/workspace` o cada entrada de `REPOS` en
  `/workspace/<nombre>`, solo si esa carpeta aún no tiene un checkout. Con
  `HOST_WORKSPACE` no clona nada: usa la carpeta montada tal cual.
- `REPO_SUBMODULES=1` añade `--recurse-submodules` (para repos con submódulos).
- `GIT_AUTHOR_NAME` / `GIT_AUTHOR_EMAIL` configuran la identidad de los commits.
- `GITHUB_TOKEN` se usa como credential helper HTTPS y por `gh`, sin escribirlo
  a disco. Para repos privados por SSH, descomenta el volumen de `${SSH_DIR}` en
  `docker-compose.yml` y define `SSH_DIR` en el env con una ruta absoluta.
- El env de ejemplo apunta a `microsoft/vscode`, que es público: el clone
  inicial funciona sin token; el token solo hace falta para push/PRs con `gh`.

Flujo típico: Claude trabaja en la carpeta del proyecto (`/workspace` o
`/workspace/<nombre>` con `REPOS`), hace commit en una rama y push. Luego haces
`git pull` en tu copia del host (o abres un PR). Con `HOST_WORKSPACE` los cambios
ya están en el host y solo queda commitear/pushear desde dentro o desde fuera.

## Varios repos en una sola instancia

Hay dos formas. La primera es la recomendada si los proyectos se referencian
entre sí o necesitan archivos que no están en Git; la segunda sirve para un
entorno limpio y reproducible.

### Opción A: montar una carpeta del host (varios repos a la vez)

Útil cuando ya tienes los repos clonados y quieres que Claude vea la misma
estructura que tú. Es lo habitual cuando los proyectos se necesitan como
hermanos: por ejemplo, `web` compila contra `../api` o lee datos de
`../shared-data`, que no está en Git.

El repo incluye `projects/multi-repo.env` como ejemplo. Ajusta `HOST_WORKSPACE`
a tu ruta:

```dotenv
PROJECT_NAME=multi-repo
HOST_WORKSPACE=C:/Users/TU_USUARIO/Documents/mis-proyectos
REPO_URL=
GIT_AUTHOR_NAME=Tu Nombre
GIT_AUTHOR_EMAIL=tu@email.com
ENABLE_FIREWALL=1
```

Levántalo con el override, que sustituye el volumen `workspace` por el bind
mount:

```powershell
docker compose -f docker-compose.yml -f docker-compose.host.yml `
  --env-file projects/multi-repo.env up -d --build

docker compose -f docker-compose.yml -f docker-compose.host.yml `
  --env-file projects/multi-repo.env exec claude claude
```

Dentro del contenedor, `/workspace` es tu carpeta:

```
/workspace/api
/workspace/web
/workspace/shared-data
```

Ventajas: no hay que clonar ni copiar nada, se conservan `.env`, certificados,
artefactos compilados, `node_modules`, etc., y Claude puede trabajar en todos los
proyectos en la misma sesión. Ten en cuenta que Claude ve **todo** lo que haya en
esa carpeta (incluidos datos privados y logs) y que en Windows el bind mount es
más lento que un volumen. El firewall sigue activo.

### Opción B: clonar varios repos en subcarpetas

Si prefieres un workspace limpio dentro del volumen, define `REPOS` en el env en
lugar de `REPO_URL`:

```dotenv
PROJECT_NAME=mi-proyecto
REPOS="api=https://github.com/usuario/api.git web=https://github.com/usuario/web.git|develop"
REPO_BRANCH=main
REPO_SUBMODULES=0
```

El entrypoint los clona en `/workspace/api` y `/workspace/web` (este último en la
rama `develop`). Formato de cada entrada: `[nombre=]url[|rama]`; si omites el
nombre se usa el del repo. Pon `REPO_SUBMODULES=1` si algún repo usa submódulos.

Limitación: solo se clona lo que está en Git. No tendrás archivos `.env`,
certificados, artefactos compilados, `node_modules/` ni carpetas de datos; si
los necesitas, usa la Opción A. `REPOS` y `REPO_URL` no se combinan: si defines
`REPOS`, `REPO_URL` se ignora.

## Herramientas para proyectos (.NET y navegador)

La imagen no es solo para editar texto: incluye lo necesario para compilar y
probar proyectos reales dentro del contenedor.

- **.NET SDK** (`DOTNET_SDK_CHANNEL`, por defecto `10.0`). Permite
  `dotnet restore/build/test` sin instalar nada más. El paquete se cachea en el
  volumen `nuget-cache`.
- **Chromium headless** (`/usr/bin/chromium`) con SwiftShader, suficiente para
  WebGPU sin GPU real. `BROWSER_PATH` apunta ahí por defecto.
- **PostgreSQL client** (`psql`) y `socat` para diagnosticar y reenviar puertos.

### Probar un cliente web desde el contenedor

WebGPU solo existe en contextos seguros (`https://` o `localhost`). Si el
servicio web vive en otra red Docker, reenvía su puerto a loopback:

```dotenv
FORWARD_PORTS=8080=web:8080 5000=api:5000
```

El entrypoint arranca `socat` y el navegador puede abrir
`http://localhost:8080`. En Linux, Chromium usa por defecto
`--enable-unsafe-webgpu --use-angle=swiftshader --enable-unsafe-swiftshader
--enable-features=Vulkan --use-vulkan=swiftshader`; en Windows los scripts usan Edge con D3D11.

Los dos flags de Vulkan son obligatorios para pintar en un canvas WebGPU: sin
ellos el primer frame presentado falla (`Could not find
SharedImageBackingFactory ... WebgpuSwapChainTexture`) y la página pierde todos
sus dispositivos WebGPU. `requestAdapter()` sigue funcionando, así que una
prueba sin canvas no lo detecta.

Ejemplo mínimo de comprobación de WebGPU:

```sh
chromium --headless=new --no-sandbox --disable-dev-shm-usage \
  --enable-unsafe-webgpu --use-angle=swiftshader --enable-unsafe-swiftshader \
  --enable-features=Vulkan --use-vulkan=swiftshader \
  --virtual-time-budget=8000 --dump-dom http://localhost:8080
```

## Memoria del entorno

Claude Code carga `~/.claude/CLAUDE.md` en todas las sesiones. El entrypoint
copia `claude-memory.md` a `~/.claude/CLAUDE.DOCKER.md` y añade un import
`@CLAUDE.DOCKER.md` a `CLAUDE.md`, así que:

- la guía de herramientas (Node, .NET, Chromium, `FORWARD_PORTS`, firewall) se
  refresca en cada redeploy sin que tengas que pegarla en el chat;
- si ya tienes tu propio `CLAUDE.md` en ese volumen, se conserva y solo se le
  añade la línea de import.

Edita `claude-memory.md` si quieres cambiar lo que Claude sabe del contenedor.
Los detalles de cada proyecto (servicios, comandos) van mejor en un `CLAUDE.md`
dentro del repo, que Claude carga al entrar en esa carpeta.

## Firewall de egreso

`ENABLE_FIREWALL=1` limita la salida a los dominios que necesitan Claude, git,
GitHub y npm. Requiere las capabilities `NET_ADMIN`/`NET_RAW` que ya están en el
compose. Si usas un proxy corporativo o un mirror de npm, ponlo a `0`.

## Notas

- El contenedor corre como el usuario sin privilegios `claude` (también con
  `docker compose exec`), así que `claude --dangerously-skip-permissions`
  funciona y no se ejecuta nada como root.
- La imagen usa Node 22.
- `DISABLE_AUTOUPDATER=1`: para actualizar Claude, cambia
  `CLAUDE_CODE_VERSION` y reconstruye (`up -d --build`).
- El contenedor no trae el stack del proyecto ni el CLI de Docker. Para
  levantar ese stack sigue usando el compose del propio proyecto desde el host. Si quieres que Claude lo haga desde dentro, añade el
  CLI de Docker a la imagen y monta `/var/run/docker.sock`; ten en cuenta que
  eso da al contenedor control sobre el Docker del host.
- Rellena `GIT_AUTHOR_NAME` y `GIT_AUTHOR_EMAIL` en el env del proyecto: sin
  ellos, `git commit` dentro del contenedor fallará.
- Los volúmenes son por proyecto: `claude-<PROJECT_NAME>_workspace`,
  `claude-<PROJECT_NAME>_claude-config` y `claude-<PROJECT_NAME>_npm-cache`.
  Con `docker-compose.host.yml` el volumen `workspace` no se usa: el trabajo
  queda directamente en la carpeta del host.
- En modo bind mount, si Claude no puede escribir, revisa los permisos de la
  carpeta compartida en Docker Desktop. En Linux, alinea `USER_UID`/`USER_GID`
  con tu usuario del host.
