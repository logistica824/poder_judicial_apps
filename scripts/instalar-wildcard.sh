#!/usr/bin/env bash
# Instala el certificado wildcard del PJ en /srv/pj/certs (corre en el server).
#   bash scripts/instalar-wildcard.sh <carpeta> [dominio]
#
# <carpeta> tiene los archivos tal como los entrega el PJ:
#   wildcard.pem   certificado *.justiciacordoba.gob.ar (puede traer o no la cadena)
#   wildcard.key   clave privada (sin contraseña)
#   ca_1.crt       CA intermedia o raíz (PEM o DER, el orden no importa)
#   ca_2.crt       la otra
#
# Arma los tres archivos que usa el stack:
#   cert.pem  hoja + intermedias, en orden (lo que Traefik le manda al navegador)
#   key.pem   la clave
#   ca.crt    intermedias + raíz (NODE_EXTRA_CA_CERTS de las webs Next)
# y antes de copiar verifica: la clave corresponde al certificado, la cadena
# valida hasta la raíz, el SAN cubre *.<dominio> y la fecha de vencimiento.
# Los archivos anteriores quedan en /srv/pj/certs/anterior-<fecha>/.
#
# Después: reiniciar el contenedor traefik y las webs que montan ca.crt (ver
# docs/RUNBOOK-MIGRACION.md, Fase 1).
set -euo pipefail

ORIGEN="${1:-}"; DOMINIO="${2:-justiciacordoba.gob.ar}"
DESTINO="${PJ_CERTS_DIR:-/srv/pj/certs}"
error() { printf '\033[1;31mERROR:\033[0m %s\n' "$*" >&2; exit 1; }
log()   { printf '\033[1;34m==>\033[0m %s\n' "$*" >&2; }
[[ -d "$ORIGEN" ]] || error "uso: $(basename "$0") <carpeta con wildcard.pem, wildcard.key, ca_1.crt, ca_2.crt> [dominio]"
command -v openssl >/dev/null || error "falta openssl"
for f in wildcard.pem wildcard.key ca_1.crt ca_2.crt; do
  [[ -f "$ORIGEN/$f" ]] || error "falta $ORIGEN/$f"
done

TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT
n=0
# Separa un archivo (PEM con uno o varios certificados, o DER) en un PEM por certificado.
separar() {
  local f="$1"
  if grep -q -- '-----BEGIN CERTIFICATE-----' "$f"; then
    awk -v dir="$TMP" -v base="$n" '
      /-----BEGIN CERTIFICATE-----/ { i++; out = sprintf("%s/c%03d-%02d.pem", dir, base, i) }
      out { print > out }
      /-----END CERTIFICATE-----/ { close(out); out = "" }' "$f"
  else
    openssl x509 -inform DER -in "$f" -out "$TMP/c$(printf %03d "$n")-01.pem" 2>/dev/null \
      || error "$f no es un certificado PEM ni DER"
  fi
  n=$((n + 1))
}
for f in wildcard.pem ca_1.crt ca_2.crt; do separar "$ORIGEN/$f"; done

# Clave: sin contraseña (Traefik no las abre) y normalizada a PEM.
grep -q ENCRYPTED "$ORIGEN/wildcard.key" && error "wildcard.key tiene contraseña: pedir al PJ la clave sin cifrar o quitarla con 'openssl pkey -in wildcard.key -out sin-pass.key'"
openssl pkey -in "$ORIGEN/wildcard.key" -out "$TMP/key.pem" 2>/dev/null \
  || openssl pkey -inform DER -in "$ORIGEN/wildcard.key" -out "$TMP/key.pem" 2>/dev/null \
  || error "wildcard.key no es una clave privada válida"
PUB_KEY="$(openssl pkey -in "$TMP/key.pem" -pubout | sha256sum)"

sujeto()  { openssl x509 -in "$1" -noout -subject -nameopt RFC2253 | sed 's/^subject=//'; }
emisor()  { openssl x509 -in "$1" -noout -issuer  -nameopt RFC2253 | sed 's/^issuer=//'; }
huella()  { openssl x509 -in "$1" -noout -fingerprint -sha256 | cut -d= -f2; }

# Hoja = el certificado de wildcard.pem cuya clave pública coincide con wildcard.key. El resto,
# sin duplicados, es el pool de CAs.
HOJA=; declare -A VISTO=(); POOL=()
for c in "$TMP"/c*.pem; do
  h="$(huella "$c")"; [[ -n "${VISTO[$h]:-}" ]] && continue; VISTO[$h]=1
  if [[ -z "$HOJA" && "$c" == "$TMP"/c000-* && "$(openssl x509 -in "$c" -noout -pubkey | sha256sum)" == "$PUB_KEY" ]]; then
    HOJA="$c"
  else
    POOL+=("$c")
  fi
done
[[ -n "$HOJA" ]] || error "la clave wildcard.key no corresponde a ningún certificado de wildcard.pem"

# Cadena: desde la hoja, buscar en el pool el emisor de cada eslabón.
INTERMEDIAS=(); RAIZ=; actual="$HOJA"
for _ in 1 2 3 4 5; do
  [[ "$(sujeto "$actual")" == "$(emisor "$actual")" ]] && break
  sig=
  for c in "${POOL[@]}"; do
    [[ "$(sujeto "$c")" == "$(emisor "$actual")" ]] && { sig="$c"; break; }
  done
  [[ -n "$sig" ]] || break
  if [[ "$(sujeto "$sig")" == "$(emisor "$sig")" ]]; then RAIZ="$sig"; break; fi
  INTERMEDIAS+=("$sig"); actual="$sig"
done
[[ -n "$RAIZ" ]] || error "no se encontró la CA raíz de '$(emisor "$actual")' en ca_1.crt / ca_2.crt"

cat "$HOJA" ${INTERMEDIAS[@]+"${INTERMEDIAS[@]}"} > "$TMP/cert.pem"
cat ${INTERMEDIAS[@]+"${INTERMEDIAS[@]}"} "$RAIZ" > "$TMP/ca.crt"

# Verificaciones
UNTRUSTED=()
if [[ ${#INTERMEDIAS[@]} -gt 0 ]]; then cat "${INTERMEDIAS[@]}" > "$TMP/intermedias.pem"; UNTRUSTED=(-untrusted "$TMP/intermedias.pem"); fi
openssl verify -CAfile "$RAIZ" "${UNTRUSTED[@]}" "$HOJA" >/dev/null \
  || error "la cadena no valida (openssl verify)"
SAN="$(openssl x509 -in "$HOJA" -noout -ext subjectAltName 2>/dev/null | tail -n +2 | tr -d ' ')"
grep -qiF "DNS:*.${DOMINIO}" <<<"$SAN" || error "el SAN no incluye *.${DOMINIO}: $SAN"
openssl x509 -in "$HOJA" -noout -checkend $((30 * 86400)) >/dev/null \
  || log "OJO: el certificado vence en menos de 30 días"

log "Hoja:        $(sujeto "$HOJA")"
log "SAN:         $SAN"
log "Vence:       $(openssl x509 -in "$HOJA" -noout -enddate | cut -d= -f2)"
for c in ${INTERMEDIAS[@]+"${INTERMEDIAS[@]}"}; do log "Intermedia:  $(sujeto "$c")"; done
log "Raíz:        $(sujeto "$RAIZ")"

# Instalar (con sudo si hace falta). cp sobre el archivo existente conserva el
# inode: los bind mounts de archivo de los contenedores ven el contenido nuevo.
SUDO=sudo; if [[ -d "$DESTINO" ]]; then [[ -w "$DESTINO" ]] && SUDO=; else [[ -w "$(dirname "$DESTINO")" ]] && SUDO=; fi
$SUDO mkdir -p "$DESTINO"
# Respaldo: sólo los que son archivos (si faltaba alguno, Docker pudo haber
# creado una carpeta vacía con su nombre al levantar un stack).
ANT="$DESTINO/anterior-$(date +%Y%m%d-%H%M%S)"; RESPALDO=
for f in cert.pem key.pem ca.crt; do
  if [[ -f "$DESTINO/$f" ]]; then $SUDO mkdir -p "$ANT"; $SUDO cp -p "$DESTINO/$f" "$ANT/"; RESPALDO=1; fi
done
[[ -n "$RESPALDO" ]] && log "Anteriores en $ANT"
ERAN_CARPETA=
for f in cert.pem key.pem ca.crt; do
  if [[ -d "$DESTINO/$f" ]]; then $SUDO rm -rf "${DESTINO:?}/$f"; ERAN_CARPETA+=" $f"; fi
  $SUDO cp "$TMP/$f" "$DESTINO/$f"
done
[[ -n "$ERAN_CARPETA" ]] && log "OJO:$ERAN_CARPETA era una carpeta vacía (la creó Docker). Los contenedores que lo montan hay que RECREARLOS (Update the stack / Recreate), no alcanza Restart"
$SUDO chmod 644 "$DESTINO/cert.pem" "$DESTINO/ca.crt"; $SUDO chmod 600 "$DESTINO/key.pem"
log "Instalado en $DESTINO: cert.pem ($((1 + ${#INTERMEDIAS[@]})) certificados), key.pem, ca.crt"
log "Siguiente: reiniciar el contenedor traefik (pj-proxy) y las webs de gestion y horas"