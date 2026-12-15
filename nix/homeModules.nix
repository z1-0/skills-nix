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
        lib.types.oneOf [
          lib.types.str
          (lib.types.submodule {
            options = {
              path = lib.mkOption {
                type = lib.types.path;
                description = ''
                  Directory treated like a fetched repo root: a skill directory
                  itself, a directory containing skill directories, or a
                  directory with a skills/ subdirectory. Typically a flake
                  input's outPath, e.g. inputs.my-skills.outPath.
                '';
              };
              name = lib.mkOption {
                type = lib.types.nullOr (lib.types.strMatching ".+");
                default = null;
                description = ''
                  Name used when path itself is a skill whose SKILL.md has no
                  frontmatter name.
                '';
              };
              only = lib.mkOption {
                type = lib.types.nullOr (lib.types.strMatching ".+");
                default = null;
                description = ''
                  Install only the skill with this name, like the @skillName
                  suffix for registry entries.
                '';
              };
            };
          })
        ]
      );
      default = [ ];
      example = [
        "vercel-labs/agent-skills"
        "mattpocock/skills@grill-me"
        { path = ./skills-repo; }
        {
          path = ./skills-repo;
          only = "grill-me";
        }
      ];
      description = ''
        Skills to install.
        String format: "owner/repo" or "owner/repo@skillName" (looked up in
        registry.json). Attrset format:
        { path = <path>; name = <skillName>; only = <skillName>; }
        installs from a local or flake-input directory instead, for repos
        that are not in the registry. Use a path literal or a flake input's
        outPath; a bare absolute path string needs impure evaluation.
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
