# Our own flake inputs the daily `own-inputs` bump leaves alone (#2301).
# `pin-fix.sh --own` moves every other root GitHub input owned by the
# repository owner to the head of its default branch, once a day, in one PR.
{
  held = {
    mcp-nixarchy = "Pinned to a release tag (release-please); the nightly review flags a newer one, and it is bumped deliberately.";
    nix-skills = "Pinned at or after the commit that added its MIT licence (nix-skills#33); moving it is a reviewed change.";
  };
}
