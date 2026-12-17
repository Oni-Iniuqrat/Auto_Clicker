#!/usr/bin/env bash
# =============================================================================
# Capa 1 - Firma de artefactos Linux con GnuPG
#
# Genera SHA256SUMS de los artefactos y su firma separada SHA256SUMS.asc.
# Uso:
#   ./sign-linux.sh <carpeta-dist> [ID-de-clave-GPG]
# Verificación por el usuario:
#   gpg --verify SHA256SUMS.asc SHA256SUMS && sha256sum -c SHA256SUMS
# =============================================================================
set -euo pipefail
DIST="${1:?Carpeta con los artefactos (dist)}"
KEY="${2:-}"
cd "$DIST"
shopt -s nullglob
files=( *.deb *.tar.gz *.zip )
[ ${#files[@]} -gt 0 ] || { echo "No hay artefactos en $DIST"; exit 2; }
sha256sum "${files[@]}" > SHA256SUMS
echo "SHA256SUMS:"; cat SHA256SUMS
if command -v gpg >/dev/null; then
  if [ -n "$KEY" ]; then gpg --yes --armor --local-user "$KEY" --detach-sign SHA256SUMS
  else gpg --yes --armor --detach-sign SHA256SUMS; fi
  echo "Firma: $DIST/SHA256SUMS.asc"
else
  echo "Aviso: gpg no está instalado; solo se generó SHA256SUMS."
fi
