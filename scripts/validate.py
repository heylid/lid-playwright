#!/usr/bin/env python3
"""Validate lid-extension.yaml and the integrations it lists against the JSON Schemas in schemas/.

Also checks that every `source:` file exists and stays inside the repo.
"""
import json
import os
import pathlib
import re
import sys

import jsonschema
import yaml

here = pathlib.Path(__file__).resolve().parent.parent
# An optional argument names another extension directory (the tests use it).
root = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else here
errors = []


def load_schema(name):
    return json.loads((here / "schemas" / name).read_text())


def check(doc, schema, label):
    for e in jsonschema.Draft202012Validator(schema).iter_errors(doc):
        where = "/".join(str(p) for p in e.absolute_path) or "(root)"
        errors.append(f"{label}: {where}: {e.message}")


def json_ok(v):
    """A probe argument: a JSON value of depth at most 3 and at most 1 KiB."""
    def d(x):
        if isinstance(x, list):
            return 1 + max((d(i) for i in x), default=0)
        if isinstance(x, dict):
            return 1 + max((d(i) for i in x.values()), default=0)
        return 0
    return d(v) <= 3 and len(json.dumps(v).encode()) <= 1024


def check_extra(doc, label):
    """What the vendored schema does not say about an `mcp` entry's `meta` and `probe` (epic 117,
    AI23 and AI30): they are for http servers with a credential, and a probe argument is at most
    3 deep and 1 KiB serialized (a schema can't express the depth or the bytes)."""
    for m in doc.get("mcp", []):
        meta, probe = m.get("meta"), m.get("probe")
        where = f"{label}: mcp/{m.get('name')}"
        if (meta is not None or probe is not None) and m.get("transport") != "http":
            errors.append(f"{where}: meta and probe are for http servers only")
        if probe is not None and "credential" not in m:
            errors.append(f"{where}: probe needs a credential")
        args = probe.get("arguments", {}) if isinstance(probe, dict) else {}
        if isinstance(args, dict) and not all(json_ok(v) for v in args.values()):
            errors.append(f"{where}: probe arguments must be at most depth 3 and 1 KiB each")


# Skill bundles (epic 208, SK5/SK6): a local mirror of the in-repo half of lid-profiles'
# builder validation (crates/lid-extension skill.rs + load.rs read_skill_dir). The schema
# checks the pointer shape; this checks the bundle the builder inlines: SKILL.md
# frontmatter (name/description), name == directory basename, duplicate names in one
# integration, file count/size caps, text-only content, no symlinks, no reserved or
# credential references. External {repo, commit, path} entries are fetched and validated
# by the builder at image build time, so only the schema checks them here.
SKILL_MAX_FILES = 512
SKILL_MAX_FILE_BYTES = 1024 * 1024
SKILL_MAX_BYTES = 8 * 1024 * 1024
SKILL_MAX_PATH_BYTES = 4096


def valid_skill_name(name):
    return (
        isinstance(name, str)
        and 1 <= len(name) <= 64
        and not name.startswith("-")
        and not name.endswith("-")
        and "--" not in name
        and all(c.isascii() and (c.islower() or c.isdigit() or c == "-") for c in name)
    )


def skill_frontmatter(text, where):
    """(name, description) from SKILL.md, or None (errors already recorded)."""
    lines = [line.rstrip("\r") for line in text.split("\n")]
    first = lines[0][1:] if lines and lines[0].startswith("\ufeff") else (lines[0] if lines else "")
    if first != "---":
        errors.append(f"{where}: SKILL.md: must start with a `---` frontmatter delimiter line")
        return None
    close = next((i for i in range(1, len(lines)) if lines[i] == "---"), None)
    if close is None:
        errors.append(f"{where}: SKILL.md: frontmatter is not closed by a `---` line")
        return None
    try:
        fm = yaml.safe_load("\n".join(lines[1:close]))
    except yaml.YAMLError as e:
        errors.append(f"{where}: SKILL.md: frontmatter is not valid YAML: {e}")
        return None
    if not isinstance(fm, dict):
        errors.append(f"{where}: SKILL.md: frontmatter must be a YAML mapping with name and description")
        return None
    name, description = fm.get("name"), fm.get("description")
    if not isinstance(name, str):
        errors.append(f"{where}: SKILL.md: `name` is required in the frontmatter (a string)")
        return None
    if not valid_skill_name(name):
        errors.append(
            f"{where}: SKILL.md: `name` must be 1 to 64 lowercase letters, digits and hyphens, "
            "not starting or ending with a hyphen and with no consecutive hyphens"
        )
        return None
    if not isinstance(description, str) or not description.strip() or len(description) > 1024:
        errors.append(f"{where}: SKILL.md: `description` must be 1 to 1024 characters")
        return None
    return name, description


def check_skills(doc, label):
    seen_names = set()
    for entry in doc.get("skills", []) or []:
        if not isinstance(entry, dict) or "repo" in entry or "commit" in entry:
            continue  # external pointer: schema checks the pin; the builder validates the bundle
        path = entry.get("path")
        if not isinstance(path, str) or not path:
            continue  # the schema reports a missing/non-string path
        where = f"{label}: skill {path}"
        parts = pathlib.PurePosixPath(path).parts
        if (
            pathlib.PurePosixPath(path).is_absolute()
            or path.endswith("/")
            or "//" in path
            or any(part in ("", ".", "..") for part in parts)
        ):
            errors.append(f"{where}: path {path!r} is not a relative path inside the repository")
            continue
        base = parts[-1]
        skill_dir = root.joinpath(*parts)
        if not skill_dir.exists():
            errors.append(f"{where}: skill {path} does not exist")
            continue
        if skill_dir.is_symlink() or not skill_dir.is_dir():
            errors.append(f"{where}: not a directory (a symlinked skill directory is refused)")
            continue
        if skill_dir.resolve() != root.resolve().joinpath(*parts):
            errors.append(f"{where}: skill {path} leaves the repository or goes through a symlink")
            continue

        found = []
        for dirpath, dirnames, filenames in os.walk(skill_dir):
            dirnames.sort()
            for d in list(dirnames):
                p = pathlib.Path(dirpath) / d
                if p.is_symlink():
                    errors.append(f"{where}: {p.relative_to(skill_dir).as_posix()}: symlinks are refused in a skill bundle")
                    dirnames.remove(d)
            for fname in sorted(filenames):
                p = pathlib.Path(dirpath) / fname
                relp = p.relative_to(skill_dir).as_posix()
                if p.is_symlink():
                    errors.append(f"{where}: {relp}: symlinks are refused in a skill bundle")
                elif not p.is_file():
                    errors.append(f"{where}: {relp}: not a regular file")
                else:
                    found.append((relp, p))
        found.sort(key=lambda item: item[0])

        if not found:
            errors.append(f"{where}: a skill's files are required: SKILL.md plus any sibling files")
            continue
        if len(found) > SKILL_MAX_FILES:
            errors.append(f"{where}: a skill holds at most {SKILL_MAX_FILES} files")

        total, seen, contents = 0, set(), {}
        for relp, p in found:
            bad_path = (
                len(relp.encode("utf-8")) > SKILL_MAX_PATH_BYTES
                or "\\" in relp
                or relp.startswith("/")
                or relp.endswith("/")
                or "//" in relp
                or any(seg in ("", ".", "..") for seg in relp.split("/"))
                or any(
                    ord(c) < 32 or ord(c) == 127 or 0x200B <= ord(c) <= 0x200F
                    or 0x202A <= ord(c) <= 0x202E or 0x2066 <= ord(c) <= 0x206F or ord(c) == 0xFEFF
                    for c in relp
                )
            )
            if bad_path:
                errors.append(f"{where}: a skill file's path {relp!r} must be relative, inside the skill directory")
                continue
            if relp in seen:
                errors.append(f"{where}: a skill's file {relp!r} is given twice")
                continue
            seen.add(relp)
            raw = p.read_bytes()
            if len(raw) > SKILL_MAX_FILE_BYTES:
                errors.append(f"{where}: a skill file {relp!r} is at most 1 MiB")
            total += len(raw)
            if total > SKILL_MAX_BYTES:
                errors.append(f"{where}: a skill's files are at most 8 MiB in total")
                total = 0  # report the cap once, not per remaining file
            try:
                text = raw.decode("utf-8")
            except UnicodeDecodeError:
                errors.append(f"{where}: {relp}: not UTF-8 text")
                continue
            if any((ord(c) < 32 and c not in "\t\n\r") or ord(c) == 127 for c in text):
                errors.append(f"{where}: a skill's files are text only: {relp!r} holds control characters")
            if "{{lid." in text:
                errors.append(f"{where}: {{{{lid. is reserved in a skill's files: {relp!r}")
            for m in re.finditer(r"\{\{(.*?)\}\}", text, re.S):
                inner = m.group(1).strip()
                slug = inner[len("credentials."):] if inner.startswith("credentials.") else ""
                if slug and slug[0].islower() and all(c.islower() or c.isdigit() or c == "_" for c in slug):
                    errors.append(f"{where}: a skill's files may not hold credential references: {relp!r}")
                    break
            contents[relp] = text

        for relp in seen:
            prefix = ""
            for seg in relp.split("/")[:-1]:
                prefix = f"{prefix}/{seg}" if prefix else seg
                if prefix in seen:
                    errors.append(f"{where}: a skill's file {prefix!r} is also a directory of {relp!r}")

        if "SKILL.md" not in contents:
            errors.append(f"{where}: a skill requires a SKILL.md at its root")
            continue
        parsed = skill_frontmatter(contents["SKILL.md"], where)
        if parsed is None:
            continue
        name = parsed[0]
        if name != base:
            errors.append(f"{where}: SKILL.md: `name` {name!r} must match the skill's directory {base!r}")
        if name in seen_names:
            errors.append(f"{where}: two skills named {name!r} in one integration")
        seen_names.add(name)


ext = yaml.safe_load((root / "lid-extension.yaml").read_text())
check(ext, load_schema("extension.json"), "lid-extension.yaml")
integration_schema = load_schema("integration.json")
for rel in ext.get("integrations", []):
    doc = yaml.safe_load((root / rel).read_text())
    check_extra(doc, rel)
    check(doc, integration_schema, rel)
    check_skills(doc, rel)
    for kind in ("files", "scripts"):
        for prim in doc.get(kind, []):
            src = prim.get("source")
            if src is None:
                continue
            p = (root / src).resolve()
            if ".." in pathlib.PurePosixPath(src).parts or root not in p.parents:
                errors.append(f"{rel}: source {src} leaves the repo")
            elif not p.is_file():
                errors.append(f"{rel}: source {src} does not exist")

# The setup guide (epic heylid/lid-system-docs#139, contract section 4): a Markdown file in this
# repository, at most 16 KiB, no templates.
SETUP_MAX = 16 * 1024
setup = ext.get("setup")
if setup is None:
    errors.append("lid-extension.yaml: setup is missing")
else:
    sp = (root / setup).resolve()
    if pathlib.PurePosixPath(setup).is_absolute() or ".." in pathlib.PurePosixPath(setup).parts or root not in sp.parents:
        errors.append(f"lid-extension.yaml: setup {setup} leaves the repo")
    elif not sp.is_file():
        errors.append(f"lid-extension.yaml: setup {setup} does not exist")
    else:
        raw = sp.read_bytes()
        if len(raw) > SETUP_MAX:
            errors.append(f"{setup}: {len(raw)} bytes, more than {SETUP_MAX}")
        try:
            text = raw.decode("utf-8")
        except UnicodeDecodeError:
            errors.append(f"{setup}: not UTF-8")
            text = ""
        if "{{" in text or "{%" in text:
            errors.append(f"{setup}: contains a template")
        if not re.search(r"^## Failures$", text, re.M):
            errors.append(f"{setup}: no '## Failures' section")

if errors:
    print("\n".join(errors), file=sys.stderr)
    sys.exit(1)
print("manifests valid")
