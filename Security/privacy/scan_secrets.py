#!/usr/bin/env python3
"""Capa 2 - Privacidad: detección de credenciales y archivos secretos.

Busca en una carpeta (repositorio o paquete a distribuir):
  - Archivos que nunca deben publicarse (.env, claves privadas, .pfx, etc.).
  - Patrones de credenciales: claves de proveedores de IA, tokens de GitHub,
    AWS, Google, Slack, claves privadas PEM, contraseñas en texto plano.
  - Variables de entorno sensibles volcadas en archivos.
No imprime el secreto completo: solo los 4 primeros caracteres.

Uso:
  python3 scan_secrets.py <carpeta> [--json informe.json] [--allow ruta/archivo ...]
Código de salida: 0 = limpio, 1 = hallazgos.

Para marcar una línea como falso positivo justificado añada el comentario
  secrets-scan: ignore
en la misma línea.
"""
import argparse
import fnmatch
import json
import os
import re
import sys

# Archivos que jamás deben distribuirse (Capa 2 y Capa 5)
FORBIDDEN_FILES = [
    ".env", ".env.*", "*.pem", "*.key", "*.p12", "*.pfx", "*.jks", "*.keystore", "id_rsa", "id_dsa", "id_ecdsa",
    "id_ed25519", "*.ovpn", "credentials.json", "client_secret*.json", "service-account*.json", ".npmrc", ".pypirc",
    ".netrc", "*.kdbx", "secrets.*", "*.sqlite-journal",
]
ALLOWED_FORBIDDEN = {".env.example", "secrets.example.json"}

# Los patrones se construyen por partes para que este archivo no se detecte a sí mismo.
_P = [
    ("Clave Anthropic", "sk-" + r"ant-[A-Za-z0-9_\-]{20,}"),
    ("Clave OpenAI", r"\bsk-" + r"(?:proj-|svcacct-)?[A-Za-z0-9_\-]{32,}"),
    ("Clave Google/Gemini", r"\bAI" + r"za[0-9A-Za-z_\-]{35}\b"),
    ("Token GitHub", r"\bgh[pousr]_" + r"[A-Za-z0-9]{36,}\b"),
    ("Token GitHub (fine-grained)", r"\bgithub_" + r"pat_[A-Za-z0-9_]{60,}\b"),
    ("Clave AWS", r"\b(?:AKIA|ASIA)" + r"[0-9A-Z]{16}\b"),
    ("Token Slack", r"\bxox" + r"[baprs]-[A-Za-z0-9\-]{10,}"),
    ("Token Hugging Face", r"\bhf_" + r"[A-Za-z0-9]{34,}\b"),
    ("Clave Groq", r"\bgsk_" + r"[A-Za-z0-9]{40,}\b"),
    ("Clave xAI", r"\bxai-" + r"[A-Za-z0-9]{40,}\b"),
    ("Clave privada PEM", "-----BEGIN " + r"(?:RSA |EC |DSA |OPENSSH |PGP )?PRIVATE KEY"),
    ("JWT", r"\beyJ[A-Za-z0-9_\-]{10,}\.eyJ" + r"[A-Za-z0-9_\-]{10,}\.[A-Za-z0-9_\-]{10,}"),
    ("Contraseña en texto", r"(?i)\b(pass(word)?|pwd|contrase(n|ñ)a|secret|api[_-]?key|token)\b\s*[:=]\s*['\"][^'\"\s]{8,}['\"]"),
    ("URL con credenciales", r"[a-z][a-z0-9+\-.]*://[^/\s:@]{3,}:[^/\s:@]{6,}@[^/\s]+"),
]
PATTERNS = [(n, re.compile(p)) for n, p in _P]

SKIP_DIRS = {".git", "node_modules", "__pycache__", ".venv", "venv", ".mypy_cache"}
BINARY_EXT = {".png", ".jpg", ".jpeg", ".gif", ".ico", ".icns", ".zip", ".gz", ".deb", ".rar", ".exe", ".dll", ".pdf",
              ".docx", ".xlsx", ".woff", ".woff2", ".ttf", ".pyc", ".so", ".dylib"}
IGNORE_MARK = "secrets-scan: ignore"


def mask(s):
    return s[:4] + "…" + "*" * 6


def scan(folder, allow=()):
    findings = []
    allow = set(os.path.normpath(a) for a in allow)
    for root, dirs, files in os.walk(folder):
        dirs[:] = [d for d in dirs if d not in SKIP_DIRS]
        for name in files:
            full = os.path.join(root, name)
            rel = os.path.relpath(full, folder)
            if os.path.normpath(rel) in allow:
                continue
            if name not in ALLOWED_FORBIDDEN and any(fnmatch.fnmatch(name, p) for p in FORBIDDEN_FILES):
                findings.append({"file": rel, "line": 0, "type": "Archivo prohibido", "match": name})
                continue
            if os.path.splitext(name)[1].lower() in BINARY_EXT or os.path.getsize(full) > 5 * 1024 * 1024:
                continue
            try:
                with open(full, "r", encoding="utf-8", errors="ignore") as f:
                    for i, line in enumerate(f, 1):
                        if IGNORE_MARK in line:
                            continue
                        for label, rx in PATTERNS:
                            m = rx.search(line)
                            if m:
                                findings.append({"file": rel, "line": i, "type": label, "match": mask(m.group(0))})
            except OSError as exc:
                findings.append({"file": rel, "line": 0, "type": "No legible", "match": str(exc)})
    return findings


def main(argv=None):
    ap = argparse.ArgumentParser(description="Escáner de credenciales (Capa 2)")
    ap.add_argument("folder")
    ap.add_argument("--json")
    ap.add_argument("--allow", nargs="*", default=[])
    a = ap.parse_args(argv)
    f = scan(a.folder, a.allow)
    if a.json:
        with open(a.json, "w", encoding="utf-8") as fh:
            json.dump({"folder": os.path.abspath(a.folder), "findings": f}, fh, indent=2, ensure_ascii=False)
    if not f:
        print("Privacidad: sin credenciales ni archivos secretos en %s" % a.folder)
        return 0
    print("Privacidad: %d hallazgo(s):" % len(f))
    for x in f:
        print("  %s:%s  %s  %s" % (x["file"], x["line"], x["type"], x["match"]))
    return 1


if __name__ == "__main__":
    sys.exit(main())
