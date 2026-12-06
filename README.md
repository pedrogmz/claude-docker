# Claude Code en Docker

Una instancia de Claude Code por proyecto, aislada del host. El repositorio del
proyecto se clona dentro de un volumen propio y Claude trabaja ahí; para sacar
los cambios se hace commit y push desde el contenedor.

Para desplegarlo en un servidor con **Coolify**, ver [COOLIFY.md](COOLIFY.md).

## Estructura

```
claude-docker/
├─ docker-compose.yml            # uso local (una instancia por proyecto)
├─ docker-compose.coolify.yml    # Coolify: build desde Git
├─ compose.coolify-image.yml     # Coolify: imagen ya publicada
├─ Dockerfile                    # node 22 + Claude Code + git/gh/iptables
├─ entrypoint.sh                 # clona el repo y prepara git
├─ init-firewall.sh              # firewall de egreso (opcional)
├─ COOLIFY.md                    # guia de despliegue en Coolify
├─ projects/
│  └─ visual-studio-code.env     # ejemplo de configuracion de un proyecto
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
necesites.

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
# Sesión persistente (contenedor ya levantado)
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

- `entrypoint.sh` clona `REPO_URL` en `/workspace` solo si el volumen está vacío.
- `GIT_AUTHOR_NAME` / `GIT_AUTHOR_EMAIL` configuran la identidad de los commits.
- `GITHUB_TOKEN` se usa como credential helper HTTPS y por `gh`, sin escribirlo
  a disco. Para repos privados por SSH, descomenta el volumen de `${SSH_DIR}` en
  `docker-compose.yml` y define `SSH_DIR` en el env con una ruta absoluta.
- El env de ejemplo apunta a `microsoft/vscode`, que es público: el clone
  inicial funciona sin token; el token solo hace falta para push/PRs con `gh`.

Flujo típico: Claude trabaja en `/workspace`, hace commit en una rama y push.
Luego haces `git pull` en tu copia del host (o abres un PR).

## Trabajar sobre el checkout del host

Si prefieres que Claude edite directamente tu carpeta (por ejemplo para usar el
IDE del host), descomenta en `docker-compose.yml`:

```yaml
- ${HOST_WORKSPACE}:/workspace
```

y define en el env una ruta absoluta a tu checkout, por ejemplo
`HOST_WORKSPACE=C:/ruta/a/tu/proyecto`. En ese modo `REPO_URL` puede quedarse
vacío. Ojo: en Windows el bind mount es más lento y los permisos se mapean de
forma distinta.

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
