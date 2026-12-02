lib: let
  policy = import ./source-policy.nix;
  allowed = path: type: !policy.isExcluded path type;
  filter = path: type: allowed path type && lib.sources.cleanSourceFilter path type;
  cleanSourceWith = args: lib.sources.cleanSourceWith (args // {filter = path: type: allowed path type && (args.filter or (_: _: true)) path type;});
  cleanSource = src: cleanSourceWith {inherit src filter;};
in
  lib.extend (_final: prev: {
    inherit cleanSource cleanSourceWith;
    cleanSourceFilter = filter;
    sources =
      prev.sources
      // {
        inherit cleanSource cleanSourceWith;
        cleanSourceFilter = filter;
      };
  })
