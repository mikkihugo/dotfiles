# Pre-copy filter, plus the secret check for the git+file route.
# scripts/lib/flake-source.sh passes newline lists for the exact checkout:
#   indexFile     - Git index entries (empty: no usable Git index)
#   untrackedFile - untracked, not ignored files
#   committedFile - files present in every parent of the working copy (jj
#                   parents(@), else Git HEAD and any MERGE_HEAD);
#                   empty: no committed revision is known
#   verifiedFile  - committed secret-like files whose working-tree content and
#                   mode (and, on the git+file route, index entry) equal the
#                   committed blob in every parent; empty: none verified
# With a Git index, any Git-ignored file is left out of the copy. A
# secret-like file is admitted only when it is a listed exception or committed
# and verified unchanged; a committed one with uncommitted changes refuses by
# name, an uncommitted one is excluded when Git ignores it and refused by name
# otherwise.
# checkOnly = true applies that rule to the index and untracked files without
# copying anything and returns "ok". listCommittedSecrets = true returns the
# committed secret-like files (newline-separated) the helper must verify.
{
  root,
  indexFile ? "",
  untrackedFile ? "",
  committedFile ? "",
  verifiedFile ? "",
  checkOnly ? false,
  listCommittedSecrets ? false,
}: let
  policy = import ./source-policy.nix;
  rootString = toString root;
  readList = file:
    if file == ""
    then []
    else
      builtins.filter (line: builtins.isString line && line != "")
      (builtins.split "\n" (builtins.readFile (/. + file)));
  toSet = names:
    builtins.listToAttrs (map (name: {
        inherit name;
        value = true;
      })
      names);
  gitKnown = indexFile != "";
  indexList = readList indexFile;
  untrackedList = readList untrackedFile;
  index = toSet indexList;
  untracked = toSet untrackedList;
  committedList = readList committedFile;
  committed = toSet committedList;
  verified = toSet (readList verifiedFile);
  relativeOf = value: builtins.substring (builtins.stringLength rootString + 1) (builtins.stringLength value) value;
  # Fail closed, on both routes: a tracked path (committed or in the Git
  # index, which git+file copies) under an excluded name must be an
  # exception. git+file would copy it and the filter would drop it, so
  # neither route may decide silently.
  trackedList = committedList ++ indexList;
  refuseExcluded = relative:
    throw "flake-source: refusing ${relative}: it is tracked but its name is excluded by nix/lib/source-policy.nix; list it as an exception";
  checkTracked = relative: let
    parts = builtins.filter builtins.isString (builtins.split "/" relative);
    n = builtins.length parts;
    prefixAt = i: builtins.concatStringsSep "/" (builtins.genList (builtins.elemAt parts) (i + 1));
    excludedAt = i: let
      prefix = prefixAt i;
    in
      policy.isExcluded prefix (
        if i == n - 1
        then "regular"
        else "directory"
      )
      && !(builtins.elem prefix policy.exceptions);
    bad = builtins.filter excludedAt (builtins.genList (i: i) n);
  in
    bad == [] || refuseExcluded (prefixAt (builtins.head bad));
  # The walk also sees file types, which catches a tracked excluded symlink.
  refuseTrackedExcluded = relative: let
    prefix = relative + "/";
    under = value: builtins.substring 0 (builtins.stringLength prefix) value == prefix;
  in
    if index ? ${relative} || committed ? ${relative} || builtins.any under trackedList
    then refuseExcluded relative
    else false;
  # Ignored by Git: neither indexed nor reported as untracked. Unknown without
  # a Git index (exports, jj-only checkouts).
  ignored = relative: gitKnown && !(index ? ${relative}) && !(untracked ? ${relative});
  # Committed means the path is in every parent; its bytes must be too, or
  # uncommitted secret content would enter the store under a committed name.
  admitSecret = relative:
    if builtins.elem relative policy.exceptions || verified ? ${relative}
    then true
    else if committed ? ${relative}
    then throw "flake-source: refusing ${relative}: it matches the secret rule in nix/lib/source-policy.nix and differs from the committed revision (uncommitted content or mode change, staged or not, or a merge parent with other content); commit the change or restore the committed file"
    else if ignored relative
    then false
    else throw "flake-source: refusing ${relative}: it matches the secret rule in nix/lib/source-policy.nix and is not in the committed revision; remove it, ignore it, commit it, or list it as an exception";
  # The lists are newline-separated, so such a name cannot be classified.
  refuseNewline = relative:
    if builtins.length (builtins.split "\n" relative) > 1
    then throw "flake-source: refusing a file name containing a newline: ${builtins.toJSON relative}"
    else relative;
  filter = path: type: let
    value = toString path;
    relative = refuseNewline (relativeOf value);
  in
    value
    == rootString
    || builtins.elem relative policy.exceptions
    || (
      if !policy.projectPath relative
      then
        if policy.isSecret path type
        then builtins.seq (admitSecret relative) false
        else false
      else if policy.isExcluded path type
      then refuseTrackedExcluded relative
      # Git-ignored files stay out whatever their name (directories are kept
      # so that their non-ignored contents can still be listed).
      else if type != "directory" && ignored relative && !(committed ? ${relative})
      then false
      else !policy.isSecret path type || admitSecret relative
    );
  secretName = relative: policy.isSecret (/. + "${rootString}/${relative}") "regular";
  checkCandidate = relative: !secretName relative || admitSecret relative;
  trackedOk = builtins.all checkTracked trackedList;
in
  if listCommittedSecrets
  then
    builtins.concatStringsSep "\n" (builtins.filter
      (relative: secretName relative && !(builtins.elem relative policy.exceptions))
      committedList)
  else
    builtins.seq trackedOk (
      if checkOnly
      then
        builtins.seq (builtins.all checkCandidate (indexList ++ untrackedList)) (
          if builtins.all policy.projectPath indexList
          then "ok"
          else "copy"
        )
      else
        builtins.path {
          path = root;
          name = "filtered-flake-source";
          inherit filter;
        }
    )
