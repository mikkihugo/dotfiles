# The single admission policy for repository sources. Paths in exceptions are
# relative to the source root; there are currently no tracked exceptions.
let
  hasPrefix = prefix: value: builtins.substring 0 (builtins.stringLength prefix) value == prefix;
  hasSuffix = suffix: value: let
    n = builtins.stringLength value;
    s = builtins.stringLength suffix;
  in
    n >= s && builtins.substring (n - s) s value == suffix;
  matches = name: names: prefixes: builtins.elem name names || builtins.any (prefix: hasPrefix prefix name) prefixes;
in rec {
  names = [".git" ".jj" ".worktrees" ".workspaces" ".direnv" ".tower" ".swarm" "target" "node_modules" "_build" "deps"];
  # Exact hidden inputs consumed by the agent shell and repository operator.
  hiddenInputs = [
    ".envrc"
    ".agent-direnv-inputs"
    ".nix/direnv.sh"
    ".purpose/repository-operator-target.v1.json"
    ".purpose/lock.json"
  ];
  projectPath = relative:
    let parts = builtins.filter builtins.isString (builtins.split "/" relative);
    in !(builtins.any (name: builtins.elem name [".claude" ".factory"]) parts)
       && (!(hasPrefix "." relative) || builtins.any (input: input == relative || hasPrefix (relative + "/") input) hiddenInputs);
  prefixes = [".jj."];
  symlinkNames = ["result"];
  symlinkPrefixes = ["result-"];
  exceptions = [];

  # Secret rule, applied only by the pre-copy filter (store sources hold only
  # admitted files, so the library override does not re-apply it). A matching
  # file is admitted when Git tracks it or it is listed in exceptions, is
  # excluded when Git ignores it, and refuses admission when it is untracked
  # and not ignored, or when no Git index can tell. Public keys stay. The last
  # four entries mirror this repository's .gitignore.
  secretNames = [".env" ".netrc" ".npmrc" ".pypirc" "credentials.json" ".env_tokens" "keys.txt" "age-keys.txt"];
  # Matched against the lower-cased name, so all entries are lower case.
  secretPrefixes = [".env." "kubeconfig" "id_rsa" "id_dsa" "id_ecdsa" "id_ed25519"];
  secretSuffixes = [".pem" ".key" ".p12" ".p8" ".pfx" ".kdbx" ".env" ".kubeconfig"];
  secretInfixes = [".tfstate"];
  publicSuffixes = [".pub"];

  isExcluded = path: type: let
    name = baseNameOf (toString path);
  in
    matches name names prefixes || (type == "symlink" && matches name symlinkNames symlinkPrefixes);

  isSecret = path: type: let
    name =
      builtins.replaceStrings
      (builtins.genList (i: builtins.substring i 1 "ABCDEFGHIJKLMNOPQRSTUVWXYZ") 26)
      (builtins.genList (i: builtins.substring i 1 "abcdefghijklmnopqrstuvwxyz") 26)
      (baseNameOf (toString path));
  in
    type
    != "directory"
    && !(builtins.any (suffix: hasSuffix suffix name) publicSuffixes)
    && (matches name secretNames secretPrefixes
      || builtins.any (suffix: hasSuffix suffix name) secretSuffixes
      || builtins.any (infix: builtins.match ".*${builtins.replaceStrings ["."] ["\\."] infix}.*" name != null) secretInfixes);
}
