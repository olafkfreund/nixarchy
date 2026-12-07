const assert = require("node:assert/strict")
const fs = require("node:fs")
const path = require("node:path")
const vm = require("node:vm")

const dir = process.argv[2]
const library = fs.readFileSync(path.join(dir, "AppLibrary.qml"), "utf8")
const methods = (start, end) => library.slice(library.indexOf(start), library.indexOf(end))
const sorted = methods("  function sortedEntries(query)", "  function iconSource(icon)")
assert.ok(sorted.includes("function sortedEntries(query)"))

const context = vm.createContext({})
vm.runInContext(fs.readFileSync(path.join(dir, "AppSearch.js"), "utf8"), context)
context.AppSearch = { sortedEntries: context.sortedEntries }

const canonical = { id: "omarchy-YouTube", name: "YouTube" }
const alias = { id: "YouTube", name: "YouTube" }
const alternative = { id: "org.waydroid.YouTube", name: "YouTube" }
context.DesktopEntries = { applications: { values: [canonical, alias, alternative] } }
context.root = {
  stockAliasCanonicalIds: {},
  isHiddenEntry: () => false,
  normalizeDesktopId: id => String(id || "").trim(),
  appsChanged: () => {},
}
// 39d35ba starts its deferred desktop scans from sortedEntries(); visibility does not depend on them.
context.startDeferredScans = () => {}

vm.runInContext(methods("  function loadDesktopEntryScan(rawText)", "  function dockClickMode(desktopId)"), context)
context.loadDesktopEntryScan("stock-alias\tomarchy-YouTube\tYouTube\n")
vm.runInContext(sorted, context)

const visible = () => Array.from(context.sortedEntries("").map(row => row.entry.id)).sort()
assert.deepEqual(visible(), [canonical.id, alternative.id].sort())
canonical.noDisplay = true
assert.deepEqual(visible(), [alias.id, alternative.id].sort())
canonical.noDisplay = false
context.root.isHiddenEntry = entry => entry.id === canonical.id
assert.deepEqual(visible(), [alias.id, alternative.id].sort())
context.root.isHiddenEntry = () => false
context.DesktopEntries.applications.values = [alias, alternative]
assert.deepEqual(visible(), [alias.id, alternative.id].sort())
context.DesktopEntries.applications.values = [canonical, alias, alternative]
context.root.stockAliasCanonicalIds.YouTube = alias.id
assert.deepEqual(visible(), [canonical.id, alias.id, alternative.id].sort())

context.DesktopEntries.applications.values = [
  { id: "omarchy-Herdr", name: "Herdr" },
  { id: "Herdr", name: "Herdr" },
  { id: "herdr", name: "Herdr" },
]
context.loadDesktopEntryScan("stock-alias\tomarchy-Herdr\tHerdr\n")
assert.deepEqual(visible(), ["herdr", "omarchy-Herdr"])
