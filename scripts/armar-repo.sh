#!/usr/bin/env bash
# Arma la carpeta <app>/ con todo lo que su repo necesita para que Portainer
# construya el stack: el CONTENIDO de la carpeta va tal cual a la raíz del repo
# de la app (docker-compose.yml, Dockerfile, .dockerignore y deploy/).
#   scripts/armar-repo.sh <app>                  regenera <app>/ desde comun/
#   scripts/armar-repo.sh <app> <ruta-del-clon>  además la copia a un clon
#
# Lo compartido se edita en comun/ y se vuelve a correr esto: las copias dentro
# de <app>/ se pisan.
set -euo pipefail
RAIZ="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-}"; REPO="${2:-}"
[[ -n "$APP" && -f "$RAIZ/$APP/docker-compose.yml" && -d "$RAIZ/$APP/deploy" ]] || { echo "uso: $0 <app> [ruta-del-clon]" >&2; exit 1; }

copiar() { mkdir -p "$(dirname "$RAIZ/$APP/$2")"; cp "$RAIZ/$1" "$RAIZ/$APP/$2"; }
db() {
  for f in Dockerfile roles.sql jwt.sql webhooks.sql realtime.sql _supabase.sql; do
    copiar "comun/supabase/db/$f" "deploy/db/$f"
  done
}
envoy() {
  for f in Dockerfile envoy.yaml cds.yaml lds.template.yaml docker-entrypoint.sh; do
    copiar "comun/supabase/api/envoy/$f" "deploy/envoy/$f"
  done
}
next() { copiar comun/docker/next.Dockerfile Dockerfile; copiar comun/docker/dockerignore .dockerignore; }

case "$APP" in
  gestion-proyectos|horas-extra) next; db; envoy ;;
  bocas)                         next; db ;;
  inasistencias)                 db ;;
  oficinas-judiciales)           copiar comun/docker/dockerignore .dockerignore ;;
  *) echo "app desconocida: $APP" >&2; exit 1 ;;
esac

cat > "$RAIZ/$APP/deploy/LEEME.md" <<MD
# Despliegue (Portainer)

Archivos de despliegue de $APP, del repo de infraestructura de Procom. Los
cambios se hacen allá (\`scripts/armar-repo.sh $APP\`) y se vuelven a copiar.

- Van en la **raíz** del repo de la app: \`docker-compose.yml\`, \`deploy/\` y, si la
  carpeta los trae, \`Dockerfile\` y \`.dockerignore\`.
- Stack: *Add stack > Repository*, compose path \`docker-compose.yml\`.
  \`pj-<app>-test\` sigue la rama \`testing\` y \`pj-<app>-prod\` sigue \`main\`.
- \`deploy/portainer-test.env\`: variables de testing para pegar en *Environment
  variables > Advanced mode*. Claves falsas: sin datos reales y nunca en producción.
- \`deploy/env.example\`: plantilla de variables, sin claves.
MD

if [[ -n "$REPO" ]]; then
  [[ -e "$REPO/.git" ]] || { echo "$REPO no es un clon de git" >&2; exit 1; }
  # El PJ subió "dockerfile" en minúscula a oficinas. Se renombra con git antes
  # de copiar: en Windows el disco no distingue mayúsculas y quedaría el viejo.
  if [[ -f "$RAIZ/$APP/Dockerfile" ]] && git -C "$REPO" ls-files | grep -qx dockerfile; then
    git -C "$REPO" mv -f dockerfile Dockerfile
  fi
  # Sólo lo que lleva git: nunca el .env ni volumes/ locales.
  git -C "$RAIZ/$APP" ls-files -co --exclude-standard | while IFS= read -r f; do
    mkdir -p "$(dirname "$REPO/$f")"; cp "$RAIZ/$APP/$f" "$REPO/$f"; echo "  $f"
  done
  git -C "$REPO" status --short
fi
