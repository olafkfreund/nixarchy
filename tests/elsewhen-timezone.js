// #2349: the elsewhen panel's "make this city here" must not try to set the
// clock's zone, which time.timeZone owns. Runs the BUILT Model.js's
// timezoneCommand with stub commands first on PATH, as the panel's Process
// would. Exit 1 is a failed case; exit 2 is the probe unable to run.
const { spawnSync } = require("child_process")
const fs = require("fs")
const [path, stubs, log] = process.argv.slice(2)
let M
try { M = require(path) } catch (e) { console.log("cannot load " + path + ": " + e.message); process.exit(2) }
if (typeof M.timezoneCommand !== "function") { console.log("Model.js no longer exports timezoneCommand"); process.exit(2) }
const cmd = M.timezoneCommand("Europe/Oslo")
const r = spawnSync(cmd[0], cmd.slice(1), { env: { PATH: stubs + ":" + process.env.PATH, STUB_LOG: log } })
const calls = fs.existsSync(log) ? fs.readFileSync(log, "utf8").trim().split("\n").filter(Boolean) : []
console.log("exit " + r.status + "; calls: " + JSON.stringify(calls))
let bad = 0
function check(name, ok) { console.log((ok ? "PASS " : "FAIL ") + name); if (!ok) bad++ }
check("exits non-zero, so the panel does not claim the zone changed", r.status !== 0 && r.status !== null)
check("one notification naming time.timeZone = \"Europe/Oslo\"",
  calls.length === 1 && calls[0].startsWith("omarchy-notification-send ") && calls[0].includes('time.timeZone = "Europe/Oslo"'))
check("no zone setter ran", !calls.some(c => /^(sudo|timedatectl|omarchy-apply-timezone|omarchy-shell)\b/.test(c)))
process.exit(bad ? 1 : 0)
