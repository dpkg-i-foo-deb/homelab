#!/usr/bin/env python3
"""Agent-internal parser printing CPU, RAM, CPU allowance, IP, and tmpfs mounts
for every incus_instance in infra/environments/ (zero secrets, no external deps).

Usage:
  ./scripts/audit_tofu_limits.py
"""

import pathlib
import re
import sys

ROOT = pathlib.Path("infra/environments")
SITES = [
    ("cube-server", ROOT / "cube-server" / "system-containers"),
    ("vps-hetzner", ROOT / "vps-hetzner" / "default" / "system-containers"),
]


def parse_instances(path: pathlib.Path) -> list[dict]:
    text = path.read_text(encoding="utf-8")
    instances = []
    for m in re.finditer(r'resource\s+"incus_instance"\s+"([^"]+)"\s*\{', text):
        start = m.start()
        depth = 0
        end = start
        for i in range(m.end() - 1, len(text)):
            if text[i] == "{":
                depth += 1
            elif text[i] == "}":
                depth -= 1
                if depth == 0:
                    end = i + 1
                    break
        block = text[start:end]
        name = re.search(r'^\s*name\s*=\s*"([^"]+)"', block, re.M)
        cpu = re.search(r'"limits\.cpu"\s*=\s*"?([^"\n]+)"?', block)
        allow = re.search(r'"limits\.cpu\.allowance"\s*=\s*"?([^"\n]+)"?', block)
        mem = re.search(r'"limits\.memory"\s*=\s*"?([^"\n]+)"?', block)
        ip = re.search(r'"ipv4\.address"\s*=\s*"([^"]+)"', block)
        tmpfs = re.findall(
            r'source\s*=\s*"tmpfs:"\s*\n\s*path\s*=\s*"([^"]+)"|'
            r'path\s*=\s*"([^"]+)"\s*\n\s*source\s*=\s*"tmpfs:"',
            block,
        )
        paths = [a or b for a, b in tmpfs]
        if not paths:
            # fallback: check device blocks with tmpfs:
            for dm in re.finditer(r'device\s*\{([^{}]*(?:\{[^{}]*\}[^{}]*)*)\}', block):
                if 'tmpfs:' in dm.group(1):
                    pm = re.search(r'path\s*=\s*"([^"]+)"', dm.group(1))
                    if pm:
                        paths.append(pm.group(1))
        instances.append(
            {
                "file": path.name,
                "name": name.group(1) if name else m.group(1),
                "cpu": cpu.group(1).strip() if cpu else "unset",
                "allowance": allow.group(1).strip() if allow else "unset",
                "memory": mem.group(1).strip() if mem else "unset",
                "ip": ip.group(1) if ip else "unset",
                "tmpfs": ",".join(sorted(set(paths))) or "none",
            }
        )
    return instances


def mem_to_mib(val: str) -> float:
    m = re.match(r"(\d+(?:\.\d+)?)\s*(GiB|MiB|GB|MB)?", val)
    if not m:
        return 0.0
    n = float(m.group(1))
    u = m.group(2) or "MiB"
    return n * 1024 if "G" in u else n


def main() -> int:
    for site, directory in SITES:
        if not directory.is_dir():
            continue
        rows = []
        for f in sorted(directory.glob("*.tofu")):
            rows.extend(parse_instances(f))
        print(f"=== {site} ({len(rows)} instances) ===")
        print(f"{'INSTANCE':<14} {'FILE':<20} {'IP':<14} {'CPU':<5} {'ALLOW':<7} {'MEM':<9} {'TMPFS'}")
        total_cpu = 0.0
        total_mem = 0.0
        for r in rows:
            print(
                f"{r['name']:<14} {r['file']:<20} {r['ip']:<14} "
                f"{r['cpu']:<5} {r['allowance']:<7} {r['memory']:<9} {r['tmpfs']}"
            )
            try:
                total_cpu += float(r["cpu"])
            except ValueError:
                pass
            total_mem += mem_to_mib(r["memory"])
        print(f"TOTAL ASSIGNED: {total_cpu:g} vCPUs | {total_mem:.0f} MiB ({total_mem/1024:.2f} GiB)\n")
    return 0


if __name__ == "__main__":
    sys.exit(main())
