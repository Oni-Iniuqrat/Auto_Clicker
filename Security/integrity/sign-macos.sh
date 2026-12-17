#!/usr/bin/env bash
# =============================================================================
# Capa 1 - Firma de código en macOS para "AutoClicker Secure.app"
#
# Uso:
#   ./sign-macos.sh "<ruta>/AutoClicker Secure.app" "Developer ID Application: Nombre (TEAMID)"
#   ./sign-macos.sh "<ruta>/AutoClicker Secure.app" -          # firma ad-hoc (solo pruebas locales)
#
# Notarización (opcional, requiere cuenta de desarrollador y contacta a Apple):
#   ditto -c -k --keepParent "AutoClicker Secure.app" app.zip
#   xcrun notarytool submit app.zip --keychain-profile "perfil" --wait
#   xcrun stapler staple "AutoClicker Secure.app"
# =============================================================================
set -euo pipefail
APP="${1:?Ruta de la .app}"
IDENTITY="${2:--}"
command -v codesign >/dev/null || { echo "codesign no disponible (solo macOS)"; exit 2; }
[ -d "$APP" ] || { echo "No existe: $APP"; exit 2; }

# El manifiesto debe generarse ANTES de firmar (la firma no altera Resources).
codesign --force --deep --options runtime --timestamp=none --sign "$IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
spctl --assess --type execute --verbose "$APP" || echo "Aviso: Gatekeeper no aprueba la app (normal con firma ad-hoc o sin notarizar)."
echo "Firma completada: $APP"
