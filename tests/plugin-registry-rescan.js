const assert = require("node:assert/strict");
const { readFileSync } = require("node:fs");
const { runInNewContext } = require("node:vm");

const [file, mode] = process.argv.slice(2);
assert(["unchanged", "queued"].includes(mode), "choose unchanged or queued");
const qml = readFileSync(file, "utf8");
const watcher = qml.match(/property Process watcherReaper: Process \{\n\s+onExited: \{([\s\S]*?)\n    \}/);
const rescan = qml.match(/^  (function rescan\(onlyIfChanged\) \{[\s\S]*?^  \})/m);
const scan = qml.match(/property Process scanProcess: Process \{\n\s+onExited: (function\(exitCode\) \{[\s\S]*?\n    \})\n    stdout:/);
assert(watcher && rescan && scan, "scan handler anchors missing");

let parses = 0;
const registry = {
  destroying: false,
  rescanQueued: false,
  parseScanOutput() {
    parses++;
  },
};
const scope = {
  registry,
  localPluginWatcher: { running: false },
  scanProcess: { running: false },
  scanStdout: { text: "matching output" },
  scanFinished() {},
  scanning: false,
  checking: false,
  hasScanOutput: true,
  lastScanOutput: "matching output",
  lastScanSkipped: false,
  _checkRun: false,
};

registry.rescan = runInNewContext(`(${rescan[1]})`, scope);
runInNewContext(`(function() {${watcher[1]}})()`, scope);
assert(scope.scanProcess.running, "watcher did not start a scan");
if (mode === "queued") {
  registry.rescan();
  assert(registry.rescanQueued, "rescan was never queued");
}
scope.scanProcess.running = false;
runInNewContext(`(${scan[1]})(0)`, scope);
assert(scope.lastScanSkipped && parses === 0, "unchanged watcher scan did not skip the reload");
if (mode === "queued") {
  assert(scope.scanProcess.running && !registry.rescanQueued, "queued registry rescan did not restart");
}
