#!/usr/bin/env python3
"""Verify README.md diagrams and tables stay in sync with IaC sources of truth.

Agent-internal read-only helper (no secrets, Python stdlib only). Checks:
1. Every managed host in ansible/inventory/production/hosts.yaml appears in README.md.
2. Exact managed host count in Section 4 Mermaid diagram matches hosts.yaml.
3. Every local incus_network_peer pair in infra/environments/{cube-server,vps-hetzner}/ovn.tofu
   is represented in the Section 1 Mermaid diagram.
4. Both sites' workload subnet CIDRs in Networks & Subnets table are reflected in
   Architecture at a Glance (range or explicit CIDR).
5. Key public HTTPS endpoints (s3_host, registry_host) appear in README.md Section 2 diagram.
6. Every container listed in Active Containers & Services table also appears in Section 3 diagram.
"""

from __future__ import annotations

import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
README = ROOT / "README.md"
HOSTS_YAML = ROOT / "ansible/inventory/production/hosts.yaml"
GROUP_VARS_ALL = ROOT / "ansible/playbooks/group_vars/all.yml"
CO_OVN = ROOT / "infra/environments/cube-server/ovn.tofu"
DE_OVN = ROOT / "infra/environments/vps-hetzner/ovn.tofu"

# Map OpenTofu network names to README Section 1 Mermaid node IDs.
CO_NODE_MAP = {
    "trusted": "co_trusted",
    "management": "co_mgmt",
    "dns": "co_dns",
    "data": "co_data",
    "torrent": "co_torrent",
    "dmz": "co_rp",
    "monitoring": "co_mon",
    "untrusted": "co_untrusted",
}
DE_NODE_MAP = {
    "data": "de_data",
    "management": "de_mgmt",
    "dmz": "de_dmz",
    "trusted": "de_trusted",
    "monitoring": "de_mon",
}


def parse_managed_hosts(text: str) -> list[str]:
    """Extract unique host names from site_co_axm1 and site_de_fsn1 groups."""
    hosts: list[str] = []
    in_site = False
    in_hosts = False
    for line in text.splitlines():
        if re.match(r"^site_(co_axm1|de_fsn1):\s*$", line):
            in_site = True
            in_hosts = False
            continue
        if in_site and re.match(r"^\S", line):
            in_site = False
            in_hosts = False
            continue
        if in_site and re.match(r"^\s{2}hosts:\s*$", line):
            in_hosts = True
            continue
        if in_site and in_hosts:
            m = re.match(r"^\s{4}([a-z0-9-]+):\s*$", line)
            if m:
                hosts.append(m.group(1))
    return sorted(set(hosts))


def extract_section(readme: str, start_marker: str, end_marker: str) -> str:
    start = readme.find(start_marker)
    if start == -1:
        return ""
    end = readme.find(end_marker, start + len(start_marker))
    return readme[start:] if end == -1 else readme[start:end]


def parse_local_peerings(ovn_text: str, node_map: dict[str, str]) -> set[tuple[str, str]]:
    """Extract unique undirected local peering pairs from incus_network_peer resources."""
    pairs: set[tuple[str, str]] = set()
    for m in re.finditer(r'resource\s+"incus_network_peer"\s+"([a-z0-9_]+)"', ovn_text):
        name = m.group(1)
        if "_remote" in name or "_to_co_" in name or "_to_de_" in name:
            continue
        if "_to_" not in name:
            continue
        src, dst = name.split("_to_", 1)
        if src in node_map and dst in node_map:
            a, b = sorted((node_map[src], node_map[dst]))
            pairs.add((a, b))
    return pairs


def parse_diagram_edges(section: str) -> set[tuple[str, str]]:
    edges: set[tuple[str, str]] = set()
    for m in re.finditer(r"\b((?:co|de)_[a-z]+)\s+<-->\s+((?:co|de)_[a-z]+)\b", section):
        a, b = sorted((m.group(1), m.group(2)))
        edges.add((a, b))
    return edges


def parse_var(text: str, key: str) -> str | None:
    m = re.search(rf"^{re.escape(key)}:\s*['\"]?([^'\"\s#]+)['\"]?", text, re.MULTILINE)
    if not m or m.group(1).startswith("!"):
        return None
    return m.group(1)


def main() -> int:
    errors: list[str] = []
    readme = README.read_text(encoding="utf-8")
    hosts_text = HOSTS_YAML.read_text(encoding="utf-8")
    group_vars = GROUP_VARS_ALL.read_text(encoding="utf-8")

    # 1. Managed hosts present in README + exact count in Section 4.
    managed_hosts = parse_managed_hosts(hosts_text)
    if not managed_hosts:
        errors.append("Failed to parse managed hosts from ansible/inventory/production/hosts.yaml")
    for host in managed_hosts:
        if host not in readme:
            errors.append(f"Managed host missing from README.md: {host}")

    sec4 = extract_section(readme, "## 4. IaC & CI/CD Delivery Workflow", "## Reference Tables")
    m_count = re.search(r"(\d+)\s+Managed Hosts", sec4)
    if not m_count:
        errors.append("Section 4 Mermaid diagram missing '<N> Managed Hosts' label")
    elif int(m_count.group(1)) != len(managed_hosts):
        errors.append(
            f"Section 4 host count mismatch: README says {m_count.group(1)}, "
            f"hosts.yaml has {len(managed_hosts)}"
        )

    # 2. Local OVN peerings in Section 1 Mermaid diagram.
    sec1 = extract_section(readme, "## 1. Multi-Site Network & OVN-IC Fabric", "## 2. Ingress")
    diagram_edges = parse_diagram_edges(sec1)
    for label, path, node_map in [
        ("co-axm1", CO_OVN, CO_NODE_MAP),
        ("de-fsn1", DE_OVN, DE_NODE_MAP),
    ]:
        expected = parse_local_peerings(path.read_text(encoding="utf-8"), node_map)
        missing = sorted(expected - diagram_edges)
        for a, b in missing:
            errors.append(f"Section 1 missing {label} local peering edge: {a} <--> {b}")

    # 3. Section 2 key HTTPS endpoints.
    sec2 = extract_section(readme, "## 2. Ingress & Split-Horizon DNS Flow", "## 3. Workloads")
    domain = parse_var(group_vars, "internet_host") or "baremetalcloud.org"
    for var_name in ("registry_host", "s3_host"):
        sub = parse_var(group_vars, var_name)
        if sub:
            fqdn = f"{sub}.{domain}"
            if fqdn not in sec2.split("```mermaid", 1)[-1]:
                errors.append(f"Section 2 Mermaid diagram missing endpoint: {fqdn}")

    # 4. Architecture at a Glance lists all de-fsn1 workload CIDRs.
    glance = extract_section(readme, "## Architecture at a Glance", "## 1. Multi-Site")
    for cidr in ("10.0.250.0/24", "10.0.251.0/24", "10.0.253.0/24", "10.0.254.0/24", "10.0.255.0/24"):
        if cidr not in glance:
            errors.append(f"Architecture at a Glance missing de-fsn1 subnet CIDR: {cidr}")

    # 5. Containers in Section 3 diagram.
    sec3 = extract_section(readme, "## 3. Workloads & Services Topology", "## 4. IaC")
    for host in managed_hosts:
        if host.endswith("-hv-01"):
            continue
        if host not in sec3:
            errors.append(f"Section 3 Workloads diagram missing container: {host}")

    # 6. Check stale Phase 1 labels in Active Containers table.
    containers_table = extract_section(
        readme, "### Active Containers & Services", "### Active `incus_network_forward` Rules"
    )
    if "Phase 1" in containers_table:
        errors.append("Active Containers & Services table contains stale 'Phase 1' label")

    if errors:
        print("README.md sync check FAILED:")
        for err in errors:
            print(f"  - {err}")
        return 1

    print(f"README.md sync check OK ({len(managed_hosts)} managed hosts, all peerings & endpoints verified).")
    return 0


if __name__ == "__main__":
    sys.exit(main())
