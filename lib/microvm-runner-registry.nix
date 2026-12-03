# Bound once by the flake that produces the runner packages.
{
  inputs,
  ownLock,
  sourceRoot,
}:
{ selection, system }:
let
  inherit (builtins)
    all
    attrNames
    concatMap
    elem
    foldl'
    hasAttr
    isAttrs
    isList
    isString
    mapAttrs
    match
    unsafeDiscardStringContext
    ;
  inherit (ownLock) nodes root;
  inherit (inputs) self;
  source = self.sourceInfo or { };
  fullRev = rev: isString rev && match "[0-9a-f]{40}" rev != null;
  nar = hash: isString hash && match "sha256-[A-Za-z0-9+/]{43}=" hash != null;
  clean = info: !(info ? dirtyRev || info ? dirtyShortRev);
  cleanRoot =
    isAttrs source
    && clean self
    && clean source
    && fullRev (source.rev or null)
    && source.rev != "0000000000000000000000000000000000000000"
    && nar (source.narHash or null)
    && source.rev == (self.rev or null)
    && source.narHash == (self.narHash or null)
    && toString sourceRoot == (source.outPath or null)
    && toString sourceRoot == (self.outPath or null);

  # A string names a lock node. A follows path starts again at the lock root.
  resolve =
    seen: edge:
    if isString edge then
      edge
    else if !isList edge || !all isString edge || elem edge seen then
      throw "unsupported follows edge"
    else
      foldl' (
        id: name:
        resolve (seen ++ [ edge ]) (nodes.${id}.inputs.${name} or (throw "missing follows target"))
      ) root edge;

  children =
    seen: edges: actual:
    if !isAttrs edges || !isAttrs actual || attrNames edges != attrNames actual then
      throw "different named inputs"
    else
      mapAttrs (name: edge: walk seen (resolve [ ] edge) actual.${name}) edges;

  walk =
    seen: id: actual:
    let
      node = nodes.${id} or { };
      locked = node.locked or { };
      flake = node.flake or true;
      info = if flake then actual.sourceInfo or { } else actual;
      visible = {
        narHash = null;
        rev = null;
        lastModified = null;
        revCount = null;
      };
      metadata = builtins.intersectAttrs visible locked;
      edges = node.inputs or { };
    in
    if
      elem id seen
      || !isAttrs actual
      || !isAttrs info
      || !clean info
      || !clean actual
      || !isAttrs locked
      || !(elem (locked.type or null) [
        "github"
        "git"
        "tarball"
      ])
      || !all (
        name:
        elem name [
          "type"
          "owner"
          "repo"
          "url"
          "ref"
        ]
        || hasAttr name metadata
      ) (attrNames locked)
      || !nar (metadata.narHash or null)
      || !(fullRev (metadata.rev or null))
      || builtins.intersectAttrs visible info != metadata
      || builtins.intersectAttrs visible actual != metadata
      || !isString (info.outPath or null)
      || (actual.outPath or null) != info.outPath
      || (if flake then !(actual ? inputs) else actual ? sourceInfo || actual ? inputs || edges != { })
    then
      throw "unverified runner input"
    else
      {
        inherit metadata;
        inputs = children (seen ++ [ id ]) edges (actual.inputs or { });
      };

  graph = children [ root ] nodes.${root}.inputs (removeAttrs inputs [ "self" ]);
  verified = builtins.tryEval (builtins.hashString "sha256" (builtins.toJSON graph));
  identity =
    if !(builtins ? currentSystem) && cleanRoot && ownLock.version == 7 && verified.success then
      {
        rev = unsafeDiscardStringContext source.rev;
        narHash = unsafeDiscardStringContext source.narHash;
        inherit system;
        graph = unsafeDiscardStringContext verified.value;
      }
    else
      null;
  entries = concatMap (
    template:
    map (variant: {
      inherit template variant identity;
      output =
        toString
          self.packages.${system}."microvm-${template}${if variant == "tcg" then "-tcg" else ""}";
    }) selection.${template}
  ) (attrNames selection);
in
if entries == [ ] then { } else { inherit entries identity; }
