# Fixture for checks.user-migrations-ledger-propose (#2299): 1000000002 has no row.
{
  predates = [ ];
  "1000000000" = {
    decision = "not-needed";
    reason = "fixture: a direct hit, so the triage grep is not empty";
  };
  "1000000001" = {
    decision = "ported";
    run = "upstream";
    reason = "fixture: refresh the theme";
  };
  "1000000003" = {
    decision = "not-needed";
    reason = "fixture: runs a command with no row";
  };
}
