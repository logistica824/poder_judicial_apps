# Guía: certificado wildcard y dashboard de Traefik (stack `pj-proxy`)

Qué se logra: todas las apps (producción y `-test`) se sirven con el certificado
wildcard `*.justiciacordoba.gob.ar` del PJ, y el proxy queda accesible en
`https://traefik.justiciacordoba.gob.ar/dashboard/` (sólo desde la red de
administración y con usuario y contraseña).

Tiempo: unos 15 minutos. Corte: unos segundos mientras se recrea Traefik.

## Antes de empezar

| Qué | Dónde se consigue |
|---|---|
| `wildcard.pem`, `wildcard.key`, `ca_1.crt`, `ca_2.crt` | Los entrega el PJ |
| SSH al servidor con un usuario con `sudo` | — |
| Acceso a Portainer como administrador | — |
| Registro DNS `traefik.justiciacordoba.gob.ar` → IP del servidor | Pedirlo a quien administra el DNS interno del PJ (puede hacerse en paralelo) |
| Los cambios del proxy ya subidos al repo del PJ del que Portainer arma `pj-proxy` (rama `main`) | Paquete `pj-proxy-wildcard.zip` de Procom: ver su `LEEME-CAMBIOS.md` |

## Paso 1 — Copiar archivos al servidor

Copiar con WinSCP, `scp` o similar:

| Archivo | Destino en el servidor |
|---|---|
| `wildcard.pem`, `wildcard.key`, `ca_1.crt`, `ca_2.crt` | `~/wildcard/` (carpeta nueva en el home del usuario) |
| `scripts/instalar-wildcard.sh` (del repo Procom) | `/srv/pj/procom-migracion-pj/scripts/instalar-wildcard.sh` |

No se reemplaza ningún archivo existente: los dos destinos son nuevos.

## Paso 2 — Instalar el certificado

Por SSH:

```bash
cd /srv/pj/procom-migracion-pj
bash scripts/instalar-wildcard.sh ~/wildcard
```

Tiene que terminar mostrando el certificado (`*.justiciacordoba.gob.ar`), la
intermedia, la raíz y la línea `Instalado en /srv/pj/certs`. Si muestra `ERROR`,
**no seguir**: copiar el mensaje y enviarlo a Procom (no se tocó nada).

El script deja en `/srv/pj/certs` los archivos `cert.pem`, `key.pem` y `ca.crt`, y
guarda los anteriores en `/srv/pj/certs/anterior-<fecha>/`.

Después, borrar la copia de la clave:

```bash
rm -rf ~/wildcard
```

## Paso 3 — Crear el usuario del dashboard

```bash
printf 'admin:%s\n' "$(openssl passwd -apr1)" | sudo tee /srv/pj/certs/dashboard.htpasswd >/dev/null
sudo chmod 600 /srv/pj/certs/dashboard.htpasswd
```

Pide la contraseña dos veces. Guardarla en el gestor de contraseñas del PJ
(usuario `admin`).

## Paso 4 — Actualizar el stack `pj-proxy` en Portainer

1. Portainer → **Stacks** → `pj-proxy`.
2. En **Environment variables** → **Add an environment variable**:
   - name: `TRAEFIK_HOST`
   - value: `traefik.justiciacordoba.gob.ar`

   `ADMIN_CIDR` queda como está.
3. Botón **Pull and redeploy** → confirmar. Tarda alrededor de 1 minuto (reconstruye la imagen).

Si aparece `falta TRAEFIK_HOST`, la variable del punto 2 no quedó guardada.

## Paso 5 — Reiniciar las webs que usan la CA

Portainer → **Containers** → marcar los contenedores `web` de los stacks de
gestion y horas que estén levantados (por ejemplo `pj-gestion-test-web-1`,
`pj-horas-test-web-1`) → **Restart**.

## Paso 6 — Comprobar

Por SSH:

```bash
# El stack: traefik "healthy" y sin errores
docker ps --filter label=com.docker.compose.project=pj-proxy --format 'table {{.Names}}\t{{.Status}}'
docker logs pj-proxy-traefik-1 2>&1 | grep -iE 'level=(error|warn)' | tail

# El certificado que entrega Traefik es el wildcard y la cadena está completa
echo | openssl s_client -connect 127.0.0.1:443 -servername gestion-test.justiciacordoba.gob.ar \
  -CAfile /srv/pj/certs/ca.crt 2>/dev/null | grep -E 'subject=|issuer=|Verify return code'
```

Resultado esperado: `subject=... *.justiciacordoba.gob.ar` y `Verify return code: 0 (ok)`.

Desde un navegador de una PC de la red de administración:

- `https://gestion-test.justiciacordoba.gob.ar` → abre la app con candado y sin advertencias.
- `https://traefik.justiciacordoba.gob.ar/dashboard/` → pide usuario y contraseña → muestra el dashboard.
  - Si da **403**: la PC no está en el rango `ADMIN_CIDR` del stack.
  - Si no resuelve el nombre: falta el registro DNS.

## Si algo sale mal (volver atrás)

```bash
ls /srv/pj/certs/                                   # buscar la carpeta anterior-<fecha>
sudo cp /srv/pj/certs/anterior-<fecha>/* /srv/pj/certs/
```

Luego en Portainer → **Containers** → `pj-proxy-traefik-1` → **Restart**.
