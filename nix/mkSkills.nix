{ lib, pkgs }:

let
  registryJson = builtins.fromJSON (builtins.readFile ../registry.json);

  parse =
    skill:
    let
      atParts = lib.splitString "@" skill;
      hasAt = builtins.length atParts > 1;
      repoRef = builtins.elemAt atParts 0;
      specificName = if hasAt then builtins.elemAt atParts 1 else null;
      parts = lib.splitString "/" repoRef;
      owner = lib.toLower (builtins.elemAt parts 0);
      repo = lib.toLower (builtins.elemAt parts 1);
      name = if specificName != null then specificName else repo;
      registryKey = "${owner}/${repo}";
    in
    if builtins.length parts != 2 then
      throw "Invalid skill format '${skill}': expected 'owner/repo' or 'owner/repo@skillName'"
    else
      { inherit owner repo name specificName registryKey; };

  getRegistryEntry =
    registryKey:
    let
      entry = registryJson.repos.${registryKey} or null;
    in
    if entry == null then throw "Skill repo '${registryKey}' not found in registry" else entry;

  fetchRepo =
    owner: repo: entry:
    pkgs.fetchFromGitHub {
      name = lib.strings.sanitizeDerivationName "${owner}+${repo}-source";
      inherit owner repo;
      inherit (entry) hash rev;
    };

  validateSkillName =
    name:
    if
      name == ""
      || name == "."
      || name == ".."
      || lib.hasInfix "/" name
      || lib.trim name == ""
      || lib.hasInfix "\n" name
      || lib.hasInfix "\r" name
    then
      throw "Invalid skill name '${name}': must be a single directory name"
    else
      name;

  extractNameFromSKILL =
    defaultName: skillDir:
    let
      mdPath = "${skillDir}/SKILL.md";
      parts =
        if !builtins.pathExists mdPath then [ ] else lib.splitString "---" (builtins.readFile mdPath);
      fmLines =
        if builtins.length parts >= 3 then
          map (lib.removeSuffix "\r") (lib.splitString "\n" (builtins.elemAt parts 1))
        else
          [ ];
      nameLine = lib.findFirst (line: (builtins.match "[[:space:]]*name:.*" line) != null) null fmLines;
    in
    if nameLine == null then
      defaultName
    else
      let
        trimmed = builtins.head (builtins.match "[[:space:]]*name:[[:space:]]*(.*)" nameLine);
        unquoted =
          if lib.hasPrefix "\"" trimmed then
            builtins.head (builtins.match "\"([^\"]*)\".*" trimmed)
          else if lib.hasPrefix "'" trimmed then
            builtins.head (builtins.match "'([^']*)'.*" trimmed)
          else
            trimmed;
      in
      if unquoted != "" then unquoted else defaultName;

  # Skip dirs that only contain vendored/fixture/build noise, not skills.
  ignoredDirNames = builtins.listToAttrs (
    map (name: {
      inherit name;
      value = true;
    }) [
      ".bundle"
      ".cache"
      ".git"
      ".gradle"
      ".idea"
      ".mypy_cache"
      ".next"
      ".nuxt"
      ".pnpm-store"
      ".pytest_cache"
      ".tox"
      ".venv"
      "__pycache__"
      "_fixtures"
      "__fixtures__"
      "backups"
      "coverage"
      "fixtures"
      "node_modules"
      "Pods"
      "testdata"
      "vendor"
      "venv"
    ]
  );

  isIgnoredName = name: builtins.hasAttr name ignoredDirNames;

  isIgnoredPath = path: builtins.any isIgnoredName (lib.splitString "/" path);

  isDirectoryEntry =
    dir: name: type:
    type == "directory" || (type == "symlink" && builtins.pathExists "${dir}/${name}/.");

  subdirNames =
    entries: dir:
    builtins.attrNames (
      lib.filterAttrs (n: v: isDirectoryEntry dir n v && !isIgnoredName n) entries
    );

  findSkillDirs =
    depth: dir:
    if depth == 0 then
      [ ]
    else
      let
        entries = builtins.readDir dir;
        names = subdirNames entries dir;
        checkDir =
          name:
          let
            subPath = "${dir}/${name}";
            subEntries = builtins.readDir subPath;
            subdirs = subdirNames subEntries subPath;
          in
          if builtins.hasAttr "SKILL.md" subEntries then
            [ { inherit name; path = name; } ]
          else if builtins.length subdirs > 0 then
            map (s: s // { path = "${name}/${s.path}"; }) (findSkillDirs (depth - 1) subPath)
          else
            [ ];
      in
      lib.concatMap checkDir names;

  discoverSkills =
    { rootFallback, flatFallback }:
    repoPath:
    let
      rootEntries = builtins.readDir repoPath;
      # Prune ignored dirs before readDir on them.
      rootDirs = subdirNames rootEntries repoPath;
      flatSkills = lib.concatMap (
        dirName:
        let
          subEntries = builtins.readDir "${repoPath}/${dirName}";
        in
        if builtins.hasAttr "SKILL.md" subEntries then
          [ { name = flatFallback dirName; path = dirName; } ]
        else
          [ ]
      ) rootDirs;
      rootSkill =
        if builtins.pathExists "${repoPath}/SKILL.md" then
          [ { name = rootFallback; path = "."; } ]
        else
          [ ];
      skillsDir = "${repoPath}/skills";
      nestedSkills =
        if builtins.pathExists skillsDir then
          map (s: s // { path = "skills/${s.path}"; }) (findSkillDirs 64 skillsDir)
        else
          [ ];
      # Semantic safety net: drop anything under an ignored path segment.
      allSkills = builtins.filter (s: !isIgnoredPath s.path) (flatSkills ++ nestedSkills ++ rootSkill);
    in
    if allSkills == [ ] then
      throw "No skills found in '${repoPath}'"
    else
      map (s: s // { name = validateSkillName (extractNameFromSKILL s.name "${repoPath}/${s.path}"); }) allSkills;

  resolveRegistrySkill =
    skill: resolvedDir:
    let
      parsed = parse skill;
      entry = getRegistryEntry parsed.registryKey;
      repoPath = fetchRepo parsed.owner parsed.repo entry;
      discovered = discoverSkills {
        rootFallback = parsed.name;
        flatFallback = _: parsed.name;
      } repoPath;
      specificName = parsed.specificName;
      matched = if specificName != null then builtins.filter (s: s.name == specificName) discovered else discovered;
    in
    if specificName != null && matched == [ ] then
      throw "Skill '${specificName}' not found in '${parsed.registryKey}'"
    else
      map (s: {
        name = "${resolvedDir}/${s.name}";
        storePath = "${repoPath}/${s.path}";
        source = skill;
      }) matched;

  # Source entries skip the registry: the directory is used as-is, so a flake
  # input works and its freshness follows flake.lock instead of a pinned hash.
  resolveSourceSkill =
    entry: resolvedDir:
    let
      # Keep the string context: dropping it makes pathExists return false for
      # derivation outputs under pure evaluation, so store-package sources look
      # missing.
      pathString = toString entry.src;
      fallbackName =
        if (entry.name or null) == null || entry.name == "" then
          if builtins.dirOf pathString == builtins.storeDir then
            "local"
          else
            # A base name taken from a store path keeps that path's context,
            # and Nix rejects context-carrying attribute names.
            validateSkillName (builtins.unsafeDiscardStringContext (baseNameOf pathString))
        else
          validateSkillName entry.name;
      source = "path:${pathString}";
      discovered =
        if !builtins.pathExists pathString then
          throw "Skill path '${source}' does not exist"
        else if !builtins.pathExists "${pathString}/." then
          throw "Skill path '${source}' is not a directory"
        else
          discoverSkills {
            rootFallback = fallbackName;
            flatFallback = dirName: dirName;
          } pathString;
    in
    builtins.seq fallbackName (
      map (s: {
        name = "${resolvedDir}/${s.name}";
        storePath = "${pathString}/${s.path}";
        inherit source;
      }) discovered
    );

  resolveSkill =
    skill: resolvedDir:
    if builtins.isString skill then
      resolveRegistrySkill skill resolvedDir
    else if builtins.isAttrs skill && skill ? src then
      resolveSourceSkill skill resolvedDir
    else
      throw "Invalid skill entry ${lib.generators.toPretty { } skill}: expected \"owner/repo[@skillName]\" or { src = <path>; }";

  assertNoConflicts =
    entries:
    let
      getName = e: lib.last (lib.splitString "/" e.name);
      grouped = lib.foldl' (
        acc: e:
        let
          n = getName e;
        in
        acc // { ${n} = (acc.${n} or [ ]) ++ [ e ]; }
      ) { } entries;
      conflicts = lib.filterAttrs (_: g: builtins.length g > 1) grouped;
      formatConflict =
        { name, value }:
        "  \"${name}\" provided by:\n" + lib.concatMapStringsSep "\n" (e: "    - ${e.source}") value;
    in
    if conflicts == { } then
      entries
    else
      throw ''
        Conflicting skill names:

        ${lib.concatMapStringsSep "\n" formatConflict (lib.attrsToList conflicts)}

        Remove one conflicting entry, use owner/repo@skillName for a registry
        entry, or point a source entry's src at one skill directory.
      '';

in

install: resolvedDir:

assertNoConflicts (lib.concatMap (skill: resolveSkill skill resolvedDir) install)
