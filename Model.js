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

// Last "Error: ..." line from nmcli stderr, trimmed for display.
function errorReason(stderr) {
  var lines = String(stderr || "").split("\n").filter(function(l) { return l.trim() !== "" })
  var pick = ""
  for (var i = 0; i < lines.length; i++) if (/^Error:/.test(lines[i])) pick = lines[i]
  if (!pick && lines.length) pick = lines[lines.length - 1]
  pick = pick.replace(/^Error:\s*/, "").replace(/^Connection activation failed:\s*/, "")
  return pick.slice(0, MAX_REASON)
}

function indexOfUuid(rows, uuid) {
  for (var i = 0; i < rows.length; i++) if (rows[i].uuid === uuid) return i
  return -1
}
