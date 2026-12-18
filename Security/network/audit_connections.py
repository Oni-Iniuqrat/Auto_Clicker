#!/usr/bin/env python3
"""Capa 3 - Control de conexiones.

1) Auditoría estática (siempre):
   - Busca APIs de red en el código de la aplicación (PowerShell, C#, Python, shell).
   - Extrae dominios/URL y los clasifica: proveedores de IA, servicios externos u otros.
   - Política: el código de la APLICACIÓN (App/, Core-Py/autoclicker/) no debe usar
     ninguna API de red, y los dominios solo pueden aparecer como texto de referencia.
2) Auditoría en ejecución (Linux, opcional):  --runtime-pid PID [--seconds N]
   Observa los sockets TCP/UDP del proceso (vía /proc) y reporta conexiones remotas.
   (En Windows use Watch-Connections.ps1.)

Uso:
  python3 audit_connections.py <raiz-del-repo> [--json informe.json]
  python3 audit_connections.py <raiz> --runtime-pid 1234 --seconds 30
Salida: 0 = conforme, 1 = infracciones.
"""
import argparse
import json
import os
import re
import socket
import struct
import sys
import time

HERE = os.path.dirname(os.path.abspath(__file__))
APP_SCOPES = ["App", os.path.join("Core-Py", "autoclicker"), "AppDeb", "AppMac", os.path.join("AppAndroid", "app", "src", "main")]
CODE_EXT = {".ps1", ".psm1", ".cs", ".py", ".sh", ".bat", ".cmd", ".command", ".xaml", ".kt", ".java", ".xml"}

NET_APIS = {
    "PowerShell": [r"\bInvoke-WebRequest\b", r"\bInvoke-RestMethod\b", r"\biwr\b", r"\birm\b", r"Net\.WebClient",
                   r"\bStart-BitsTransfer\b", r"Net\.Sockets", r"Net\.Http", r"\bSend-MailMessage\b", r"\bTest-NetConnection\b"],
    "C#": [r"\bHttpClient\b", r"\bWebRequest\b", r"\bWebClient\b", r"\bTcpClient\b", r"\bUdpClient\b", r"System\.Net\.Sockets",
           r"\bSocket\s*\("],
    "Python": [r"^\s*import\s+(socket|urllib|http\.client|requests|httpx|aiohttp|ftplib|smtplib|websocket)",
               r"^\s*from\s+(socket|urllib|http|requests|httpx|aiohttp|ftplib|smtplib)\b"],
    "Kotlin/Java": [r"\bjava\.net\.", r"\bHttpURLConnection\b", r"\bokhttp3?\b", r"\bretrofit2?\b", r"\bjavax\.net\.",
                    r"android\.permission\.INTERNET", r"\bWebView\b"],
    "Shell": [r"\bcurl\s", r"\bwget\s", r"\bnc\s", r"\bssh\s", r"\bscp\s", r"\bInvoke-Expression\b.*http"],
}
URL_RX = re.compile(r"\b(?:https?|wss?|ftp)://([A-Za-z0-9.\-]+(?::\d+)?)[^\s\"'<>)]*")


def load_catalog():
    with open(os.path.join(HERE, "providers.json"), encoding="utf-8") as f:
        return json.load(f)


def classify(domain, cat):
    d = domain.lower()
    for name, pats in cat["ai_providers"].items():
        if any(p.lower() in d for p in pats):
            return "ia", name
    for name, pats in cat["external_services"].items():
        if any(p.lower() in d for p in pats):
            return "servicio", name
    return "otro", d


def static_audit(root):
    cat = load_catalog()
    allowed = set(cat["allowed_references"]["domains"])
    compiled = {lang: [re.compile(p, re.M) for p in pats] for lang, pats in NET_APIS.items()}
    report = {"violations": [], "references": [], "ai_providers": [], "scanned": 0}
    for scope in APP_SCOPES:
        base = os.path.join(root, scope)
        if not os.path.isdir(base):
            continue
        for dirpath, dirs, files in os.walk(base):
            dirs[:] = [d for d in dirs if d not in ("__pycache__", "tests", "dist", "build")]
            for name in files:
                ext = os.path.splitext(name)[1].lower()
                if ext not in CODE_EXT:
                    continue
                full = os.path.join(dirpath, name)
                rel = os.path.relpath(full, root)
                report["scanned"] += 1
                with open(full, encoding="utf-8", errors="ignore") as f:
                    text = f.read()
                is_build = name.startswith("build") or "packaging" in rel
                for lang, rxs in compiled.items():
                    for rx in rxs:
                        for m in rx.finditer(text):
                            line = text.count("\n", 0, m.start()) + 1
                            src_line = text.splitlines()[line - 1] if text else ""
                            if "network-audit: allow" in src_line:
                                continue
                            entry = {"file": rel, "line": line, "api": m.group(0).strip(), "lang": lang}
                            # Los scripts de empaquetado pueden usar herramientas del sistema, pero se informan.
                            (report["references"] if is_build else report["violations"]).append(entry)
                for m in URL_RX.finditer(text):
                    dom = m.group(1).split(":")[0]
                    kind, who = classify(dom, cat)
                    line = text.count("\n", 0, m.start()) + 1
                    entry = {"file": rel, "line": line, "url": m.group(0), "class": kind, "provider": who}
                    if kind == "ia":
                        report["ai_providers"].append(entry)
                        report["violations"].append(dict(entry, api="referencia a proveedor de IA"))
                    elif dom not in allowed and not any(dom.endswith("." + a) for a in allowed):
                        report["violations"].append(dict(entry, api="dominio no permitido"))
                    else:
                        report["references"].append(entry)
    return report


def _proc_sockets(pid):
    inodes = set()
    fd_dir = "/proc/%d/fd" % pid
    for fd in os.listdir(fd_dir):
        try:
            target = os.readlink(os.path.join(fd_dir, fd))
        except OSError:
            continue
        if target.startswith("socket:["):
            inodes.add(target[8:-1])
    return inodes


def _parse_addr(hexaddr, v6):
    ip, port = hexaddr.split(":")
    port = int(port, 16)
    if v6:
        raw = bytes.fromhex(ip)
        raw = b"".join(struct.pack("<I", struct.unpack(">I", raw[i:i + 4])[0]) for i in range(0, 16, 4))
        return socket.inet_ntop(socket.AF_INET6, raw), port
    return socket.inet_ntoa(struct.pack("<I", int(ip, 16))), port


def runtime_audit(pid, seconds):
    seen = {}
    t0 = time.time()
    while time.time() - t0 < seconds:
        if not os.path.exists("/proc/%d" % pid):
            break
        inodes = _proc_sockets(pid)
        for proto in ("tcp", "tcp6", "udp", "udp6"):
            path = "/proc/net/" + proto
            if not os.path.exists(path):
                continue
            with open(path) as f:
                next(f)
                for line in f:
                    parts = line.split()
                    if parts[9] not in inodes:
                        continue
                    rip, rport = _parse_addr(parts[2], proto.endswith("6"))
                    if rport == 0:
                        continue
                    seen["%s %s:%d" % (proto, rip, rport)] = True
        time.sleep(0.5)
    return sorted(seen)


def main(argv=None):
    ap = argparse.ArgumentParser(description="Auditoría de conexiones (Capa 3)")
    ap.add_argument("root")
    ap.add_argument("--json")
    ap.add_argument("--runtime-pid", type=int)
    ap.add_argument("--seconds", type=int, default=20)
    a = ap.parse_args(argv)
    rep = static_audit(a.root)
    if a.runtime_pid:
        if not sys.platform.startswith("linux"):
            print("La auditoría en ejecución con /proc solo está disponible en Linux.")
        else:
            rep["runtime"] = runtime_audit(a.runtime_pid, a.seconds)
            rep["violations"] += [{"file": "-", "line": 0, "api": "conexión en ejecución: " + c} for c in rep["runtime"]]
    if a.json:
        with open(a.json, "w", encoding="utf-8") as f:
            json.dump(rep, f, indent=2, ensure_ascii=False)
    print("Conexiones: %d archivos de código analizados." % rep["scanned"])
    print("  Proveedores de IA detectados: %d" % len(rep["ai_providers"]))
    print("  Referencias permitidas (texto/documentación o empaquetado): %d" % len(rep["references"]))
    if "runtime" in rep:
        print("  Conexiones observadas en ejecución: %d" % len(rep["runtime"]))
    if rep["violations"]:
        print("  INFRACCIONES: %d" % len(rep["violations"]))
        for v in rep["violations"]:
            print("    %s:%s  %s %s" % (v["file"], v["line"], v.get("api", ""), v.get("url", "")))
        return 1
    print("  Conforme: la aplicación no usa APIs de red ni contacta servicios externos.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
