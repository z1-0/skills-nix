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
    "~/.claude/skills"
    "~/.continue/skills"
    "~/.gemini/config/skills"
    "~/.hermes/skills"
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
        lib.types.either lib.types.str (
          lib.types.submodule {
            options = {
              src = lib.mkOption {
                type = lib.types.path;
                description = ''
                  A directory scanned like a fetched repo root: a skill
                  directory, a directory of skill directories, or a directory
                  with a `skills/` subdirectory. Usually a flake input such as
                  `inputs.my-skills`, or a local path literal.
                '';
              };
              name = lib.mkOption {
                type = lib.types.nullOr (lib.types.strMatching ".+");
                default = null;
                description = ''
                  Fallback name for `src` when it points to a skill directory
                  whose `SKILL.md` has no frontmatter `name`.
                '';
              };
            };
          }
        )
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

        String entries use `"owner/repo"` or `"owner/repo@skillName"` and are
        looked up in `registry.json`.

        Attrset entries (`{ src = <path>; name = <fallback>; }`) install every
        skill under `src`. Use them for local directories and flake inputs;
        they do not consult `registry.json`. `name` is optional and sets the
        fallback name when `src` is a skill directory whose `SKILL.md` has no
        frontmatter name. Point `src` at a skill directory to install just that
        skill. `src` takes a path literal or a flake input. A bare absolute
        path string needs impure evaluation.
      '';
    };

    dir = lib.mkOption {
      type = lib.types.str;
      default = "~/.agents/skills";
      description = ''
        Directory where skills are installed. `~` expands to your home
        directory.
      '';
    };

    enableAgentSymlinks = lib.mkEnableOption ''
      symlinks for the separately supported AI agents that do not read
      `~/.agents/skills` directly: Claude Code, Continue, Antigravity, and
      Hermes Agent
    '';

    customSymlinkTargets = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "~/.local/share/my-agent/skills" ];
      description = ''
        Additional directories to symlink to the install directory. Works
        independently of `enableAgentSymlinks`. `~` expands to your home
        directory.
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
