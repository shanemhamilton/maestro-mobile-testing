#!/usr/bin/env python3
"""
agent_adapters.py — per-agent install locations for the maestro-mobile-testing skill.

Minimal table: this skill has no automations to schedule, just itself to install
into each coding agent's skills directory. Modeled on the (larger) adapter table
in ~/.claude/skills/automation-optimizer/scripts/agent_adapters.py, trimmed to
only what install_skill.py needs — `label`, `skills_dir`, `home_dir`.

`home_dir` is the presence check: if it doesn't exist, the agent isn't installed
on this machine and is skipped as an install target. `skills_dir` is where the
skill folder gets copied (or symlinked in `--link` dev mode).

Cursor is excluded: it has no global skills directory (automations/skills are
either project-local `.cursor/rules` or cloud-hosted), matching the same
reasoning automation-optimizer's own adapter table uses to skip it.
"""
from __future__ import annotations

ADAPTERS = {
    "codex": {
        "label": "OpenAI Codex CLI",
        "home_dir": "~/.codex",
        "skills_dir": "~/.codex/skills",
    },
    "claude": {
        "label": "Claude Code",
        "home_dir": "~/.claude",
        "skills_dir": "~/.claude/skills",
    },
    "gemini": {
        "label": "Gemini CLI",
        "home_dir": "~/.gemini",
        "skills_dir": "~/.gemini/skills",
    },
}


def get(agent: str) -> dict:
    if agent not in ADAPTERS:
        raise KeyError(f"unknown agent {agent!r}; known: {', '.join(ADAPTERS)}")
    return ADAPTERS[agent]
