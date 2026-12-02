# Certificados (no se versionan)

En el servidor van en **`/srv/pj/certs/`** (ruta absoluta: Portainer CE no monta
carpetas relativas del repo). El PJ entrega el wildcard **`*.justiciacordoba.gob.ar`**
en cuatro archivos:

| Entregado por el PJ | Contenido |
|---|---|
| `wildcard.pem` | Certificado `*.justiciacordoba.gob.ar` (con o sin la cadena) |
| `wildcard.key` | Clave privada (sin contraseña) |
| `ca_1.crt`, `ca_2.crt` | CA intermedia y CA raíz (PEM o DER, en cualquier orden) |

`scripts/instalar-wildcard.sh <carpeta>` arma con ellos los archivos que usa el stack,
después de verificar que la clave corresponde, que la cadena valida y que el SAN cubre
`*.justiciacordoba.gob.ar`:

| Archivo en `/srv/pj/certs` | Contenido | Lo usa |
|---|---|---|
| `cert.pem` | Hoja + intermedias, en orden | Traefik (sin la intermedia, navegadores y Node fallan con "unable to verify") |
| `key.pem` | Clave privada (600) | Traefik |
| `ca.crt` | Intermedias + raíz | webs de gestion-proyectos y horas-extra (`NODE_EXTRA_CA_CERTS`) |
| `dashboard.htpasswd` | Usuarios del dashboard de Traefik (600) | Traefik (`proxy/dinamica/dashboard.yml`) |

El wildcard cubre un solo nivel: `gestion-test.justiciacordoba.gob.ar` sí,
`api.gestion.justiciacordoba.gob.ar` no. Por eso los hostnames usan guiones.

`ca.crt`: si falta cuando se despliega un stack, Docker crea en su lugar una
**carpeta** vacía `ca.crt` (el script la reemplaza).

Esta carpeta del repo (`proxy/certs/`) queda sólo para trabajo local
(`ca-build.crt` = CA de la inspección TLS de la red de Procom).
