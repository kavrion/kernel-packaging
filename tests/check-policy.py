#!/usr/bin/env python3
"""Validate the kavrion-kernel-policy data package.

Uses only the Python standard library. It checks the TOML schema, the rule
vocabulary, glob compilation, the source checksum recorded in the PKGBUILD and
that the shipped profile names match the documented ones.
"""

from __future__ import annotations

import fnmatch
import hashlib
import pathlib
import re
import sys
import tomllib

ROOT = pathlib.Path(__file__).resolve().parents[1]
POLICY = ROOT / "policy" / "policy.toml"
PKGBUILD = ROOT / "policy" / "PKGBUILD"

ACTIONS = {"block", "protect", "warn", "require", "map", "deny", "allow"}
HOOK_ACTIONS = {"kernel-sync", "policy-reload", "module-index", "boot-sync"}
PROFILES = {"kavrion", "arch-compat"}
REQUIRED_RULE_FIELDS = {"id", "action", "reason"}


def fail(message: str) -> None:
    print(f"policy: FAIL: {message}", file=sys.stderr)
    sys.exit(1)


def check_rule(rule: dict, seen: set[str]) -> None:
    missing = REQUIRED_RULE_FIELDS - rule.keys()
    if missing:
        fail(f"rule {rule.get('id', '<no id>')} misses {sorted(missing)}")
    if rule["action"] not in ACTIONS:
        fail(f"rule {rule['id']} has unknown action {rule['action']!r}")
    if rule["id"] in seen:
        fail(f"duplicate rule id {rule['id']!r}")
    seen.add(rule["id"])
    for key in ("packages", "patterns", "exceptions", "provides", "depends", "repos"):
        value = rule.get(key, [])
        if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
            fail(f"rule {rule['id']}: {key} must be a list of strings")
    for profile in rule.get("profiles", []):
        if profile not in PROFILES:
            fail(f"rule {rule['id']}: unknown profile {profile!r}")
    for pattern in rule.get("patterns", []):
        if "**" in pattern:
            fail(f"rule {rule['id']}: '**' is not allowed in {pattern!r}")
        fnmatch.translate(pattern)
    if rule["action"] in {"require", "map"} and not rule.get("provider"):
        fail(f"rule {rule['id']}: {rule['action']} requires a provider")


def main() -> int:
    if not POLICY.is_file():
        fail(f"missing {POLICY}")
    data = tomllib.loads(POLICY.read_text(encoding="utf-8"))

    if data.get("schema") != 1:
        fail("schema must be 1")
    if data.get("name") != "kavrion-kernel-policy":
        fail("name must be kavrion-kernel-policy")

    defaults = data.get("defaults", {})
    if defaults.get("profile") not in PROFILES:
        fail("defaults.profile must be kavrion or arch-compat")
    if defaults.get("require_policy") is not True:
        fail("defaults.require_policy must be true")

    kernel = data.get("kernel", {})
    if kernel.get("provider") != "kavrion-kernel":
        fail("kernel.provider must be kavrion-kernel")
    if "linux" not in kernel.get("provider_provides", []):
        fail("kernel.provider_provides must include linux")

    profiles = data.get("profiles", {})
    for name in PROFILES:
        if name not in profiles:
            fail(f"missing profile {name}")
        profile = profiles[name]
        if profile.get("kernel_provider") != "kavrion-kernel":
            fail(f"profile {name}: kernel_provider must be kavrion-kernel")
        if profile.get("modules") not in {"signed", "unsigned", "deny"}:
            fail(f"profile {name}: invalid modules mode")
        if profile.get("linux_headers") not in {"deny", "deny-unless-forced", "allow"}:
            fail(f"profile {name}: invalid linux_headers mode")
        if profile.get("arch_repositories") is not True:
            fail(f"profile {name}: arch_repositories must be true (Arch userland repos are used)")

    seen: set[str] = set()
    for rule in data.get("rules", []):
        check_rule(rule, seen)

    hooks = data.get("hooks", {})
    for key in ("deny_targets", "deny_commands", "skip_scriptlets"):
        value = hooks.get(key, [])
        if not isinstance(value, list) or not all(isinstance(v, str) for v in value):
            fail(f"hooks.{key} must be a list of strings")
    for target in hooks.get("deny_targets", []):
        fnmatch.translate(target)
    denied_commands = set(hooks.get("deny_commands", []))
    for command in (
        "/usr/share/libalpm/scripts/depmod",
        "/usr/share/libalpm/scripts/systemd-hook",
        "/usr/share/libalpm/scripts/mkinitcpio",
        "/usr/share/libalpm/scripts/dkms",
    ):
        if command not in denied_commands:
            fail(f"hooks.deny_commands must deny {command}")
    skipped_scriptlets = set(hooks.get("skip_scriptlets", []))
    for pattern in ("dkms", "*-dkms", "mkinitcpio", "mkinitcpio-*", "nvidia", "nvidia-*"):
        if pattern not in skipped_scriptlets:
            fail(f"hooks.skip_scriptlets must include {pattern}")

    for action in data.get("actions", []):
        if action.get("action") not in HOOK_ACTIONS:
            fail(f"unknown action {action.get('action')!r}")
        for operation in action.get("operations", []):
            if operation not in {"install", "upgrade", "remove", "replace"}:
                fail(f"action {action.get('action')}: invalid operation {operation!r}")
        if action.get("action") == "kernel-sync" and "remove" in action.get("operations", []):
            fail("kernel-sync must not run on remove")

    digest = hashlib.sha256(POLICY.read_bytes()).hexdigest()
    text = PKGBUILD.read_text(encoding="utf-8")
    match = re.search(r"sha256sums=\('([0-9a-f]{64})'\)", text)
    if not match:
        fail("policy/PKGBUILD does not pin a sha256sum")
    if match.group(1) != digest:
        fail(
            "policy.toml sha256 mismatch: "
            f"PKGBUILD={match.group(1)} actual={digest}"
        )

    print("policy: ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
