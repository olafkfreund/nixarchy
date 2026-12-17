# gnome-keyring with #2319's patch. Drop it when nixpkgs' gnome-keyring carries the fix.
# Why: docs/internals/modules/nixos.md#the-one-global-overlay-gnome-keyring-2319
_: prev: {
  gnome-keyring = prev.gnome-keyring.overrideAttrs (o: {
    # postPatch, so other patches keep their patchFlags.
    postPatch = (o.postPatch or "") + ''
      patch -p1 --fuzz=0 < ${./gnome-keyring-property-race.patch}
    '';
  });
}
