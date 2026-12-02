# Despliegue (Portainer)

Archivos de despliegue de oficinas-judiciales, del repo de infraestructura de Procom. Los
cambios se hacen allá (`scripts/armar-repo.sh oficinas-judiciales`) y se vuelven a copiar.

- Van en la **raíz** del repo de la app: `docker-compose.yml`, `deploy/` y, si la
  carpeta los trae, `Dockerfile` y `.dockerignore`.
- Stack: *Add stack > Repository*, compose path `docker-compose.yml`.
  `pj-<app>-test` sigue la rama `testing` y `pj-<app>-prod` sigue `main`.
- `deploy/portainer-test.env`: variables de testing para pegar en *Environment
  variables > Advanced mode*. Claves falsas: sin datos reales y nunca en producción.
- `deploy/env.example`: plantilla de variables, sin claves.
