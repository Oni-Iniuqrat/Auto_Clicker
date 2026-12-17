# Política de seguridad

## Versiones con soporte

| Versión | Soporte |
|---|---|
| 3.0.x | ✅ |
| < 3.0 (scripts de consola) | ❌ — actualice a 3.0 |

## Garantías de diseño

- **Sin red**: el código de las aplicaciones no contiene APIs de red ni contacta proveedores de IA o servicios externos.
  Se verifica en cada cambio con `Security/network/audit_connections.py` (CI).
- **Sin persistencia ni ejecución oculta**: no crea servicios, tareas programadas, entradas de inicio ni LaunchAgents.
- **Datos aislados**: todo se guarda en la carpeta de la aplicación (portable) o en una única carpeta del usuario con
  permisos restrictivos (POSIX 0700/0600).
- **Integridad**: los paquetes incluyen `integrity.sha256`, que la aplicación verifica al iniciar; `SHA256SUMS` acompaña
  a cada publicación.
- **Distribución limpia**: los paquetes se construyen por lista blanca y se bloquean si contienen credenciales,
  registros, perfiles personales o archivos internos.

## Verificar una descarga

```bash
sha256sum -c SHA256SUMS                         # Linux
shasum -a 256 -c SHA256SUMS                     # macOS
Get-FileHash .\AutoClicker-Secure-Portable-3.0.0-Windows.zip -Algorithm SHA256   # Windows
```

Después, dentro de la aplicación: *Configuración → Verificar integridad* (o `verify` en la CLI).

## Informar de una vulnerabilidad

No abra un *issue* público. Use **GitHub → Security → Report a vulnerability** (avisos privados) en este repositorio,
indicando versión, sistema operativo, pasos para reproducir e impacto. Se acusará recibo en un plazo razonable y se
coordinará la publicación de la corrección.

## Fuera de alcance

- Uso de la herramienta para infringir condiciones de servicio de terceros.
- Limitaciones impuestas por el sistema operativo (UAC/escritorio seguro, Accesibilidad en macOS, modelo de Wayland).
