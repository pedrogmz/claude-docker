# Claude Code en Coolify

Coolify no es una IDE: despliega el contenedor y tú entras por el **Terminal**
del recurso (o por SSH al servidor). El patrón es **un recurso de Coolify por
proyecto**, cada uno con su propio `REPO_URL` y sus propios volúmenes. Si
necesitas varios repos dentro del mismo contenedor, usa `REPOS` (ver
[Varios repos en un mismo recurso](#varios-repos-en-un-mismo-recurso)).

```
Coolify
├─ Proyecto "Claude Code"
│  ├─ Recurso visual-studio-code -> volumen workspace A
│  └─ Recurso otro-proyecto      -> volumen workspace B
```

Cada contenedor clona su repo dentro de su volumen en el primer arranque. El
repo objetivo **no** se conecta a Coolify: lo clona el entrypoint en runtime.

## Antes de empezar

- Coolify v4 con un servidor Docker.
- Un repositorio Git para estos archivos (Opción A) **o** un registro de
  imágenes tipo GHCR (Opción B).
- Un token de Claude (`CLAUDE_CODE_OAUTH_TOKEN` o `ANTHROPIC_API_KEY`).
- Opcional: `GITHUB_TOKEN` si el repo objetivo es privado o quieres que `gh`
  funcione dentro del contenedor.

No hace falta dominio, proxy ni puerto publicado: es un contenedor de trabajo,
no una web. No le asignes dominio en Coolify.

Si vas a generar el token OAuth o publicar la imagen desde tu máquina, clona
primero el repo y entra a la carpeta:

```powershell
git clone https://github.com/pedrogmz/claude-docker.git
cd claude-docker
```

## Cómo entrar a trabajar

1. Abre el recurso en Coolify → **Terminal**.
2. Selecciona el contenedor `claude` y ejecuta:

   ```sh
   claude
   ```

Para sesiones largas o para pegar texto cómodamente, es mejor SSH al servidor:

```sh
docker ps --filter name=<nombre-del-recurso>
docker exec -it <container> claude
```

El TUI funciona en el terminal web, pero SSH da mejor experiencia con atajos,
scroll y pegado. Si se corta la sesión, dentro del contenedor puedes retomarla
con `claude --continue` (las sesiones viven en el volumen `claude-config`).

Para lanzar algo sin TUI:

```sh
claude -p "revisa los tests y corrige lo que falle"
claude --dangerously-skip-permissions -p "..."
```

---

## Opción A: build desde Git (Docker Compose)

Úsala si ya tienes un repo para la infraestructura. No necesitas registry.

### 1. Sube estos archivos a un repo

Puede ser un repo nuevo cuyo contenido sea esta carpeta, o una carpeta
`claude-docker/` dentro de un repo mayor. El archivo que usa Coolify es
`docker-compose.coolify.yml` (no el `docker-compose.yml` local).

### 2. Crea el recurso en Coolify

1. Entra al proyecto y pulsa **+ New**.
2. Elige **Application** y conecta el repo de infraestructura (público, deploy
   key o GitHub App).
3. En **Build pack / Build strategy** elige **Docker Compose**.
4. Configura las rutas:

   | Repo | Base Directory | Docker Compose Location |
   | --- | --- | --- |
   | El repo ES esta carpeta | `/` | `docker-compose.coolify.yml` |
   | El repo contiene `claude-docker/` | `/claude-docker` | `docker-compose.coolify.yml` |

   El `build.context: .` del compose se resuelve contra el Base Directory.
5. No añadas dominio ni puertos.

### 3. Variables de entorno del recurso

En **Environment Variables** define, como mínimo (los valores de ejemplo están
en `projects/visual-studio-code.env`):

```dotenv
REPO_URL=https://github.com/microsoft/vscode.git
REPO_BRANCH=main
GIT_AUTHOR_NAME=Tu Nombre
GIT_AUTHOR_EMAIL=tu@email.com
CLAUDE_CODE_OAUTH_TOKEN=...   # o ANTHROPIC_API_KEY
GITHUB_TOKEN=...              # opcional, para push/gh
ENABLE_FIREWALL=1
```

Marca los tokens como **Locked** (y no como build variables). Coolify crea
automáticamente las variables que aparecen como `${...}` en el compose.

### 4. Deploy

Pulsa **Deploy** y espera. El log debe mostrar el clone del repo objetivo.
Después entra por **Terminal** y ejecuta `claude`. El ejemplo usa
`microsoft/vscode`, que es grande: el primer clone puede tardar varios minutos.

### 5. Añadir otro proyecto

Usa **Resource Operations → Clone** sobre el recurso existente, o crea otra
Application desde el mismo repo y compose. Cambia solo:

```dotenv
REPO_URL=https://github.com/usuario/otro-proyecto.git
REPO_BRANCH=main
GIT_AUTHOR_NAME=...
GIT_AUTHOR_EMAIL=...
```

Cada recurso recibe su propio proyecto de Compose y sus propios volúmenes. No
hace falta `PROJECT_NAME`: Coolify ya aísla por recurso.

> Al cambiar `REPO_URL` en un recurso que ya clonó, el entrypoint **no** cambia
> de repo (el workspace ya tiene `.git`). Crea un recurso nuevo o borra el
> volumen `workspace` de ese recurso a propósito.

---

## Opción B: imagen prebuilt + Docker Compose Empty

Úsala si quieres añadir proyectos solo desde la UI, sin rebuild por proyecto.

### 1. Publica la imagen

Desde tu máquina, en la carpeta donde clonaste este repo:

```powershell
# Token de GitHub con permiso write:packages (o usa docker login interactivo)
$env:GH_TOKEN | docker login ghcr.io -u TU_USUARIO --password-stdin

# Ajusta la arquitectura del servidor: linux/amd64 o linux/arm64
docker buildx build --platform linux/amd64 `
  -t ghcr.io/TU_USUARIO/claude-code:latest --push .
```

Si el paquete GHCR queda privado, añade las credenciales del registry en
Coolify (**Keys & Tokens → Registry** o equivalente) con un PAT `read:packages`.
Si lo haces público, no hace falta.

### 2. Crea un Service en Coolify

1. **+ New → Docker Compose Empty**.
2. Pega el contenido de `compose.coolify-image.yml`.
3. Guarda y ve a **Environment Variables** (toma como referencia
   `projects/visual-studio-code.env`):

   ```dotenv
   CLAUDE_IMAGE=ghcr.io/TU_USUARIO/claude-code:latest
   REPO_URL=https://github.com/microsoft/vscode.git
   REPO_BRANCH=main
   GIT_AUTHOR_NAME=Tu Nombre
   GIT_AUTHOR_EMAIL=tu@email.com
   CLAUDE_CODE_OAUTH_TOKEN=...
   GITHUB_TOKEN=...
   ENABLE_FIREWALL=1
   ```

   Si el servidor usa un proxy/DNS raro o el firewall falla al arrancar,
   cámbialo a `0`.

4. **Deploy** → **Terminal** → `claude`.

### 3. Añadir otro proyecto

**Resource Operations → Clone** el Service y cambia `REPO_URL`, `REPO_BRANCH`,
autor y tokens. Los volúmenes del clon son nuevos y quedan aislados.

### 4. Actualizar Claude Code

Reconstruye y publica una nueva imagen (mejor con un tag de versión, no solo
`latest`), y en Coolify usa **Restart → Pull latest and restart** o redeploy.

---

## Varios repos en un mismo recurso

Coolify no puede montar una carpeta del host, pero `REPOS` sí funciona dentro de
un recurso: cada repo se clona en `/workspace/<nombre>`.

```dotenv
PROJECT_NAME=kryonmu
REPOS=open-mu=https://github.com/pedrogmz/open-mu.git mu-main=https://github.com/pedrogmz/mu-main.git open-mu-browser-proxy=https://github.com/pedrogmz/open-mu-browser-proxy.git
REPO_BRANCH=main
REPO_SUBMODULES=1
```

Deja `REPO_URL` vacío (si defines `REPOS`, se ignora `REPO_URL`). Formato de
cada entrada: `[nombre=]url[|rama]`.

Limitaciones:

- Solo tendrás lo que está en Git. No habrá `.env`, certificados, WASM
  compilado, `node_modules` ni carpetas de datos privadas.
- Si el proyecto los necesita (es el caso de `open-mu-browser-proxy` +
  `mu-main` + `kryon-client-private-data`), trabaja en local con
  `docker-compose.host.yml`, o prepara una imagen/repo que incluya esos datos.
- Para aislamiento real entre proyectos, sigue usando un recurso por proyecto.

## Stack de desarrollo compartido (red `kryonmu-dev`)

Patrón para que Claude compile y pruebe un proyecto que necesita servicios
aparte (base de datos, servidor, proxy) sin montar el socket de Docker.

```
Coolify / proyecto KryonMU / entorno development
├─ Recurso "kryonmu-dev"  (Docker Compose, repo open-mu)
│    postgres + openmu (build desde src/) + proxy (imagen GHCR)
│    red externa: kryonmu-dev
└─ Recurso "claude-docker:mu-main-fork" (este repo)
     red: <su red> + kryonmu-dev
```

1. **Crea la red una vez** en el servidor (SSH):

   ```sh
   docker network create kryonmu-dev
   ```

2. **Crea el recurso del stack de desarrollo** con el compose del repo
   `open-mu` (`/deploy/kryonmu/docker-compose.dev.yml`; el de producción está al
   lado, en `docker-compose.prod.yml`). Ese archivo construye `openmu`
   en el servidor, usa un volumen `pgdata-dev` propio y publica la imagen del
   proxy desde GHCR con un tag inmutable (`PROXY_TAG`). No reutiliza el
   `pgdata` ni las credenciales de producción.

3. **Conecta el recurso de Claude** a la misma red. En `docker-compose.coolify.yml`
   ya está el bloque `networks.dev` (nombre configurable con `DEV_NETWORK`,
   por defecto `kryonmu-dev`). Define además:

   ```dotenv
   DEV_NETWORK=kryonmu-dev
   FORWARD_PORTS=8085=proxy:8085 8090=openmu:8080
   ```

   Con eso, dentro del contenedor:

   ```sh
   curl http://proxy:8085/healthz
   curl http://openmu:8080
   # Usuario/clave: SERVICE_USER_POSTGRES / SERVICE_PASSWORD_POSTGRES del
   # recurso dev (pestaña Environment Variables de Coolify).
   psql -h postgres -U <SERVICE_USER_POSTGRES> -d openmu
   ```

   y el navegador abre `http://localhost:8085` (contexto seguro, con WebGPU)
   aunque el proxy viva en otra red.

4. **Redeploy** del recurso de Claude para reconstruir la imagen (trae .NET SDK
   y Chromium). No hace falta `docker.sock`: Claude no levanta el stack, solo lo
   consume.

El firewall de egreso permite las subredes de las redes Docker a las que está
unido el contenedor y los dominios de NuGet, así que `dotnet restore` funciona
sin abrir la salida a Internet.

> Si no usas esta red, borra el bloque `networks` del servicio y la sección
> `networks` del final de `docker-compose.coolify.yml`; si no, el deploy falla
> porque la red externa no existe.

## Variables de referencia

| Variable | Obligatoria | Para qué |
| --- | --- | --- |
| `REPO_URL` | Sí (o `REPOS`) | Repo que se clona en `/workspace`. |
| `REPOS` | Sí (o `REPO_URL`) | Varios repos en `/workspace/<nombre>`; formato `[nombre=]url[|rama]`. |
| `REPO_BRANCH` | No (`main`) | Rama inicial del clone (se aplica a `REPO_URL` y a `REPOS`). |
| `REPO_SUBMODULES` | No (`0`) | `1` clona también los submódulos (necesario para `mu-main`). |
| `GIT_AUTHOR_NAME` / `GIT_AUTHOR_EMAIL` | Recomendado | Identidad de los commits; sin esto `git commit` falla. |
| `CLAUDE_CODE_OAUTH_TOKEN` | Una de las dos | Token de larga duración de tu plan. |
| `ANTHROPIC_API_KEY` | Una de las dos | Facturación por API. |
| `GITHUB_TOKEN` / `GH_TOKEN` | No | Credential helper HTTPS para clone/push y `gh`. |
| `ENABLE_FIREWALL` | No (`1`) | `1` limita la salida a GitHub, npm y Anthropic. |
| `CLAUDE_IMAGE` | Solo Opción B | Imagen publicada. |
| `CLAUDE_CODE_VERSION` | No | Solo Opción A; versión de Claude a instalar en build. |
| `NODE_VERSION` | No (`22`) | Solo Opción A. |
| `DOTNET_SDK_CHANNEL` | No (`10.0`) | Canal del SDK de .NET a instalar. |
| `USER_UID` / `USER_GID` | No (`1000`) | Solo Opción A; normalmente no hace falta en Coolify. |
| `DEV_NETWORK` | No (`kryonmu-dev`) | Red Docker externa compartida con el stack de desarrollo. |
| `FORWARD_PORTS` | No | `puerto=host:puerto` para el navegador; p. ej. `8085=proxy:8085`. |
| `BROWSER_PATH` | No (`/usr/bin/chromium`) | Binario que usan los scripts E2E. |

Marca como **Locked** al menos: `CLAUDE_CODE_OAUTH_TOKEN`, `ANTHROPIC_API_KEY`,
`GITHUB_TOKEN` y `GH_TOKEN`.

## Autenticación de Claude

La opción más cómoda en Coolify es un token OAuth de larga duración. Genéralo
una vez en local, desde la carpeta donde clonaste este repo:

```powershell
# Si aún no lo tienes clonado:
git clone https://github.com/pedrogmz/claude-docker.git
cd claude-docker

# El comando de ejemplo usa el proyecto visual-studio-code
docker compose --env-file projects/visual-studio-code.env run --rm claude claude setup-token
```

Copia el token al recurso de Coolify. También puedes usar `/login` desde el
Terminal de Coolify: el estado queda en el volumen `claude-config` y sobrevive
a redeploys. Para CI o tareas programadas, usa siempre token.

## Persistencia, backups y borrado

Volúmenes por recurso:

- `workspace`: el repo clonado y todo el trabajo de Claude.
- `claude-config`: login, sesiones, ajustes.
- `npm-cache`: caché de npm.

Coolify los muestra en **Persistent Storage** (solo lectura para volúmenes
definidos en el compose). Un redeploy o restart **no** borra el trabajo.
Cuidado con **Danger Zone**: al borrar el recurso, no marques la eliminación de
volúmenes si quieres conservar el repo.

La forma normal de sacar cambios es hacer commit y push desde el contenedor.
Como backup puntual, por SSH al servidor:

```sh
docker volume ls | grep <nombre-del-recurso>
docker run --rm -v <volumen-workspace>:/data -v "$PWD":/backup alpine \
  tar czf /backup/workspace.tgz -C /data .
```

## Notas y problemas típicos

- **El firewall falla al arrancar**: el contenedor necesita `NET_ADMIN` y
  `NET_RAW`. Si Coolify no los conserva o el servidor tiene proxy/DNS
  restrictivo, pon `ENABLE_FIREWALL=0` (o usa el modo de compose raw).
- **No aparece la Terminal**: hace falta rol Owner/Admin en Coolify.
- **El TUI se ve raro en el terminal web**: usa SSH + `docker exec -it ... claude`.
- **No hay que publicar puertos**: si Coolify te ofrece dominios, ignóralo.
- **Claude Code se actualiza solo**: está desactivado (`DISABLE_AUTOUPDATER=1`).
  Actualiza cambiando `CLAUDE_CODE_VERSION` (Opción A) o publicando imagen
  (Opción B).
- **Varios proyectos a la vez**: cada uno es un recurso distinto. Si el
  servidor es pequeño, limita CPU/RAM por contenedor desde Coolify o añade
  `mem_limit`/`cpus` al servicio.
- **Tareas programadas**: Coolify puede ejecutar comandos dentro del contenedor
  (Scheduled Tasks). Por ejemplo `claude -p "revisa el estado del repo"` con el
  servicio `claude` como destino; la salida queda en los logs.
- **Seguridad**: el contenedor corre como usuario `claude`, pero tiene
  `NET_ADMIN` para el firewall. No montes `/var/run/docker.sock` salvo que
  Claude necesite levantar el stack del proyecto, y usa tokens con el mínimo
  permiso posible.
