# Tasks: Enforce IaC as the Single Source of Truth

## 1. Repository Rules & Instructions

- [x] 1.1 Add the **IaC as single source of truth (zero drift)** constraint to `AGENTS.md` under `## Architecture Constraints` (explicitly restricting manual commands to running playbooks, applying OpenTofu, and troubleshooting).
- [x] 1.2 Add the concise IaC-first constraint to `openspec/config.yaml` (`context:`) and a task-authoring rule under `rules.tasks:`.
- [x] 1.3 Add a brief zero-drift IaC principle line to `README.md` (no Mermaid diagram edits required).

## 2. Validation & Archive

- [x] 2.1 Validate `openspec/config.yaml` formatting with `python3 scripts/check_yaml_format.py openspec/config.yaml`.
- [ ] 2.2 Sync `openspec/specs/iac-source-of-truth/spec.md` and archive `enforce-iac-source-of-truth`.
