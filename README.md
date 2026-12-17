# skills-nix

Install agent skills from a pinned `owner/repo` registry or your own flake inputs. Skills go into one shared directory, and symlink into every supported agent's skill directory.

[![Update Registry](https://img.shields.io/github/actions/workflow/status/z1-0/skills-nix/update-registry.yml?style=flat-square&label=update%20registry)](https://github.com/z1-0/skills-nix/actions/workflows/update-registry.yml)
[![Repos](https://img.shields.io/badge/dynamic/json?url=https%3A%2F%2Fraw.githubusercontent.com%2Fz1-0%2Fskills-nix%2Fmain%2Fregistry.json&query=%24.count&label=repos&style=flat-square&color=00add8)](registry.json)
[![License](https://img.shields.io/github/license/z1-0/skills-nix?style=flat-square)](LICENSE)

## Why skills-nix

Two ways to add a skill:

- **Registry string:** name a GitHub repo as `"owner/repo"` and it installs that repo's skills. [registry.json](registry.json) holds the pinned commit and Nix hash for **<!--REPO_COUNT-->12594<!--/REPO_COUNT-->** repos, collected weekly from [skills.sh](https://skills.sh) plus [skillsdirectory.com](https://www.skillsdirectory.com). You add no input per skill source to your flake.
- **Source entry:** `{ src = ./my-skills; }` or `{ src = inputs.my-skills; }` installs a local directory or a flake input. Use this for your own skills, a private repo, or a working copy. Versioning follows your setup: a flake input tracks `flake.lock`, and a path is used as-is.

For per-project installs, content transforms, or a separate skill set per agent, see [Kyure-A/agent-skills-nix](https://github.com/Kyure-A/agent-skills-nix). It declares one flake input per skill source and exports a plugin.

## Quick start

Requirements: Nix with flakes enabled, and a flake-based Home Manager setup.

Add the input in `flake.nix`:

```nix
{
  inputs.skills-nix.url = "github:z1-0/skills-nix";
}
```

Import the module in your home configuration:

```nix
{
  imports = [ inputs.skills-nix.homeModules.default ];

  skills = {
    enable = true;
    enableAgentSymlinks = true;
    install = [
      "vercel-labs/agent-skills"     # every skill in the repo
      "mattpocock/skills@grill-me"   # just one skill
    ];
  };
}
```

Rebuild as usual (`home-manager switch --flake .#you@host`). Skills land in `~/.agents/skills/<name>`. With `enableAgentSymlinks`, each agent's skill directory symlinks to that one copy.

## Limits

- **Home Manager only:** the flake exports `homeModules.default` and
  nothing else. There is no NixOS/darwin module and no standalone CLI.
  Browse and search skills at [skills.sh](https://skills.sh).
- **No runtime discovery:** you declare skills in `skills.install`. The
  module fetches and enables nothing at agent runtime.
- **Registry is GitHub-only:** other hosts, private repos, and local
  work go through `{ src = ...; }` entries.
- **Whole directories, as-is:** a skill installs as its full directory
  from the Nix store. You cannot filter per file or disable individual
  files with a flag. Edit the source, not the installed copy.
- **Conflicts fail the build:** two entries providing the same skill
  name is an error, not a silent override (see
  [Name conflicts](#name-conflicts)).

## Configuration

| Option                 | Type                        | Default              | Description                                                               |
| ---------------------- | --------------------------- | -------------------- | ------------------------------------------------------------------------- |
| `enable`               | bool                        | `false`              | Enable the module.                                                        |
| `install`              | list of strings or attrsets | `[]`                 | Skills to install (below).                                                |
| `dir`                  | string                      | `"~/.agents/skills"` | Installation directory. `~` expands to your home directory.               |
| `enableAgentSymlinks`  | bool                        | `false`              | Symlink the install directory into all supported agent skill directories. |
| `customSymlinkTargets` | list of strings             | `[]`                 | Extra directories to symlink to the install directory.                    |

### Install formats

String entries resolve through `registry.json`. Repo names match
case-insensitively, and renamed repos keep a working alias:

```nix
skills.install = [
  "vercel-labs/agent-skills"          # all skills from the repo
  "mattpocock/skills@grill-me"        # only the "grill-me" skill
];
```

Attrset entries use a source directory directly. They never consult the
registry. Use a path literal or a flake input. A bare absolute path string
requires impure evaluation.

```nix
skills.install = [
  { src = ./skills-repo; }                            # every skill under ./skills-repo
  { src = inputs.my-skills; }                         # every skill in a flake input
  { src = inputs.my-skills + "/skills/create-readme"; } # one skill: point src at its directory
  { src = ./my-skill; name = "my-skill"; }            # fallback name (see below)
];
```

To install one skill this way, point `src` at that skill's directory. Source entries have no `@skillName` selector.

> [!NOTE]
> `name` is a fallback only. It names the skill when `src` is a skill
> directory whose `SKILL.md` has no frontmatter `name`. The frontmatter
> name always wins when present.

### Supported agents

`enableAgentSymlinks = true` symlinks the install directory into each
supported agent's skill directory. Add your own with
`customSymlinkTargets` (e.g. `"~/.local/share/my-agent/skills"`).

<details>
<summary><b>All supported agents</b></summary>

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
| KiloCode           | `~/.kilocode/skills`         |
| OpenClaw           | `~/.openclaw/skills`         |
| Pi                 | `~/.pi/agent/skills`         |
| Roo                | `~/.roo/skills`              |
| Sourcegraph        | `~/.sourcegraph/skills`      |

</details>

## How it works

```mermaid
flowchart LR
    A["skills.install"] --> B["Resolve and fetch"] --> C["Discover SKILL.md"] --> D["Install"] --> E["Symlink (optional)"]
```

1. **Resolve & fetch:** read `skills.install` entries in order. Resolve
   registry strings (`owner/repo`, `owner/repo@skillName`) to a pinned
   rev + hash from `registry.json`. Use source entries as-is.
2. **Discover:** scan each source for `SKILL.md` files. Take skill names
   from frontmatter, with a fallback when absent. Fail the build on name
   conflicts.
3. **Install:** link each skill directory into the install directory
   as `<install dir>/<name>`.
4. **Symlink** (optional): with `enableAgentSymlinks`, symlink the install
   directory into every supported agent directory, plus any
   `customSymlinkTargets`.

### Skills discovery

Each repo (or source directory) is scanned in three places:

1. A `SKILL.md` at the root: the directory itself is one skill.
2. A direct subdirectory containing a `SKILL.md`: one skill per such directory.
3. A `skills/` directory: the scanner recurses into it for nested `SKILL.md` files.

The scanner follows symlinked skill directories. It skips `node_modules`,
`.git`, `fixtures`, `vendor`, caches, and similar directories. Vendored
or fixture skills therefore do not get picked up.

Skill names come from the `name` field in `SKILL.md` frontmatter. When it's
missing, a fallback applies:

<details>
<summary><b>Name fallback rules</b></summary>

| Found in        | Registry entry           | Source entry                     |
| --------------- | ------------------------ | -------------------------------- |
| Repo root       | repo name                | `name` attr, else directory name |
| Direct subdir   | repo name                | subdirectory name                |
| Under `skills/` | innermost directory name | innermost directory name         |

For a source entry pointing at a flake input root, the directory name is a
store path, so the fallback is `"local"` unless you set `name`.

</details>

### Name conflicts

If two entries provide a skill with the same name, the build fails:

```text
Conflicting skill names:

  "grill-me" provided by:
    - mattpocock/skills
    - another-org/skills
```

Fix it by removing one entry, narrowing registry entries with
`@skillName`, or pointing a source entry's `src` at the one skill
directory you want.

### Registry updates

A weekly GitHub Actions workflow (`update-registry.yml`, Sundays 06:30 UTC)
regenerates `registry.json`. It collects repos from the skills.sh sitemap
and skillsdirectory.com. For each repo it resolves the default-branch HEAD
and pins `rev` + Nix `hash`, reusing the previous hash when the rev is
unchanged. Update the `skills-nix` input in your lockfile to pick up newer
pins.

> [!IMPORTANT]
> Registry skills are pinned to the commit recorded in `registry.json`.
> Nothing moves until you update the `skills-nix` flake input. Updating it
> moves every registry skill at once, since they share one registry.

## License

BSD-3-Clause. See [LICENSE](LICENSE).

## Related projects

- [nix-bulkfetch-url](https://github.com/z1-0/nix-bulkfetch-url): bulk hash fetching used by the registry generator.
