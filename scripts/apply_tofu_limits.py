#!/usr/bin/env python3
"""Agent-internal bulk updater for OpenTofu container CPU/RAM/allowance/tmpfs limits.

Applies the declarative target map from right-size-limits-and-rename-mon/design.md
in-place across cube-server and vps-hetzner .tofu files (zero secrets, no external deps).
"""

import pathlib
import re

TARGETS = {
    "infra/environments/vps-hetzner/default/system-containers": {
        "dns-hetzner": (1, "50%", "512MiB", {"/tmp": "64MiB", "/var/tmp": "32MiB", "/var/log/journal": "128MiB"}),
        "knowledge": (1, "50%", "512MiB", {"/tmp": "64MiB", "/var/tmp": "32MiB", "/var/log/journal": "128MiB"}),
        "security": (2, "50%", "1536MiB", {"/tmp": "128MiB", "/var/tmp": "32MiB", "/var/log/journal": "128MiB"}),
        "registry": (2, "50%", "1024MiB", {"/tmp": "128MiB", "/var/tmp": "32MiB", "/var/log/journal": "128MiB"}),
        "remote": (1, "50%", "1536MiB", {"/tmp": "64MiB", "/var/tmp": "32MiB", "/var/log/journal": "128MiB"}),
    },
    "infra/environments/cube-server/system-containers": {
        "dns-home": (1, "50%", "2GiB", {"/tmp": "256MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "dns-vpn": (1, "50%", "2GiB", {"/tmp": "256MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "dns-homelab": (1, "50%", "2GiB", {"/tmp": "256MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "bastion": (2, "50%", "2GiB", {"/tmp": "256MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "torrent": (2, "25%", "4GiB", {"/tmp": "256MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "reverse-proxy": (2, "50%", "2GiB", {"/tmp": "256MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "code": (4, "80%", "6GiB", {"/tmp": "512MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "streaming": (4, "75%", "12GiB", {"/tmp": "256MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "automation": (4, "80%", "8GiB", {"/tmp": "512MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
        "registry": (4, "80%", "10GiB", {"/tmp": "512MiB", "/var/tmp": "128MiB", "/var/log/journal": "128MiB"}),
    },
}


def update_block(block: str, spec: tuple) -> str:
    cpu, allow, mem, tmpfs_caps = spec
    block = re.sub(
        r'("limits\.cpu"\s*=\s*)"?\d+"?',
        rf'\g<1>{cpu}',
        block,
        count=1,
    )
    if re.search(r'"limits\.cpu\.allowance"\s*=', block):
        block = re.sub(
            r'("limits\.cpu\.allowance"\s*=\s*)"[^"]*"',
            rf'\g<1>"{allow}"',
            block,
            count=1,
        )
    else:
        block = re.sub(
            r'([ \t]*)"limits\.cpu"\s*=\s*\d+',
            rf'\g<0>\n\g<1>"limits.cpu.allowance" = "{allow}"',
            block,
            count=1,
        )
    block = re.sub(
        r'("limits\.memory"\s*=\s*)"[^"]*"',
        rf'\g<1>"{mem}"',
        block,
        count=1,
    )

    def cap_tmpfs(match: re.Match) -> str:
        dev = match.group(0)
        if 'source = "tmpfs:"' not in dev:
            return dev
        pm = re.search(r'path\s*=\s*"([^"]+)"', dev)
        if not pm or pm.group(1) not in tmpfs_caps:
            return dev
        cap = tmpfs_caps[pm.group(1)]
        if re.search(r'^\s*size\s*=', dev, re.M):
            return re.sub(r'(size\s*=\s*)"[^"]*"', rf'\g<1>"{cap}"', dev, count=1)
        return re.sub(
            r'([ \t]*source\s*=\s*"tmpfs:")',
            rf'\g<1>\n      size   = "{cap}"',
            dev,
            count=1,
        )

    block = re.sub(
        r'device\s*\{[^{}]*(?:\{[^{}]*\}[^{}]*)*\}',
        cap_tmpfs,
        block,
    )
    return block


def main() -> int:
    for rel_dir, mapping in TARGETS.items():
        directory = pathlib.Path(rel_dir)
        for path in sorted(directory.glob("*.tofu")):
            text = path.read_text(encoding="utf-8")
            updated = text
            # Replace blocks from end to start so offsets stay valid
            matches = list(re.finditer(r'resource\s+"incus_instance"\s+"[^"]+"\s*\{', text))
            for m in reversed(matches):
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
                block = updated[start:end]
                nm = re.search(r'^\s*name\s*=\s*"([^"]+)"', block, re.M)
                if not nm or nm.group(1) not in mapping:
                    continue
                new_block = update_block(block, mapping[nm.group(1)])
                updated = updated[:start] + new_block + updated[end:]
            if updated != text:
                path.write_text(updated, encoding="utf-8")
                print(f"updated {path}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
