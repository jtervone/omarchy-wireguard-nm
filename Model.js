.pragma library

var UUID_RE = /^[0-9a-fA-F-]{36}$/
var MAX_NAME = 128
var MAX_REASON = 160

// Split one line of `nmcli -t` output. nmcli escapes ':' and '\' inside
// values with a backslash.
function splitTerse(line) {
  var out = [], cur = ""
  for (var i = 0; i < line.length; i++) {
    var c = line[i]
    if (c === "\\" && i + 1 < line.length) { cur += line[i + 1]; i++; continue }
    if (c === ":") { out.push(cur); cur = ""; continue }
    cur += c
  }
  out.push(cur)
  return out
}

// Input: `nmcli -t -f UUID,TYPE,ACTIVE,STATE,NAME connection show`
function parseConnections(raw) {
  var rows = []
  var lines = String(raw || "").split("\n")
  for (var i = 0; i < lines.length && rows.length < 64; i++) {
    var line = lines[i]
    if (!line) continue
    var f = splitTerse(line)
    if (f.length < 5 || f[1] !== "wireguard" || !UUID_RE.test(f[0])) continue
    var name = f.slice(4).join(":").slice(0, MAX_NAME)
    rows.push({
      uuid: f[0],
      name: name,
      state: f[3],
      active: f[3] === "activated",
      activating: f[3] === "activating"
    })
  }
  rows.sort(function(a, b) {
    if (a.active !== b.active) return a.active ? -1 : 1
    return a.name.localeCompare(b.name)
  })
  return rows
}

// The reason nmcli gives for a failed up/down, trimmed for display. nmcli
// translates its messages, so this can't rely on the English "Error:" prefix:
// it prefers an "Error:" line, else takes the first line (nmcli prints the
// error before any "Hint:" line), and drops one leading "Word:" label.
function errorReason(stderr) {
  var lines = String(stderr || "").split("\n").map(function(l) { return l.trim() })
    .filter(function(l) { return l !== "" })
  if (!lines.length) return ""
  var pick = lines[0]
  for (var i = 0; i < lines.length; i++) if (/^Error:/.test(lines[i])) { pick = lines[i]; break }
  pick = pick.replace(/^[^\s:]{1,24}:\s+/, "").replace(/^Connection activation failed:\s*/, "")
  return pick.slice(0, MAX_REASON)
}

function indexOfUuid(rows, uuid) {
  for (var i = 0; i < rows.length; i++) if (rows[i].uuid === uuid) return i
  return -1
}

// The bar makes one widget per monitor. They share this library, so one of
// them, the owner, runs `nmcli monitor` and tells the rest when to refresh.
// A member is any object with becomeMonitorOwner() and scheduleRefresh().
var _members = []
var _owner = null

function _elect() {
  if (_owner || !_members.length) return
  _owner = _members[0]
  _owner.becomeMonitorOwner()
}

function joinMonitor(member) {
  if (_members.indexOf(member) < 0) _members.push(member)
  _elect()
}

function leaveMonitor(member) {
  var i = _members.indexOf(member)
  if (i >= 0) _members.splice(i, 1)
  if (_owner === member) { _owner = null; _elect() }
}

function notifyChanged() {
  for (var i = 0; i < _members.length; i++) _members[i].scheduleRefresh()
}

// Delay before restarting a monitor that exited: 5s, doubling, capped at 60s.
// After MAX_MONITOR_FAILURES restarts in a row without output it stops trying.
var MAX_MONITOR_FAILURES = 5
function monitorRestartDelay(failures) {
  return Math.min(5000 * Math.pow(2, Math.max(0, failures - 1)), 60000)
}
