# Contribuir

1. Cree una rama a partir de `main`.
2. Mantenga la paridad entre versiones: un cambio de comportamiento en `App/` debe reflejarse en `Core-Py/` (y al revés),
   y el formato de perfiles solo cambia junto con `shared/profile.schema.json` y su `SchemaVersion`.
3. Restricciones técnicas:
   - `App/`: compatible con **Windows PowerShell 5.1**; `Engine.cs` en **C# 5** (sin `$""`, `?.`, `=>` en miembros, `nameof`).
     Archivos `.ps1` con caracteres no ASCII en **UTF-8 con BOM**; `.bat` con fin de línea **CRLF**.
   - `Core-Py/`: **Python 3.8+**, solo biblioteca estándar.
   - Ninguna API de red, persistencia ni ejecución oculta en el código de las aplicaciones.
4. Ejecute antes de enviar:
   ```bash
   python3 -m unittest discover -s Core-Py/tests
   pwsh -File App/tests/Run-Tests.ps1         # o powershell.exe en Windows
   python3 Security/run_all.py
   ```
5. Describa en el *pull request* qué probó y en qué sistema operativo. No afirme pruebas que no ejecutó.

Al contribuir acepta que su aporte se publique bajo la [licencia MIT](LICENSE).
