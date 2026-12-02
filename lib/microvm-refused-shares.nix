{ homes, stateRoots }:
path:
let
  rules = import ../data/microvm-refused-shares.nix;
  directoryPrefix = entry: if entry == "/" then "/" else "${entry}/";
  inside =
    parent: child:
    let
      prefix = directoryPrefix parent;
    in
    builtins.substring 0 (builtins.stringLength prefix) child == prefix;
  protectedPaths =
    rules.absolute
    ++ stateRoots
    ++ builtins.concatMap (
      home:
      map (entry: "${directoryPrefix home}${entry}") (builtins.filter (entry: entry != "") rules.home)
    ) homes;
  matches = builtins.filter (
    entry: path == entry || inside entry path || inside path entry
  ) protectedPaths;
  # The empty home entry protects the home itself while allowing unrelated subdirectories.
  reason =
    if builtins.elem "" rules.home && builtins.elem path homes then
      "share source is a home directory: ${path}"
    else if matches != [ ] then
      "share source ${path} overlaps protected path ${builtins.head matches}"
    else
      "";
in
{
  refused = reason != "";
  inherit reason;
}
