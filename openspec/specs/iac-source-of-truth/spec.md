# iac-source-of-truth Specification

## Purpose

Ensure OpenTofu (`infra/`) and Ansible (`ansible/`) remain the single source of truth for all persistent homelab configuration with zero live drift, restricting manual operator commands strictly to running playbooks, applying OpenTofu, and read-only troubleshooting.

## Requirements

### Requirement: Repository IaC is the single source of truth for all persistent configuration
Every infrastructure, OS, network, container, service, and cluster configuration change in this homelab SHALL be declared and applied through **OpenTofu** (`infra/`) or **Ansible** (`ansible/`) whenever possible, using native providers, modules, or REST APIs (such as `ansible.builtin.uri`) rather than imperative CLI scripts or manual host edits, so live infrastructure never drifts from the repository.

#### Scenario: Bootstrapping or mutating a service/cluster
- **WHEN** an agent designs or implements configuration for a service or cluster (e.g., Garage nodes/layout/buckets, PostgreSQL roles/replication, DNS overrides, firewall/ACL rules)
- **THEN** the change MUST be implemented declaratively in Ansible/OpenTofu with idempotent state checks and read-only `tasks/verify.yml` assertions, rather than instructing the operator to run imperative setup commands on live hosts

#### Scenario: Manual command scope is strictly restricted
- **WHEN** an agent provides commands for the operator to run on `bastion` or hypervisors
- **THEN** those commands MUST be limited to (1) running Ansible playbooks/linters, (2) running OpenTofu workflows (`validate`/`plan`/`apply`), or (3) read-only troubleshooting/diagnostics (never persistent manual state mutations)

#### Scenario: Emergency live fix after troubleshooting
- **WHEN** troubleshooting uncovers live drift or requires an immediate recovery command to restore access or quorum (e.g., reverting a stale runtime DNS override)
- **THEN** the agent MUST codify the root-cause fix and/or a drift-detecting assertion in Ansible or OpenTofu in the same change so the issue cannot silently recur
