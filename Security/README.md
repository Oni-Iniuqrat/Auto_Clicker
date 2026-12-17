# Security — capa de seguridad para pruebas y validación

Esta carpeta es **independiente de las aplicaciones**: verifica App, AppDeb y AppMac desde fuera, en local o en CI.
Ninguna herramienta de aquí se incluye en los paquetes para el usuario final.

| Capa | Objetivo | Herramientas | Qué se comprueba |
|---|---|---|---|
| **0 · Versatilidad** | Misma experiencia en cada sistema | `App/`, `AppDeb/`, `AppMac/`, `Core-Py/` | GUI + CLI completas, perfiles comunes (`shared/profile.schema.json`) |
| **1 · Integridad** | Que lo que se ejecuta es lo que se publicó | `integrity/manifest.py`, `New-Manifest.ps1`, `Test-Manifest.ps1`, `Sign-Windows.ps1`, `sign-macos.sh`, `sign-linux.sh` | Manifiesto SHA-256 por paquete (la app lo verifica al iniciar), `SHA256SUMS` de los artefactos, firma Authenticode / codesign / GPG |
| **2 · Privacidad** | Credenciales aisladas, nada secreto publicado | `privacy/scan_secrets.py`, `.gitignore` | Claves de proveedores de IA, tokens (GitHub, AWS, Google, Slack, HF…), claves privadas, contraseñas en texto, `.env`, `.pfx`, `.pem`; registros sin datos privados |
| **3 · Conexiones** | Saber con quién habla la app (respuesta esperada: con nadie) | `network/audit_connections.py`, `network/providers.json`, `network/Watch-Connections.ps1` | APIs de red en PowerShell/C#/Python/shell, dominios y **proveedores de IA** (OpenAI, Anthropic, Gemini, Bedrock, Mistral, …); sockets abiertos en ejecución |
| **4 · Aislamiento** | Directorios separados, permisos mínimos, proyectos independientes | `isolation/check_isolation.py`, `isolation/Test-Isolation.ps1` | Escrituras solo en su carpeta, permisos 0700/0600, sin inicio automático/servicios/tareas, App y Core-Py sin dependencias cruzadas |
| **5 · Distribución** | Paquetes finales sin credenciales ni archivos internos | `distribution/build_release.py`, `distribution/Build-WindowsRelease.ps1` | Lista blanca de archivos, bloqueo si aparecen pruebas, registros, perfiles personales, `config.json`, `.git` o secretos; manifiesto + `SHA256SUMS` + `release-report.md` |

## Uso rápido

```bash
# Todo (Linux/macOS): privacidad, conexiones, aislamiento; con --build también distribución + integridad
python3 Security/run_all.py --build
# Informe: Security/reports/security-report.md
```

```powershell
# Windows: firma, conexiones en ejecución, aislamiento (y run_all.py si hay Python)
powershell -ExecutionPolicy Bypass -File Security\run_all.ps1
# Paquete Windows sin Python:
powershell -ExecutionPolicy Bypass -File Security\distribution\Build-WindowsRelease.ps1
```

Controles individuales:

```bash
python3 Security/privacy/scan_secrets.py .                    # Capa 2
python3 Security/network/audit_connections.py .               # Capa 3 (estática)
python3 Security/network/audit_connections.py . --runtime-pid <PID> --seconds 30   # Capa 3 (Linux, en ejecución)
python3 Security/isolation/check_isolation.py .               # Capa 4
python3 Security/distribution/build_release.py                # Capa 5 → dist/
python3 Security/integrity/manifest.py verify dist/staging/<paquete>               # Capa 1
```

## Firma digital (Capa 1)

| Sistema | Comando | Notas |
|---|---|---|
| Windows | `Security\integrity\Sign-Windows.ps1 -AppPath <carpeta> -Thumbprint <huella>` | Firma `AutoClicker.ps1` y `Modules\*.ps1` (SHA-256). `-CreateTestCertificate` crea un certificado autofirmado **solo para pruebas**. Regenere el manifiesto después de firmar. |
| macOS | `Security/integrity/sign-macos.sh "AutoClicker Secure.app" "Developer ID Application: …"` | `-` para firma ad-hoc local. Notarización opcional con `notarytool`. |
| Linux | `Security/integrity/sign-linux.sh dist <clave-gpg>` | Genera `SHA256SUMS` y `SHA256SUMS.asc`. |

El sellado de tiempo de la firma (opcional) es la **única** operación del proyecto que contacta un servidor externo, y
solo la ejecuta quien firma, nunca la aplicación.

## Falsos positivos

- Escáner de credenciales: añada `secrets-scan: ignore` en la línea justificada.
- Auditoría de conexiones: `network-audit: allow` en la línea; los dominios que solo aparecen como texto se declaran en
  `providers.json → allowed_references`.
