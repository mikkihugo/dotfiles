# Pre-copy filter, plus the secret check for the git+file route.
# scripts/lib/flake-source.sh passes newline lists for the exact checkout:
#   indexFile     - Git index entries (empty: no usable Git index)
#   untrackedFile - untracked, not ignored files
#   committedFile - files in the committed revision (Git HEAD, which jj keeps
#                   at @- when colocated, or jj @- in a jj-only checkout);
#                   empty: no committed revision is known
# With a Git index, any Git-ignored file is left out of the copy. A
# secret-like file is admitted only when it is committed or a listed
# exception, excluded when Git ignores it, and refused by name otherwise.
# checkOnly = true applies that rule to the index and untracked files without
# copying anything and returns "ok".
{
  root,
  indexFile ? "",
  untrackedFile ? "",
  committedFile ? "",
  checkOnly ? false,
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
  relativeOf = value: builtins.substring (builtins.stringLength rootString + 1) (builtins.stringLength value) value;
  # Fail closed: a committed path with an excluded name must be an exception.
  # Index entries alone do not count: colocated jj writes intent-to-add
  # entries for every new working-copy file.
  refuseTrackedExcluded = relative: let
    prefix = relative + "/";
    under = value: builtins.substring 0 (builtins.stringLength prefix) value == prefix;
  in
    if committed ? ${relative} || builtins.any under committedList
    then throw "flake-source: refusing ${relative}: it is committed but its name is excluded by nix/lib/source-policy.nix; list it as an exception"
    else false;
  # Ignored by Git: neither indexed nor reported as untracked. Unknown without
  # a Git index (exports, jj-only checkouts).
  ignored = relative: gitKnown && !(index ? ${relative}) && !(untracked ? ${relative});
  admitSecret = relative:
    if builtins.elem relative policy.exceptions || committed ? ${relative}
    then true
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
      if policy.isExcluded path type
      then refuseTrackedExcluded relative
      # Git-ignored files stay out whatever their name (directories are kept
      # so that their non-ignored contents can still be listed).
      else if type != "directory" && ignored relative && !(committed ? ${relative})
      then false
      else !policy.isSecret path type || admitSecret relative
    );
  checkCandidate = relative: !policy.isSecret (/. + "${rootString}/${relative}") "regular" || admitSecret relative;
in
  if checkOnly
  then builtins.seq (builtins.all checkCandidate (indexList ++ untrackedList)) "ok"
  else
    builtins.path {
      path = root;
      name = "filtered-flake-source";
      inherit filter;
    }
