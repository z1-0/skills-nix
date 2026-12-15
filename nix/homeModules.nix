{
  config,
  lib,
  pkgs,
  ...
}:

let
  cfg = config.skills;
  mkSkills = import ./mkSkills.nix { inherit lib pkgs; };

  resolvePath =
    path:
    if lib.hasPrefix "~" path then "${config.home.homeDirectory}${lib.removePrefix "~" path}" else path;

  resolvedDir = resolvePath cfg.dir;

  skillSources = lib.listToAttrs (
    map (
      e:
      lib.nameValuePair e.name {
        source = e.storePath;
        recursive = true;
      }
    ) (mkSkills cfg.install resolvedDir)
  );

  agentSkillsDirs = [
    "~/.aider/skills"
    "~/.amazonq/skills"
    "~/.augment/skills"
    "~/.claude/skills"
    "~/.cline/skills"
    "~/.codeium/windsurf/skills"
    "~/.codex/skills"
    "~/.config/opencode/skills"
    "~/.continue/skills"
    "~/.copilot/skills"
    "~/.cursor/skills"
    "~/.gemini/skills"
    "~/.kilocode/skills"
    "~/.openclaw/skills"
    "~/.pi/agent/skills"
    "~/.roo/skills"
    "~/.sourcegraph/skills"
  ];

  symlinkTargets = lib.optionals cfg.enableAgentSymlinks agentSkillsDirs ++ cfg.customSymlinkTargets;

  agentLinks = lib.optionalAttrs (symlinkTargets != [ ]) (
    lib.genAttrs (map resolvePath symlinkTargets) (_: {
      source = config.lib.file.mkOutOfStoreSymlink resolvedDir;
    })
  );
in

{
  options.skills = {
    enable = lib.mkEnableOption "AI agent skills manager";

    install = lib.mkOption {
      type = lib.types.listOf (
        lib.types.either lib.types.str (lib.types.submodule {
          options = {
            src = lib.mkOption {
              type = lib.types.path;
              description = ''
                Directory treated like a fetched repo root. It can be a skill
                directory, a directory of skill directories, or a directory
                with a `skills/` subdirectory. Usually a flake input such as
                `inputs.my-skills`, or a local path literal.
              '';
            };
            name = lib.mkOption {
              type = lib.types.nullOr (lib.types.strMatching ".+");
              default = null;
              description = ''
                Fallback name for `src` when it is a skill directory and its
                `SKILL.md` has no frontmatter name.
              '';
            };
          };
        })
      );
      default = [ ];
      example = lib.literalExpression ''
        [
          "vercel-labs/agent-skills"
          "mattpocock/skills@grill-me"
          { src = ./skills-repo; }
          { src = ./skills-repo/skills/grill-me; }
        ]
      '';
      description = ''
        Skills to install.
        String format: "owner/repo" or "owner/repo@skillName" (looked up in
        registry.json). Attrset format: { src = <path>; name = <fallback>; }
        installs every skill under src. Use it for local directories and flake
        inputs; source entries do not consult registry.json. name is optional:
        it sets the fallback name when src is a skill directory whose SKILL.md
        has no frontmatter name. Point src at a skill directory to install one
        skill. Use a path literal or a flake input. A bare absolute path string
        needs impure evaluation.
      '';
    };

    dir = lib.mkOption {
      type = lib.types.str;
      default = "~/.agents/skills";
      description = ''
        Install directory.
        ~ expands to home.
      '';
    };

    enableAgentSymlinks = lib.mkEnableOption ''
      symlinks for known AI agent skill directories:
      aider, amazonq, augment, claude, cline, codeium/windsurf, codex,
      opencode, continue, copilot, cursor, gemini, kilocode, openclaw,
      pi/agent, roo, sourcegraph
    '';

    customSymlinkTargets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "~/.local/share/my-agent/skills" ];
      description = ''
        Extra directories to symlink. Use with enableAgentSymlinks.
        ~ expands to home.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    home.file = lib.mkMerge [
      skillSources
      agentLinks
    ];
  };
}
