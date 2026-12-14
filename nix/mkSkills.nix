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

  extractNameFromSKILL =
    defaultName: skillDir:
    let
      mdPath = "${skillDir}/SKILL.md";
      parts =
        if !builtins.pathExists mdPath then [ ] else lib.splitString "---" (builtins.readFile mdPath);
      fmLines =
        if builtins.length parts >= 3 then lib.splitString "\n" (builtins.elemAt parts 1) else [ ];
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

  findSkillDirs =
    dir:
    let
      entries = builtins.readDir dir;
      names = builtins.attrNames (lib.filterAttrs (n: v: v == "directory") entries);
      checkDir =
        name:
        let
          subPath = "${dir}/${name}";
          subEntries = builtins.readDir subPath;
          subdirs = builtins.attrNames (lib.filterAttrs (n: v: v == "directory") subEntries);
        in
        if builtins.hasAttr "SKILL.md" subEntries then
          [ { inherit name; path = name; } ]
        else if builtins.length subdirs > 0 then
          map (s: s // { path = "${name}/${s.path}"; }) (findSkillDirs subPath)
        else
          [ ];
    in
    lib.concatMap checkDir names;

  discoverSkills =
    name: repoPath:
    let
      rootEntries = builtins.readDir repoPath;
      rootDirs = builtins.attrNames (lib.filterAttrs (n: v: v == "directory") rootEntries);
      flatSkills = lib.concatMap (
        dirName:
        let
          subEntries = builtins.readDir "${repoPath}/${dirName}";
        in
        if builtins.hasAttr "SKILL.md" subEntries then
          [ { inherit name; path = dirName; } ]
        else
          [ ]
      ) rootDirs;
      rootSkill =
        if builtins.pathExists "${repoPath}/SKILL.md" then
          [ { inherit name; path = "."; } ]
        else
          [ ];
      skillsDir = "${repoPath}/skills";
      nestedSkills =
        if builtins.pathExists skillsDir then
          map (s: s // { path = "skills/${s.path}"; }) (findSkillDirs skillsDir)
        else
          [ ];
      allSkills = flatSkills ++ nestedSkills ++ rootSkill;
    in
    if allSkills == [ ] then
      throw "No skills found in '${repoPath}'"
    else
      map (s: s // { name = extractNameFromSKILL s.name "${repoPath}/${s.path}"; }) allSkills;

  resolveRegistrySkill =
    skill: resolvedDir:
    let
      parsed = parse skill;
      entry = getRegistryEntry parsed.registryKey;
      repoPath = fetchRepo parsed.owner parsed.repo entry;
      discovered = discoverSkills parsed.name repoPath;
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

  # Path entries skip the registry: the directory is used as-is, so a flake
  # input works and its freshness follows flake.lock instead of a pinned hash.
  resolvePathSkill =
    entry: resolvedDir:
    let
      repoPath = entry.path;
      fallbackName = if (entry.name or null) == null then "local" else entry.name;
      only = entry.only or null;
      discovered = discoverSkills fallbackName repoPath;
      matched = if only != null then builtins.filter (s: s.name == only) discovered else discovered;
      source = "path:${toString repoPath}";
    in
    if only != null && matched == [ ] then
      throw "Skill '${only}' not found in '${source}'"
    else
      map (s: {
        name = "${resolvedDir}/${s.name}";
        storePath = "${repoPath}/${s.path}";
        inherit source;
      }) matched;

  resolveSkill =
    skill: resolvedDir:
    if builtins.isString skill then
      resolveRegistrySkill skill resolvedDir
    else if builtins.isAttrs skill && skill ? path then
      resolvePathSkill skill resolvedDir
    else
      throw "Invalid skill entry ${toString skill}: expected \"owner/repo[@skillName]\" or { path = <path>; }";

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

        Remove one conflicting repo, or scope both with owner/repo@skillName to pick specific skills.
      '';

in

install: resolvedDir:

assertNoConflicts (lib.concatMap (skill: resolveSkill skill resolvedDir) install)
