// Run with: node --test tests/
// Loads Model.js the way QML does (a plain script), minus its `.pragma` line.
import { test } from "node:test"
import assert from "node:assert/strict"
import { readFileSync } from "node:fs"
import vm from "node:vm"

function loadModel() {
  const src = readFileSync(new URL("../Model.js", import.meta.url), "utf8").replace(/^\.pragma.*$/m, "")
  const ctx = {}
  vm.createContext(ctx)
  vm.runInContext(src, ctx)
  return ctx
}

const UUID = "0b6f6c5e-1f2a-4c3d-9e8f-123456789abc"
const UUID2 = "1b6f6c5e-1f2a-4c3d-9e8f-123456789abc"

test("parses wireguard rows and skips others", () => {
  const M = loadModel()
  const rows = M.parseConnections([
    `${UUID}:wireguard:yes:activated:wg-work`,
    `${UUID2}:wireguard:no::wg-home`,
    `aaaaaaaa-1f2a-4c3d-9e8f-123456789abc:802-11-wireless:yes:activated:Wifi`,
    "",
  ].join("\n"))
  assert.equal(rows.length, 2)
  assert.equal(rows[0].name, "wg-work")
  assert.equal(rows[0].active, true)
  assert.equal(rows[1].name, "wg-home")
  assert.equal(rows[1].active, false)
})

test("sorts active first, then by name", () => {
  const M = loadModel()
  const rows = M.parseConnections([
    `${UUID}:wireguard:no::b`,
    `${UUID2}:wireguard:no::a`,
    `2b6f6c5e-1f2a-4c3d-9e8f-123456789abc:wireguard:yes:activated:z`,
  ].join("\n"))
  assert.deepEqual(Array.from(rows, (r) => r.name), ["z", "a", "b"])
})

test("marks activating rows", () => {
  const M = loadModel()
  const [row] = M.parseConnections(`${UUID}:wireguard:yes:activating:wg`)
  assert.equal(row.activating, true)
  assert.equal(row.active, false)
})

test("unescapes nmcli terse escapes in names", () => {
  const M = loadModel()
  const [row] = M.parseConnections(`${UUID}:wireguard:no::office\\:vpn\\\\x`)
  assert.equal(row.name, "office:vpn\\x")
})

test("rejects bad uuids, so nothing odd reaches the nmcli argv", () => {
  const M = loadModel()
  const rows = M.parseConnections([
    "not-a-uuid:wireguard:no::x",
    "--help;rm -rf ~-------------------------:wireguard:no::y",
    `${UUID}x:wireguard:no::z`,
  ].join("\n"))
  assert.equal(rows.length, 0)
})

test("keeps markup-shaped names as inert text (rendered PlainText)", () => {
  const M = loadModel()
  const name = '<img src="https://example.invalid/tracker"><b>x</b>'
  const [row] = M.parseConnections(`${UUID}:wireguard:no::${name}`)
  assert.equal(row.name, name)
})

test("caps names at 128 characters and rows at 64", () => {
  const M = loadModel()
  const [row] = M.parseConnections(`${UUID}:wireguard:no::${"n".repeat(500)}`)
  assert.equal(row.name.length, 128)
  const many = Array.from({ length: 100 }, () => `${UUID}:wireguard:no::x`).join("\n")
  assert.equal(M.parseConnections(many).length, 64)
})

test("indexOfUuid", () => {
  const M = loadModel()
  const rows = M.parseConnections(`${UUID}:wireguard:no::a\n${UUID2}:wireguard:no::b`)
  assert.equal(M.indexOfUuid(rows, UUID2), 1)
  assert.equal(M.indexOfUuid(rows, "nope"), -1)
})

test("errorReason: English nmcli failure, ignoring the hint", () => {
  const M = loadModel()
  const err = "Error: Connection activation failed: No valid secrets\nHint: use 'journalctl -xe NM_CONNECTION=x' to get more details.\n"
  assert.equal(M.errorReason(err), "No valid secrets")
})

test("errorReason: translated nmcli output drops its label and ignores the hint", () => {
  const M = loadModel()
  const err = "Virhe: Yhteyden aktivointi epäonnistui: ei kelvollisia salaisuuksia\nVihje: käytä journalctl -xe\n"
  assert.equal(M.errorReason(err), "Yhteyden aktivointi epäonnistui: ei kelvollisia salaisuuksia")
})

test("errorReason: empty, unlabelled, long and markup-shaped input", () => {
  const M = loadModel()
  assert.equal(M.errorReason(""), "")
  assert.equal(M.errorReason(null), "")
  assert.equal(M.errorReason("timeout expired"), "timeout expired")
  assert.equal(M.errorReason("Error: " + "x".repeat(400)).length, 160)
  assert.equal(M.errorReason("Error: <img src=x>"), "<img src=x>")
})

function member(name, log) {
  return {
    name,
    becomeMonitorOwner() { log.push(`own:${name}`) },
    scheduleRefresh() { log.push(`refresh:${name}`) },
  }
}

test("monitor hub: one owner, everyone refreshes, ownership passes on", () => {
  const M = loadModel()
  const log = []
  const a = member("a", log), b = member("b", log)
  M.joinMonitor(a)
  M.joinMonitor(b)
  M.joinMonitor(b)
  assert.deepEqual(log, ["own:a"])
  M.notifyChanged()
  assert.deepEqual(log.slice(1), ["refresh:a", "refresh:b"])
  M.leaveMonitor(a)
  assert.equal(log.at(-1), "own:b")
  M.leaveMonitor(b)
  M.notifyChanged()
  assert.equal(log.at(-1), "own:b")
})

test("monitor restart delay backs off and caps", () => {
  const M = loadModel()
  assert.deepEqual([1, 2, 3, 4, 5, 9].map((n) => M.monitorRestartDelay(n)), [5000, 10000, 20000, 40000, 60000, 60000])
})
