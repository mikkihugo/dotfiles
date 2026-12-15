{pkgs}:
pkgs.toml-cli.overrideAttrs (old: {
  # Edit one owned table without round-tripping unrelated TOML through JSON.
  patches = (old.patches or []) ++ [./toml-cli-set-literal.patch];
})
