# Entorno del contenedor

Este contenedor ya trae las herramientas para compilar, probar y abrir
proyectos web. No instales toolchains: usa las que hay.

## Herramientas

- Node.js 22 (`node`, `npm`).
- .NET SDK (`dotnet`; version `DOTNET_SDK_CHANNEL`, 10.0 por defecto).
  Comprueba con `dotnet --info`.
- Chromium headless en `/usr/bin/chromium`, con SwiftShader: WebGPU funciona
  sin GPU. `BROWSER_PATH` apunta ahi.
- PostgreSQL client (`psql`), `socat`, `git`, `gh`, `jq`, `ripgrep`, `curl`.
- Claude Code con auto-update desactivado.

## Compilar y probar

- .NET: `dotnet build <solucion>` una vez y luego
  `dotnet test <proyecto> --no-build`. Vuelve a compilar si cambiaste codigo.
- Node: `npm ci` (o `npm install`) y `npm test`.
- Cada repo documenta sus comandos en `README.md` y/o `AGENTS.md`; leelos antes
  de inventar un comando.

## Navegador y WebGPU

WebGPU solo existe en contextos seguros (`https://` o `localhost`). Si el
servicio web vive en otra red Docker, `FORWARD_PORTS` lo publica en loopback:

```dotenv
FORWARD_PORTS="8085=proxy:8085 8090=openmu:8080"
```

Asi el navegador abre `http://localhost:8085` y conserva WebGPU. Los scripts
E2E suelen usar Chromium por CDP en el puerto 9222; ejecutalos de uno en uno.

Para pintar en un canvas WebGPU, lanza Chromium con estos flags:

```sh
--enable-unsafe-webgpu --use-angle=swiftshader --enable-unsafe-swiftshader \
--enable-features=Vulkan --use-vulkan=swiftshader
```

Sin los dos ultimos, `requestAdapter()` funciona, pero el primer frame
presentado falla (`Could not find SharedImageBackingFactory`) y la pagina
pierde todos sus dispositivos WebGPU.

## Red y firewall

- El contenedor puede estar unido a redes Docker compartidas; los servicios se
  resuelven por nombre: `curl http://<servicio>:<puerto>`.
- La salida a Internet esta limitada a GitHub, npm, Anthropic y NuGet. Si
  necesitas otro dominio, pidelo en vez de desactivar el firewall.
- No hay `/var/run/docker.sock`: no puedes levantar contenedores desde aqui.
