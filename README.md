<div align="center">

# skills-nix

[![CI](https://img.shields.io/github/actions/workflow/status/z1-0/skills-nix/update-registry.yml?style=flat-square)](https://github.com/z1-0/skills-nix/actions/workflows/update-registry.yml)
[![Repos](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fz1-0%2Fskills-nix%2Fmain%2Fregistry.json&query=%24.count&label=repos&style=flat-square&color=00add8)](registry.json)
[![License](https://img.shields.io/badge/License-BSD_3--Clause-blue?style=flat-square)](LICENSE)

</div>

A Home Manager module for AI agent skills. It uses the same discovery and installation logic as skills.sh, and supports all <!--REPO_COUNT-->9730<!--/REPO_COUNT--> GitHub-hosted repos on skills.sh. You can find the list of supported repos on [skills.sh](https://skills.sh) or in [registry.json](registry.json).

## Quick start

### 1. Add the flake input

```nix
inputs.skills-nix.url = "github:z1-0/skills-nix";
```

### 2. Import module and configure

```nix
{
  imports = [
    skills-nix.homeModules.default
  ];

  skills = {
    enable = true;
    enableAgentSymlinks = true;
    install = [
      "vercel-labs/agent-skills"
      "mattpocock/skills@grill-me"
    ];
  };
}
```

## Configuration

| Option                 | Type            | Default              | Description                                                                   |
| ---------------------- | --------------- | -------------------- | ----------------------------------------------------------------------------- |
| `enable`               | bool            | `false`              | Enable the skills module.                                                     |
| `install`              | list of strings or attrsets | `[]`        | Skills to install. Strings: `"owner/repo"` or `"owner/repo@skillName"`. Attrsets: `{ path, name, only }`. |
| `dir`                  | string          | `"~/.agents/skills"` | Installation directory. `~` expands to home.                                  |
| `enableAgentSymlinks`  | bool            | `false`              | Create symlinks in all 17 supported agent skill directories (see list below). |
| `customSymlinkTargets` | list of strings | `[]`                 | Extra directories to symlink. Use with `enableAgentSymlinks`.                 |

### Install format

Specify skills as `"owner/repo"` or `"owner/repo@skillName"`:

```nix
skills.install = [
  "vercel-labs/agent-skills"          # install all skills from the repo
  "mattpocock/skills@grill-me"        # install only the "grill-me" skill
];
```

Add the `@skillName` suffix to install one skill from a multi-skill repo. Without it, all skills from the repo install.

String entries are looked up in `registry.json`. For a repo that is not in the registry (for example your own), pass a flake input's `outPath` as a path entry instead. Discovery behaves the same as for a fetched repo: the directory itself, its skill subdirectories, and a `skills/` subdirectory are all searched. Freshness follows your `flake.lock`, so update the input to get newer skills.

```nix
skills.install = [
  { path = inputs.my-skills.outPath; }              # all skills in the directory
  { path = inputs.my-skills.outPath; only = "create-readme"; }
];
```

### Supported agents

Set `enableAgentSymlinks` to `true` to symlink skills into all 17 supported agent directories:

| Agent              | Skill directory              |
| ------------------ | ---------------------------- |
| Aider              | `~/.aider/skills`            |
| Amazon Q           | `~/.amazonq/skills`          |
| Augment            | `~/.augment/skills`          |
| Claude             | `~/.claude/skills`           |
| Cline              | `~/.cline/skills`            |
| Codeium / Windsurf | `~/.codeium/windsurf/skills` |
| Codex              | `~/.codex/skills`            |
| OpenCode           | `~/.config/opencode/skills`  |
| Continue           | `~/.continue/skills`         |
| Copilot            | `~/.copilot/skills`          |
| Cursor             | `~/.cursor/skills`           |
| Gemini             | `~/.gemini/skills`           |
| KiloCode           | `~/.kilicode/skills`         |
| OpenClaw           | `~/.openclaw/skills`         |
| Pi / Agent         | `~/.pi/agent/skills`         |
| Roo                | `~/.roo/skills`              |
| Sourcegraph        | `~/.sourcegraph/skills`      |

### Custom symlink targets

```nix
skills = {
  enable = true;
  enableAgentSymlinks = true;
  customSymlinkTargets = [
    "~/.local/share/my-agent/skills"
  ];
};
```

## How it works

Each week a workflow scans skills.sh for GitHub-hosted skills, pins the latest commit and its Nix hash, and writes the result to `registry.json`. Add repos to `skills.install` to pin versions and install skills.

```
                    ┌─────────────────────────────────┐
                    │  skills.install = [             │
                    │    "vercel-labs/agent-skills"   │
                    │    "mattpocock/skills@grill-me" │
                    │  ];                             │
                    └───────────────┬─────────────────┘
                                    │
                    ┌───────────────▼─────────────────┐
                    │            Nix build            │
                    │                                 │
                    │  fetchFromGitHub → Nix store    │
                    │  discover SKILL.md files        │
                    │  resolve name conflicts         │
                    └───────────────┬─────────────────┘
                                    │
                    ┌───────────────▼─────────────────┐
                    │          Installation           │
                    │                                 │
                    │  ~/.agents/skills/<name>        │
                    │  ↳ ~/.claude/skills/<name>      │
                    │  ↳ ~/.cursor/skills/<name>      │
                    │  ↳ ~/.config/opencode/skills/   │
                    │  ↳ ... (17 agents supported)    │
                    └─────────────────────────────────┘
```

### Skills discovery

Each fetched repo is scanned for skills in these locations:

1. A `SKILL.md` at the repo root counts as the skill.
2. A direct subdirectory of the repo containing a `SKILL.md`.
3. The `skills/` directory scans all nested subdirectories for `SKILL.md` files.

Symlinked skill directories are followed. The `SKILL.md` frontmatter `name` field provides the skill name. When absent, skills under `skills/` fall back to their directory name; flat skill directories fall back to their directory name for path entries or the repo name for registry entries; and the repo root skill falls back to the repo name (or the path entry's `name`, default `"local"`).

### Conflict resolution

If two repos provide a skill with the same name, the build fails. For example:

```
Conflicting skill names:

  "grill-me" provided by:
    - mattpocock/skills
    - another-org/skills
```

A bare `"owner/repo"` installs all skills from that repo. Resolve conflicts with either:

- **Remove** one conflicting repo from `install`.
- **Use `@skillName` on both sides** to install only specific skills and avoid the overlap. You must list every skill you want from each repo.
- **Set `only`** on a path entry to install a single skill from that directory.

## Related Projects

- [nix-bulkfetch-url](https://github.com/z1-0/nix-bulkfetch-url) — bulk Nix URL fetching.
- [vercel-labs/skills](https://github.com/vercel-labs/skills)
