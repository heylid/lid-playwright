# Vendored schemas

`extension.json` and `integration.json` are copies of `schemas/` in the private
`heylid/lid-profiles` repository, which owns them (epic 99 contract, section 1.4; `credential_types` since epic 96). They are
copied here because this public repository's CI cannot read a private one. Copy them from
the lid-profiles commit this repository's pinned commit is built against, and name that
commit here.

Copied from: heylid/lid-profiles at 609d2dd060d6217804e6f21ab7aad103ac32807b (main; the commit that
last changed `schemas/`, epic 117). `integration.json` has the MCP `credential` field of epic 109
and the `mcp` entries' `meta` and `probe` of epic 117 (amendments AI23 and AI30), as re-vendored
from heylid/lid-profiles at 426645e720ce4fbeb9fb83c4fa0b1f18889d5eef (branch `epic-208-skills`,
epic 208 SK6, PR #43: it adds the `skills` key and the `skill` definition and nothing else).
Except `extension.json`, which is from heylid/lid-profiles 17265326901f83118e3b130cbf7bc499cae9cbe4 (branch
`epic-139-onboarding`, epic heylid/lid-system-docs#139: it adds the `setup` key and nothing else;
verified identical to the `epic-208-skills` copy when `integration.json` was re-vendored). Re-vendor it from
`main` once that branch has merged.

The schema cannot express every limit: `scripts/validate.py` also checks that `meta` and `probe`
are on http servers, that `probe` needs a credential, that a probe argument is at most 3 deep and 1 KiB,
and (for in-repo `skills:` entries) the skill bundle the builder inlines: `SKILL.md` frontmatter with
`name` equal to the directory basename, at most 512 files / 1 MiB per file / 8 MiB total, text only,
no symlinks, and no duplicate skill names in one integration.
