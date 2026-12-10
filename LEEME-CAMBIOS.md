# Cambios: dashboard sin restricción de IP, sin socket-proxy

1. Descomprimir en la raíz del repo del PJ (`logistica824/poder_judicial_apps`),
   aceptar "reemplazar", commit y push a `main`. No subir este archivo.
2. Confirmar que exista `/srv/pj/certs/dashboard.htpasswd` en el servidor.
3. Portainer > Stacks > `proxy_traefik` > **Pull and redeploy**. Si aparece la opción
   de quitar servicios que ya no están (*Prune*), activarla; si no, borrar a mano el
   contenedor `proxy_traefik-socket-proxy-1`.

| Archivo | Qué cambia |
|---|---|
| `proxy/docker-compose.yml` | Sin `socket-proxy` (Traefik lee `/var/run/docker.sock`). Se quitan el puerto 8080 y los labels `traefik-dashboard`, que abrían el dashboard sin contraseña y desviaban `/api` de las apps |
| `proxy/traefik.yml` | Traefik lee los contenedores por el socket de Docker |
| `proxy/dinamica/dashboard.yml` | Dashboard desde cualquier IP, con usuario y contraseña |
| `proxy/LEEME.md`, `docs/*` | Documentación |
