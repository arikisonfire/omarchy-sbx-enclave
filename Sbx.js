.pragma library

// Pure helpers for sbxEnclave: agent catalog, sandbox names, sbx argument
// lists, daemon API parsing and display formatting. No QML, no state.

// ------------------------------------------------------------------ agents
// Agents of sbx 0.55 to 0.57. `secret` is the service an API key is stored
// under with `sbx secret set <service>`; `login` says how to sign in without
// one. An agent with a `kit` is not built into sbx: Launch passes that
// sandbox kit reference where the agent name goes. The kits are Docker's
// published workloads, pinned by digest and never by a tag, so a release of
// this plugin always starts the build it was tested with; a newer agent means
// a new digest in a plugin update. sbx lists such a sandbox's agent under the
// last part of the repository name (docker.io/sbx/pi is "pi"), so the id must
// be that name. A `hidden` agent gets no tile in Launch but keeps its name on
// the cards of sandboxes that already run it.
var AGENTS = [
  { id: "claude", label: "Claude Code", vendor: "Anthropic", secret: "anthropic",
    login: "No API key stored? Type /login inside Claude Code to sign in with your subscription." },
  { id: "codex", label: "Codex", vendor: "OpenAI", secret: "openai",
    login: "Store an OpenAI key, or run `sbx secret set openai --oauth` once to sign in." },
  { id: "copilot", label: "Copilot CLI", vendor: "GitHub", secret: "github",
    login: "Store a GitHub token, e.g. `sbx secret set github --command 'gh auth token'`." },
  { id: "cursor", label: "Cursor", vendor: "Cursor", secret: "cursor",
    login: "Store a Cursor API key, or sign in when Cursor asks on first start." },
  { id: "devin", label: "Devin", vendor: "Cognition", secret: "devin",
    login: "Sign in when Devin asks on first start; the proxy keeps the login." },
  { id: "docker-agent", label: "Docker Agent", vendor: "Docker", secret: "",
    login: "Uses the provider keys you store (openai, anthropic, google, …)." },
  { id: "droid", label: "Droid", vendor: "Factory", secret: "droid",
    login: "Store a Factory API key, or sign in when Droid asks on first start." },
  // Docker deprecated Gemini CLI in favour of Antigravity; sbx 0.54 still runs
  // "gemini" from Docker's Gemini kit, so existing sandboxes keep working.
  { id: "gemini", label: "Gemini CLI", vendor: "Google", secret: "google", hidden: true,
    login: "Store a Google API key, or sign in with your Google account when asked." },
  // Antigravity 1.5.27
  { id: "antigravity", label: "Antigravity", vendor: "Google", secret: "google",
    kit: "docker.io/sbx/antigravity@sha256:290ec6402a9c04e2545930ae9bb1405ad6540ad8819d2cd58098d41152e95ba7",
    login: "Docker's Antigravity kit, the successor of Gemini CLI. Store a Gemini API key under google, or skip the google credential when sbx asks and sign in with your Google account." },
  // Hermes Agent 1.0.0
  { id: "hermes-agent", label: "Hermes", vendor: "Nous Research", secret: "",
    kit: "docker.io/sbx/hermes-agent@sha256:872558a90bf5cc8b85f2889c4264da0d108f435002f36c5a3bfa33fc29c0de60",
    login: "Docker's Hermes kit. Store a key for this sandbox only (`sbx secret set anthropic --sandbox <name>`; OpenAI, OpenRouter and Copilot work too) and approve it when sbx asks on first launch. Messengers such as Telegram are not in the image." },
  { id: "kiro", label: "Kiro", vendor: "AWS", secret: "",
    login: "Sign in once with the device flow: `sbx run kiro --name <name> -- login --use-device-flow`." },
  { id: "opencode", label: "OpenCode", vendor: "Open source", secret: "",
    login: "Uses the provider keys you store (openai, anthropic, google, groq, …)." },
  // Pi 1.8.0
  { id: "pi", label: "Pi", vendor: "Earendil", secret: "",
    kit: "docker.io/sbx/pi@sha256:0422bd750aed73a0b3a82ff6720368dbe34b10690bcb145f4f9ab80619304ed1",
    login: "Docker's Pi kit. Store an Anthropic API key, or mount a folder with your own models.json (other providers, local models) and set PI_CODING_AGENT_DIR to it." },
  { id: "shell", label: "Shell", vendor: "No agent", secret: "",
    login: "A Bash login shell with its own Docker, for manual work and testing." }
]

function agent(id) {
  for (var i = 0; i < AGENTS.length; i++) if (AGENTS[i].id === id) return AGENTS[i]
  return { id: String(id || ""), label: String(id || "agent"), vendor: "", secret: "", login: "" }
}

// The agents Launch offers a tile for.
function launchAgents() {
  return AGENTS.filter(function(a) { return !a.hidden })
}

// What sbx takes for the agent: a built-in agent's name, or the reference of
// the sandbox kit that brings the agent.
function agentRef(id) {
  var a = agent(id)
  return a.kit ? a.kit : String(id || "")
}

// ------------------------------------------------------------------ text from outside
// The most the popup builds rows for. What sbx and its daemon list can grow
// without end (an agent alone decides how many hosts it asks for), and every
// row is a set of items in the desktop shell's own process.
var MAX_APPROVALS = 50
var MAX_CARDS = 60
var MAX_ROWS = 200

// Text from outside for one line on the screen: control characters, and the
// marks that hide text or turn its reading direction around, become a space;
// what is longer than max ends in "…".
function oneLine(text, max) {
  var limit = max || 300
  var s = String(text === undefined || text === null ? "" : text)
  // first cut, so that a huge text is not walked as a whole
  if (s.length > limit * 4) s = s.slice(0, limit * 4)
  s = s.replace(/[\u0000-\u001f\u007f-\u009f\u00ad\u061c\u200b-\u200f\u2028-\u202e\u2060-\u206f\ufeff\s]+/g, " ").trim()
  return s.length > limit ? s.slice(0, limit - 1) + "…" : s
}

// ------------------------------------------------------------------ names
var MAX_NAME = 63

// A name for a new sandbox (sbx 0.57): 2 to 63 letters, digits, hyphens and
// periods; every part between periods starts and ends with a letter or a
// digit; "default" is reserved.
function nameProblem(name) {
  var n = String(name || "")
  if (n === "") return ""
  if (n.length < 2) return "At least two characters"
  if (n.length > MAX_NAME) return "At most " + MAX_NAME + " characters"
  if (!/^[A-Za-z0-9]/.test(n)) return "Start with a letter or a digit"
  if (!/^[A-Za-z0-9.-]+$/.test(n)) return "Only letters, digits, hyphens and periods"
  if (/[.-]$/.test(n)) return "End with a letter or a digit"
  if (/\.[.-]|-\./.test(n)) return "A letter or a digit on both sides of a period"
  if (n.toLowerCase() === "default") return "\"default\" is reserved"
  return ""
}

// The name of a sandbox that exists, as far as handing it to sbx as an
// argument goes: earlier versions of sbx took names nameProblem refuses.
function isSandboxName(name) {
  return /^[A-Za-z0-9][A-Za-z0-9._-]*$/.test(String(name || ""))
}

// The names in the protectedSandboxes setting: a text with commas,
// semicolons or spaces between them, or a JSON list. A name holds none of
// these, so every reading of the text protects at least what was meant.
function nameList(value) {
  var text = value instanceof Array ? value.map(String).join(",") : String(value === undefined || value === null ? "" : value)
  var out = []
  text.split(/[,;\s]+/).forEach(function(n) { if (n !== "" && out.indexOf(n) < 0) out.push(n) })
  return out
}

function baseName(path) {
  var p = String(path || "").replace(/\/+$/, "")
  var i = p.lastIndexOf("/")
  return i >= 0 ? p.substr(i + 1) : p
}

// A path without trailing slashes ("/" stays "/").
function cleanPath(path) {
  var p = String(path || "")
  return p.replace(/\/+$/, "") || (p.charAt(0) === "/" ? "/" : "")
}

// "~" and "~/…" as the home folder.
function expandHome(path, home) {
  var p = String(path || "")
  return home && /^~(\/|$)/.test(p) ? home + p.substr(1) : p
}

// sbx names a sandbox <agent>-<workdir>; spell that out as a name it takes
// (nameProblem), so the name the plugin shows is the one sbx will use. Accents
// are dropped rather than the whole letter ("Ärger" → "Arger").
function defaultName(agentId, path) {
  var a = String(agentId || "shell")
  var base = baseName(path).normalize("NFD").replace(/[̀-ͯ]/g, "")
    .replace(/[^A-Za-z0-9.-]+/g, "-").replace(/-+/g, "-").replace(/-?\.[.-]*/g, ".")
    .replace(/^[-.]+/, "").slice(0, MAX_NAME - a.length - 1).replace(/[-.]+$/, "")
  return base ? a + "-" + base : a
}

// The folder a sandbox works in, "" when it has none.
function primaryFolder(sandbox) {
  var w = sandbox && sandbox.workspaces || []
  return w.length ? cleanPath(splitMount(w[0]).path) : ""
}

function findSandbox(sandboxes, name) {
  var list = sandboxes || []
  for (var i = 0; i < list.length; i++) if (list[i].name === name) return list[i]
  return null
}

// The name for a sandbox in a folder when you type none: the default name, or
// that name with -2, -3, … while it belongs to a sandbox of another folder.
// ~/Work/api and ~/Clients/api would both be claude-api otherwise, and
// `sbx run --name claude-api` opens whichever project came first. folders:
// the folder as typed and, for one reached through a link, the real one.
function launchName(agentId, folders, sandboxes) {
  var base = defaultName(agentId, folders[0])
  for (var i = 1; i <= MAX_ROWS; i++) {
    var tail = i === 1 ? "" : "-" + i
    var name = base.slice(0, MAX_NAME - tail.length).replace(/[-.]+$/, "") + tail
    var other = findSandbox(sandboxes, name)
    if (!other || folders.indexOf(primaryFolder(other)) >= 0) return name
  }
  return base
}

// Why sbx cannot take a folder ("" when it can): it reads "/a:/b" as folder
// /a, mounted at /b inside.
function folderProblem(path) {
  return String(path || "").indexOf(":") >= 0
    ? "sbx reads the colon in this folder's name as \"folder:place inside\", so it cannot be used." : ""
}

// Whether a folder is your home, or holds it: then the agent gets your keys,
// browser profiles and every other project with it.
function holdsHome(path, home) {
  var p = cleanPath(path)
  var h = cleanPath(home)
  return p !== "" && h !== "" && (p === h || p === "/" || h.indexOf(p + "/") === 0)
}

// A port to publish: [[HOST_IP:]HOST_PORT:]SANDBOX_PORT[/PROTOCOL].
function portProblem(spec) {
  var m = /^(?:(?:(?:\d{1,3}(?:\.\d{1,3}){3}|\[[0-9A-Fa-f:.]+\]):)?(\d{1,5}):)?(\d{1,5})(?:\/(?:tcp|udp)[46]?)?$/.exec(String(spec || ""))
  if (!m) return "Use a port like 3000 or 8080:3000 ([[HOST_IP:]HOST_PORT:]SANDBOX_PORT[/PROTOCOL])"
  function ok(p) { return p === undefined || (Number(p) >= 1 && Number(p) <= 65535) }
  return ok(m[1]) && ok(m[2]) ? "" : "Ports go from 1 to 65535"
}

// Only stable releases count. A prefix like "0.55" in a development build
// or a malformed reply is not evidence that the fixes are present.
function releaseVersion(version) {
  if (typeof version !== "string" || version.length > 64) return null
  return /^v?(0|[1-9]\d{0,5})\.(0|[1-9]\d{0,5})(?:\.(?:0|[1-9]\d{0,5}))?(?:\+[\w-]+(?:\.[\w-]+)*)?$/.exec(version)
}

function versionAtLeast(version, major, minor) {
  var m = releaseVersion(version)
  return m !== null && (Number(m[1]) > major || (Number(m[1]) === major && Number(m[2]) >= minor))
}

// Check both sides: the CLI handles workspace copies, the daemon handles
// credentials for kits. An unverified version must not unlock either path.
function tooOld(client, server) {
  var cli = versionAtLeast(client, 0, 55)
  if (cli && versionAtLeast(server, 0, 55)) return ""
  var found = cli ? server : client
  var why = !releaseVersion(found) ? (cli ? "daemon" : "CLI") + " version unknown; check Setup"
    : cli ? "daemon is still " + found + "; check Setup" : "yours is " + found
  return "sbx 0.55 or newer (" + why + ")"
}

// A plain run can reopen an existing sandbox, and exec starts a stopped one,
// as publishing a port does. None of them has to name its saved kits, clone
// or mounts. The dashboard opens sandboxes too: `sbx tui`, or `sbx` without a
// verb. argv: what follows `sbx`.
function needsVersion(argv) {
  var verb = argv[0]
  return !verb || ["run", "create", "exec", "attach", "start", "cp", "kit", "mount", "tui"].indexOf(verb) >= 0
    || (verb === "port" && argv[1] === "publish") || (verb === "ports" && argv.indexOf("--publish") >= 0)
}

// sbx 0.57 announces the end of `sbx ports` and brings `sbx port publish`.
function portPublishArgs(name, spec, version) {
  return versionAtLeast(version, 0, 57) ? ["port", "publish", "--", name, spec] : ["ports", "--publish", spec, "--", name]
}

// ------------------------------------------------------------------ commands
// spec: { agent, path, extra: [{ path, ro }], name, clone, cpus, memory,
//         ports: [], env: [], envFiles: [], template, pull, skills, mcp: [],
//         kits: [], deny: [] }
// verb: "run" (attach in a terminal) or "create" (background)
function launchArgs(spec, verb) {
  var s = spec || {}
  var a = [verb === "create" ? "create" : "run"]
  if (s.name) a.push("--name", s.name)
  if (s.clone) a.push("--clone")
  if (Number(s.cpus) > 0) a.push("--cpus", String(Math.round(Number(s.cpus))))
  if (s.memory) a.push("--memory", String(s.memory))
  each(s.ports, function(p) { a.push("--publish", p) })
  each(s.env, function(e) { a.push("--env", e) })
  each(s.envFiles, function(f) { a.push("--env-file", f) })
  if (s.template) a.push("--template", s.template)
  if (s.pull && s.pull !== "always") a.push("--pull", s.pull)
  if (s.skills) a.push("--skills", s.skills)
  if (s.mcp && s.mcp.length) a.push("--static-mcp", s.mcp.join(","))
  each(s.kits, function(k) { a.push("--kit", k) })
  each(s.deny, function(d) { a.push("--deny-network", d) })
  a.push(agentRef(s.agent || "claude"))
  if (s.path) a.push(s.path)
  each(s.extra, function(x) { if (x && x.path) a.push(x.path + (x.ro ? ":ro" : "")) })
  return a
}

// Window class for an agent's terminal, so window switchers can tell agents
// apart (org.omarchy.sbx.claude, org.omarchy.sbx.codex, ...). Shells and
// unknown ids keep omarchy-launch-tui's default (org.omarchy.sbx).
function terminalAppId(agentId) {
  var a = String(agentId || "")
  if (a === "" || a === "shell" || !/^[a-z0-9-]+$/.test(a)) return ""
  return "org.omarchy.sbx." + a
}

function each(list, fn) {
  if (!list) return
  for (var i = 0; i < list.length; i++) {
    var v = list[i]
    if (v !== undefined && v !== null && String(v) !== "") fn(typeof v === "string" ? v.trim() : v)
  }
}

// Display form of an argv: words with shell metacharacters get single quotes.
function shellWord(w) {
  var s = String(w)
  if (s !== "" && /^[A-Za-z0-9_@%+=:,./-]+$/.test(s)) return s
  return "'" + s.replace(/'/g, "'\\''") + "'"
}

function commandLine(argv, bin) {
  return [bin || "sbx"].concat(argv || []).map(shellWord).join(" ")
}

// Puts a text on the clipboard (for Quickshell.execDetached). The text goes
// in through the environment, which only this user's programs can read:
// wl-copy stays around for as long as it holds the clipboard, and every
// account on the computer can list its arguments. The type is given, or
// wl-copy would guess one from the text.
function copyJob(text) {
  return {
    command: ["bash", "-c", "printf %s \"$SBX_ENCLAVE_COPY\" | env -u SBX_ENCLAVE_COPY wl-copy --type text/plain"],
    environment: { SBX_ENCLAVE_COPY: String(text) }
  }
}

// The short name when sbx sits in a standard PATH folder (window titles and
// app ids then read "sbx"), else the full path.
function binName(path) {
  var p = String(path || "")
  return /^\/usr(\/local)?\/bin\/sbx$/.test(p) || p === "" ? "sbx" : p
}

// The line of an error text that says what went wrong: the first one marked
// as an error, without the mark. sbx prints warnings before it ("warning: sbx
// ports is deprecated …", "WARN: sentinel connection unavailable …").
function errorLine(text) {
  var s = String(text || "")
  // the error comes last, so of a very long text the end counts
  var lines = s.slice(-65536).split("\n").map(function(l) { return oneLine(l, 400) }).filter(function(l) { return l !== "" })
  var mark = /^(error|fatal):\s*/i
  var marked = lines.filter(function(l) { return mark.test(l) })
  if (marked.length) return marked[0].replace(mark, "")
  var plain = lines.filter(function(l) { return !/^warn(ing)?\b/i.test(l) })
  return plain.length ? plain[0] : lines.length ? lines[0] : ""
}

// The daemon refuses most requests until you sign in to Docker; its error
// then reads "user is not authenticated to Docker: …" (sbx 0.45 to 0.47).
function signedOut(message) {
  return /not authenticated to docker|not signed in to docker|sign in to docker/i.test(String(message || ""))
}

// What a sandbox status means for the light: "running", "stopped", "busy"
// (on its way somewhere: starting, stopping, …) or "alert" (anything else,
// e.g. an error). The API has only shown running and stopped so far.
function statusKind(status) {
  var s = String(status || "").toLowerCase()
  if (s === "running") return "running"
  if (s === "stopped" || s === "") return "stopped"
  if (/^(start|stop|creat|remov|restart|pausing|resum|boot|provision|initiali[sz]|pending)/.test(s)) return "busy"
  return "alert"
}

// ------------------------------------------------------------------ CLI JSON
// What SbxService.batch() read, per call { ok, json, error }. The replies are
// on stdout and the error texts on stderr, both with a separator line after
// each call; the one on stderr holds the call's exit code. json is null for a
// call with nothing to list (sbx prints null for some empty lists). A reply
// that is missing, cut or no JSON is not ok and error says why, so that no
// tab takes a failure for "none". `sbx diagnose` fails when a check does and
// still prints its report, so a reply counts whatever the exit code, unless
// it is an error message itself.
function batchReplies(out, err, exitCode, count) {
  var outs = String(out || "").split("\n\x1e\n")
  var errs = String(err || "").split(/\n\x1e(\d*)\n/)
  var late = exitCode === 124 || exitCode === 137
  var list = []
  for (var i = 0; i < count; i++) {
    var text = outs[i] === undefined ? "" : outs[i]
    var code = errs[2 * i + 1]
    var json = null
    var ok = true
    var why = ""
    try { json = JSON.parse(text) } catch (e) { ok = text.trim() === "" && code === "0" }
    if (json !== null && typeof json !== "object") ok = false
    if (ok && json && code && code !== "0") why = [json.error, json.message].filter(function(m) { return typeof m === "string" && m !== "" })[0] || ""
    if (why !== "") ok = false
    else if (!ok) why = errs[2 * i] || ""
    list.push(ok ? { ok: true, json: json, error: "" }
      : { ok: false, json: null, error: late && !code ? "sbx did not answer in time" : errorLine(why) || "sbx gave no readable answer" })
  }
  return list
}

// What became of the request to remove a sandbox (SbxService.remove): `out`
// is the daemon's reply and, on a line of its own, the HTTP status; exitCode
// is curl's, 0 for a whole reply.
//   removed  it is gone, and the secrets stored for it alone with it
//   gone     there was no sandbox of that name any more
//   kept     the daemon refused: it runs or is in use, something else holds
//            it, or the name belongs to another sandbox by now
//   failed   the daemon says why it could not
//   lost     no whole answer: it may be gone or not, the next list shows it
// Only an answer that says so counts as removed or gone; a 404 that does not
// name the sandbox comes from a daemon that has no such request.
function removeReply(out, exitCode) {
  var text = String(out || "")
  var m = exitCode === 0 ? /\n([1-5]\d\d)\n?$/.exec(text) : null
  if (!m) return { how: "lost", why: exitCode === 28 || exitCode === 124 || exitCode === 137
    ? "the daemon did not answer in time" : "the daemon did not answer" }
  var body = null
  try { body = JSON.parse(text.slice(0, m.index)) } catch (e) { /* no JSON */ }
  var said = body && typeof body === "object"
    ? oneLine([body.message, body.error].filter(function(t) { return typeof t === "string" && t !== "" })[0]) : ""
  if (m[1].charAt(0) === "2") return { how: "removed", why: "" }
  if (m[1] === "404" && /^sandbox .*not found/i.test(said)) return { how: "gone", why: said }
  if (m[1] === "409") return { how: "kept", why: said === "" || /running or in use/i.test(said) ? "it runs or is in use" : said }
  return { how: "failed", why: said || "the daemon answered with HTTP " + m[1] }
}

// Some sbx commands can do more than they were asked for, and sbx has no option
// against it. For those: what sbx has to say right before (SbxService.checked),
// else null.
//   ask   the sbx command that tells, fixed words only
//   want  the jq test for its output, read with -s; $name is `name`
//   why   what to say when the test fails or there is nothing to test
//
// --force says yes to every question, also to "Restart now?", which sbx asks
// when the daemon that runs is not of its own build, as after an update. The
// restart stops every running sandbox, the protected ones too. Measured with
// sbx 0.57.0: any difference in version, revision or build does it, a newer
// daemon as well; `secret rm` does not look at it.
//
// `secret rm --registry` alone removes sbx's own sign-in to a registry or the
// one every sandbox gets, whichever there is. secretRemoveArgs hands it out
// for sbx's own, by a list that may be minutes old.
function precheck(argv) {
  if (argv.indexOf("--force") < 0) return null
  if (argv[0] !== "secret") return { ask: "version --json", name: "",
    want: 'length == 1 and (.[0] | (.client.version | type == "string" and . != "") and ([.client, .server] | map([.version, .revision, .build_id]) | .[0] == .[1]))',
    why: "sbx and its daemon may not be the same build: sbx would then restart the daemon for this and stop every running sandbox. Restart it in Setup first" }
  var i = argv.indexOf("--registry")
  if (i < 0 || argv.indexOf("--sandbox") >= 0 || argv.indexOf("--all-sandboxes") >= 0) return null
  return { ask: "secret ls --json", name: String(argv[i + 1]),
    want: 'length == 1 and (.[0].secrets | type == "array" and all(.[]; (.type == "registry" and .scope == "global" and .name == $name) | not))',
    why: "every sandbox may use this sign-in by now. Look at the list again" }
}

// `sbx template ls --json`: { images: [...] } up to sbx 0.47, a plain list of
// images in sbx 0.54.
function templateList(json) {
  if (json instanceof Array) return json
  return json && json.images instanceof Array ? json.images : []
}

// `sbx mcp ls --json`: { servers: [...], gateway: {...} } up to sbx 0.47; in
// sbx 0.54 a plain list of servers in which every server names its gateway.
function mcpList(json) {
  var list = json instanceof Array
  var servers = list ? json : (json && json.servers instanceof Array ? json.servers : [])
  var gateway = !list && json && json.gateway ? json.gateway : null
  for (var i = 0; !gateway && i < servers.length; i++) if (servers[i] && servers[i].gateway) gateway = servers[i].gateway
  return { servers: servers, gateway: gateway }
}

// `sbx policy log --json`: { blocked_hosts, allowed_hosts } with rows of
// { host, vm_name, count_since, last_seen } up to sbx 0.47; in sbx 0.54
// { blocked, allowed } with { host, sandbox_id, count, last_seen }. Rows come
// back in the first shape, with the host fit for the screen and whether it is
// one plain host (isPlainHost, judged as it came).
function policyActivity(json) {
  var j = json && !(json instanceof Array) ? json : {}
  function rows(list) {
    if (!(list instanceof Array)) return []
    return list.filter(function(r) { return r && typeof r === "object" }).slice(0, MAX_ROWS).map(function(r) {
      return {
        host: oneLine(r.host),
        plain: isPlainHost(r.host),
        vm_name: oneLine(r.vm_name !== undefined ? r.vm_name : r.sandbox_id, 100),
        count_since: r.count_since !== undefined ? r.count_since : (r.count !== undefined ? r.count : ""),
        last_seen: r.last_seen || ""
      }
    })
  }
  return { blocked: rows(j.blocked_hosts instanceof Array ? j.blocked_hosts : j.blocked),
           allowed: rows(j.allowed_hosts instanceof Array ? j.allowed_hosts : j.allowed) }
}

// ------------------------------------------------------------------ daemon API
// GET /sandbox (sandboxd API 0.36) in the shape of `sbx ls --json`: the
// workspace and its additional folders become "path" and "path:ro" strings.
function sandboxFromApi(s) {
  var o = s || {}
  var ws = []
  if (o.workspace) ws.push(String(o.workspace))
  var more = o.additional_workspaces instanceof Array ? o.additional_workspaces : []
  for (var i = 0; i < more.length; i++)
    if (more[i] && more[i].dir) ws.push(String(more[i].dir) + (more[i].read_only ? ":ro" : ""))
  return { name: String(o.name || ""), id: String(o.id || ""), agent: String(o.agent || ""), status: String(o.status || ""),
           created_at: o.created_at || "", last_used_at: o.last_used_at || "", workspaces: ws,
           ports: o.ports instanceof Array ? o.ports.map(portText) : [] }
}

// A published port as `sbx ls` prints it ("127.0.0.1:8080->3000/tcp4"). The
// API's own form is not documented yet; an unknown object is spelled out.
function portText(p) {
  if (typeof p === "string") return p
  if (!p || typeof p !== "object") return String(p)
  var inner = p.sandbox_port !== undefined ? p.sandbox_port : p.container_port
  if (p.host_port !== undefined && inner !== undefined)
    return (p.host_ip ? p.host_ip + ":" : "") + p.host_port + "->" + inner + (p.protocol ? "/" + p.protocol : "")
  return Object.keys(p).map(function(k) { return k + "=" + p[k] }).join(" ")
}

// GET /user-prompts streams NDJSON: {"action":"requested","prompt":{…}} per
// waiting request, then {"action":"synced"}, then live changes (any other
// action drops the prompt). SbxService.api() reads only so much of it and
// adds {"action":"cut"} when more was to come. An agent decides how many
// requests there are and what they say.
// Returns { list, total, cut }, or null when the stream ended before "synced"
// (keep the last list then). list holds at most MAX_APPROVALS requests as
// { id, sandbox, title, plain, detail, options: [{ id, label }] }, texts fit
// for the screen; plain says whether the title is one plain host
// (isPlainHost, judged as it came).
function parsePromptStream(text) {
  var waiting = new Map()
  var synced = false
  var cut = false
  var lines = String(text || "").split("\n")
  for (var i = 0; i < lines.length; i++) {
    if (lines[i] === "") continue
    var ev = null
    try { ev = JSON.parse(lines[i]) } catch (e) { continue }
    if (!ev) continue
    if (ev.action === "synced") { synced = true; continue }
    if (ev.action === "cut") { cut = true; continue }
    var p = ev.prompt
    if (!p || !p.id) continue
    if (ev.action === "requested") waiting.set(String(p.id), p)
    else waiting.delete(String(p.id))
  }
  if (!synced && !cut) return null
  var shown = shareOut(Array.from(waiting.values()), MAX_APPROVALS, function(p) { return String(p.sandbox_name || "") })
  return { total: waiting.size, cut: cut, list: shown.map(function(p) {
    var options = (p.options instanceof Array ? p.options : []).slice(0, 6).map(function(o) {
      var id = String(o && o.id || "")
      return { id: id, label: oneLine(o && o.label || id, 40) }
    }).filter(function(o) { return o.id !== "" })
    return { id: String(p.id), sandbox: oneLine(p.sandbox_name, 100), title: oneLine(p.title), plain: isPlainHost(p.title),
             detail: oneLine(p.detail), options: options }
  }) }
}

// At most max of the items in their order, shared out between the groups
// keyOf puts them in: a sandbox that floods the list does not push the
// others' requests out of it.
function shareOut(items, max, keyOf) {
  if (items.length <= max) return items
  var groups = new Map()
  items.forEach(function(item, i) {
    var key = keyOf(item)
    if (!groups.has(key)) groups.set(key, [])
    groups.get(key).push(i)
  })
  var lists = Array.from(groups.values())
  var picked = []
  for (var depth = 0; picked.length < max; depth++)
    for (var g = 0; g < lists.length && picked.length < max; g++)
      if (depth < lists[g].length) picked.push(lists[g][depth])
  return picked.sort(function(a, b) { return a - b }).map(function(i) { return items[i] })
}

// ------------------------------------------------------------------ format
function prettyPath(path, home) {
  var p = String(path || "")
  if (home && (p === home || p.indexOf(home + "/") === 0)) return "~" + p.substr(home.length)
  return p
}

// "/usr/share/omarchy:ro" → { path, ro }
function splitMount(spec) {
  var s = String(spec || "")
  if (/:ro$/.test(s)) return { path: s.slice(0, -3), ro: true }
  if (/:rw$/.test(s)) return { path: s.slice(0, -3), ro: false }
  return { path: s, ro: false }
}

function ago(iso, nowMs) {
  var t = Date.parse(iso)
  if (!isFinite(t)) return ""
  var s = Math.max(0, Math.round(((nowMs || Date.now()) - t) / 1000))
  if (s < 60) return "just now"
  if (s < 3600) return Math.round(s / 60) + "m ago"
  if (s < 86400) return Math.round(s / 3600) + "h ago"
  return Math.round(s / 86400) + "d ago"
}

// "14:05", or "Dec 21 14:05" for another day.
function clock(iso, nowMs) {
  var d = new Date(Date.parse(iso))
  if (!isFinite(d.getTime())) return ""
  function two(n) { return (n < 10 ? "0" : "") + n }
  var months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
  var today = new Date(nowMs || Date.now()).toDateString() === d.toDateString()
  return (today ? "" : months[d.getMonth()] + " " + d.getDate() + " ") + two(d.getHours()) + ":" + two(d.getMinutes())
}

function bytes(n) {
  var v = Number(n)
  if (!isFinite(v) || v <= 0) return ""
  var units = ["B", "KB", "MB", "GB", "TB"]
  var i = 0
  while (v >= 1000 && i < units.length - 1) { v /= 1000; i++ }
  return (v >= 100 || i === 0 ? Math.round(v) : v.toFixed(1)) + " " + units[i]
}

// "api.anthropic.com:443" → "api.anthropic.com" (443 is the default)
function host(h) {
  return String(h || "").replace(/:443$/, "")
}

// One concrete host as the proxy reports it: a DNS name or an IPv4 address,
// or an IPv6 address in brackets, each with an optional port. The hosts in
// approvals and in the policy log come from what an agent tried to reach,
// so they are untrusted. sbx reads a rule's resource as a comma separated
// list of patterns ("a.example,**" would also allow every host), so a
// one-click Allow or Block is only offered for plain hosts: no wildcards,
// commas, CIDR, spaces or a leading "-".
function isPlainHost(h) {
  var s = String(h || "")
  if (s.length === 0 || s.length > 300) return false
  if (/^\[[0-9A-Fa-f:.]+\](:\d{1,5})?$/.test(s)) return true
  return /^[A-Za-z0-9_](?:[A-Za-z0-9_-]{0,62})(?:\.[A-Za-z0-9_](?:[A-Za-z0-9_-]{0,62}))*\.?(:\d{1,5})?$/.test(s)
}

// The resource for a rule that blocks one plain host: without the default
// ":443", except for an IPv6 address, which sbx takes only with its port.
// Only for blocking: a rule without a port covers every port of the host, so
// Allow keeps the host as it was asked for.
function ruleHost(h) {
  var s = String(h || "")
  return s.charAt(0) === "[" ? s : host(s)
}

// "a.example:443" or "[::1]:443" → { host, port }, port "" when none is given.
function splitPort(text) {
  var s = String(text || "").trim().toLowerCase()
  var m = /^\[([^\]]*)\](?::(\d+))?$/.exec(s) || /^([^:]*)(?::(\d+))?$/.exec(s)
  return m ? { host: m[1].replace(/\.$/, ""), port: m[2] || "" } : { host: s, port: "" }
}

function ipv4(text) {
  var m = /^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/.exec(text)
  if (!m || m.slice(1).some(function(n) { return Number(n) > 255 })) return -1
  return ((Number(m[1]) * 256 + Number(m[2])) * 256 + Number(m[3])) * 256 + Number(m[4])
}

// Whether a rule's pattern covers a plain host, as Docker's reference for
// network rules has it: a name covers itself, "*.x" one label before x,
// "**.x" any number of them, an IPv4 range its addresses, each on every port
// unless the pattern names one.
function patternCovers(pattern, plainHost) {
  var p = splitPort(pattern)
  var h = splitPort(plainHost)
  if (p.port !== "" && p.port !== h.port) return false
  var range = /^(.+)\/(\d{1,2})$/.exec(p.host)
  if (range) {
    var net = ipv4(range[1])
    var ip = ipv4(h.host)
    var size = Math.pow(2, 32 - Number(range[2]))
    return net >= 0 && ip >= 0 && size >= 1 && Math.floor(net / size) === Math.floor(ip / size)
  }
  var want = p.host.split(".")
  var have = h.host.split(".")
  var i = 0, j = 0, star = -1, mark = 0      // the last "**", and what it covers so far
  while (j < have.length) {
    if (want[i] === "**") { star = i++; mark = ++j }
    else if (i < want.length && (want[i] === "*" || want[i] === have[j])) { i++; j++ }
    else if (star >= 0) { i = star + 1; j = ++mark }
    else return false
  }
  return i === want.length
}

// The deny rule that keeps a plain host blocked for a sandbox ("" = for every
// sandbox), or null. sbx lets a deny win over any allow, so an allow rule for
// such a host changes nothing. Rules about single HTTP methods and paths
// block only those.
function denyRuleFor(rules, plainHost, sandbox) {
  var list = rules || []
  for (var i = 0; i < list.length; i++) {
    var r = list[i] || {}
    if (r.decision !== "deny" || r.resource_type !== "network" || !(r.resources instanceof Array)) continue
    if (r.status !== undefined && r.status !== "active") continue
    if (r.actions instanceof Array && !r.actions.some(function(a) { return /connect/.test(String(a)) })) continue
    var scope = String(r.applies_to || "all")
    if (scope !== "all" && scope !== "global" && scope !== "sandbox:" + sandbox) continue
    if (r.resources.some(function(p) { return patternCovers(p, plainHost) })) return r
  }
  return null
}

// `sbx policy rm network` looks in the global policy unless --sandbox names
// the one sandbox a rule applies to ("sandbox:<name>"), so without it a
// sandbox's rule (Block on a request, an approved request, a rule added for
// one sandbox) is never found. null when the rule has no id or its scope is
// not a sandbox name.
function ruleRemoveArgs(rule) {
  var r = rule || {}
  var id = String(r.id || "")
  if (id === "") return null
  var argv = ["policy", "rm", "network"]
  var scope = String(r.applies_to || "")
  if (scope.indexOf("sandbox:") === 0) {
    var name = scope.slice("sandbox:".length)
    if (!isSandboxName(name)) return null
    argv.push("--sandbox", name)
  }
  return argv.concat(["--id", id, "--force"])
}

// sbx names a rule you add after its id ("893ffe03-cf75-…") and one made by
// answering a request after the request ("approval:50e455ee-…"). Such a
// name says nothing, so the rule is shown by its hosts instead; the defaults
// drop their "default-" prefix and kits keep their name. (instanceof, not
// Array.isArray: a list that reaches a delegate as modelData is a QML
// sequence, which Array.isArray rejects.)
function ruleShowsHosts(rule) {
  var r = rule || {}
  var name = String(r.name || "")
  return r.resources instanceof Array && r.resources.length > 0
    && (name === "" || /^([a-z]+:)?[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(name))
}

// Several outside texts in one line, each cleaned as above, with the spacing
// of sep between them; empty ones are left out.
function joined(list, sep, max) {
  var limit = max || 300
  var s = (list || []).map(function(t) { return oneLine(t) }).filter(function(t) { return t !== "" }).join(sep)
  return s.length > limit ? s.slice(0, limit - 1) + "…" : s
}

// Hosts with their port: "a.example:443" and "a.example" are different rules.
function ruleTitle(rule) {
  var r = rule || {}
  if (ruleShowsHosts(r)) return oneLine(r.resources.slice(0, 20).join(", "))
  return oneLine(String(r.name || r.id || "").replace(/^default-/, ""))
}

// ------------------------------------------------------------------ secrets
// `sbx secret ls --json` lists { scope, type, name, secret } (measured with
// sbx 0.57). scope is "global" (every sandbox gets it), "host-only" (a
// registry sign-in that only sbx itself uses) or the bare name of the one
// sandbox that gets it; type is "service" or "registry". Several rows may
// have the same name in different scopes.

// Whose secret it is: "global", "host-only" or "sandbox:<name>"; "" when the
// scope is not clear, as with a sandbox that is itself called "global".
function secretScope(secret, sandboxes) {
  var scope = String(secret && secret.scope || "")
  if (scope === "global" || scope === "host-only") return findSandbox(sandboxes, scope) ? "" : scope
  var name = scope.replace(/^sandbox:/, "")
  return isSandboxName(name) ? "sandbox:" + name : ""
}

// Tells the rows apart: a removal, its question and its row go by this.
function secretKey(secret) {
  var s = secret || {}
  return [s.type, s.scope, s.name].map(function(v) { return String(v || "") }).join("/")
}

// The command that removes this one secret, or null when no command removes
// it alone. Without --sandbox, `sbx secret rm github` removes the global
// secret, whatever row was meant.
function secretRemoveArgs(secret, secrets, sandboxes) {
  var s = secret || {}
  var name = String(s.name || "")
  var scope = secretScope(s, sandboxes)
  if (name === "" || name.charAt(0) === "-" || scope === "") return null
  // two rows that read the same: one is a sandbox's that is called "global"
  if ((secrets || []).filter(function(o) { return secretKey(o) === secretKey(s) }).length > 1) return null
  var argv = ["secret", "rm", "--force"]
  var sandbox = scope.indexOf("sandbox:") === 0 ? scope.slice("sandbox:".length) : ""
  if (s.type === "registry") {
    if (sandbox !== "") argv.push("--sandbox", sandbox)
    else if (scope === "global") argv.push("--all-sandboxes")
    // the plain form takes the sandboxes' sign-in to this registry with it
    else if ((secrets || []).some(function(o) { return o && o.type === "registry" && o.scope === "global" && o.name === name })) return null
    return argv.concat(["--registry", name])
  }
  if (s.type !== "service" || scope === "host-only") return null
  if (sandbox !== "") argv.push("--sandbox", sandbox)
  return argv.concat(["--", name])
}

// Who loses it: "every sandbox", "my-box" or "sbx itself".
function secretOwner(secret, sandboxes) {
  var scope = secretScope(secret, sandboxes)
  return scope === "global" ? "every sandbox" : scope === "host-only" ? "sbx itself" : scope.replace(/^sandbox:/, "")
}

// How it is stored: sbx says "(stored)" or "(oauth configured)", but for a
// registry it prints the first characters of the value. Those are not shown.
function secretState(secret) {
  var text = oneLine(secret && secret.secret, 60)
  return text === "" || /^\([^()]*\)$/.test(text) ? text : "(stored)"
}

// Whether a sandbox of this name gets a stored key for a service.
function hasSecret(secrets, service, sandboxName, sandboxes) {
  return (secrets || []).some(function(s) {
    if (!s || s.name !== service || s.type === "registry") return false
    var scope = secretScope(s, sandboxes)
    return scope === "global" || (sandboxName !== "" && scope === "sandbox:" + sandboxName)
  })
}

function escapeHtml(s) {
  return String(s || "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
}

// Turns bare http(s) URLs in plain sbx output into clickable links for a
// Text.StyledText; everything else is escaped so stray "<"/"&" in sbx's own
// messages can't break the markup.
function linkify(text) {
  var s = String(text || "")
  var re = /https?:\/\/[^\s<>"']+/g
  var out = ""
  var last = 0
  var m
  while ((m = re.exec(s)) !== null) {
    var url = m[0].replace(/[.,;:)]+$/, "")   // trailing punctuation is not part of the URL
    out += escapeHtml(s.slice(last, m.index)) + '<a href="' + escapeHtml(url) + '">' + escapeHtml(url) + '</a>'
    last = m.index + url.length
  }
  out += escapeHtml(s.slice(last))
  return out
}

// ------------------------------------------------------------------ settings
// Whether the text is a shell.json one can go by: a file that is just being
// written, or that someone saved with a mistake in it, says nothing.
function configReadable(text) {
  try {
    var config = JSON.parse(String(text || ""))
    return config !== null && typeof config === "object" && !(config instanceof Array)
  } catch (e) { return false }
}

// The widget's settings in the text of shell.json, looked up where
// protect.sh and usage-reports.sh write them: on the widget's own bar entry,
// else in Bar Folder's widgetSettings when the widget sits in the folder.
// The entry can be in any section of the bar (Omarchy 4.6: left, centerBegin,
// center, centerEnd, right, tray). null when the text does not parse or no
// entry holds the widget.
function entrySettings(text, pluginId, folderId) {
  var config
  try { config = JSON.parse(String(text || "")) } catch (e) { return null }
  var layout = config && config.bar && config.bar.layout
  if (!layout || typeof layout !== "object") return null
  var own = null
  var folder = null
  var regions = Object.keys(layout)
  for (var r = 0; r < regions.length; r++) {
    var entries = Array.isArray(layout[regions[r]]) ? layout[regions[r]] : []
    for (var i = 0; i < entries.length; i++) {
      var e = entries[i]
      var id = e && typeof e === "object" ? String(e.id || "") : String(e)
      if (id === pluginId && own === null) own = e && typeof e === "object" ? e : {}
      else if (id === folderId && folder === null && e && typeof e === "object"
               && Array.isArray(e.widgets) && e.widgets.indexOf(pluginId) >= 0)
        folder = (e.widgetSettings && e.widgetSettings[pluginId]) || {}
    }
  }
  return own !== null ? own : folder
}

// The names in protectedSandboxes (nameList), null as above.
function protectedSetting(text, pluginId, folderId) {
  var entry = entrySettings(text, pluginId, folderId)
  return entry === null ? null : nameList(entry.protectedSandboxes)
}

// The allowUsageReports choice: true only for the JSON value true, which
// usage-reports.sh writes after the user chose it in the popup; false when
// unset or anything else; null as above.
function reportsSetting(text, pluginId, folderId) {
  var entry = entrySettings(text, pluginId, folderId)
  if (entry === null) return null
  return entry.allowUsageReports === true
}

// ------------------------------------------------------------------ usage reports
// What sbx's settings file says about Docker's usage reports. `sbx settings
// set` keeps its overrides in settings.json as one JSON object with dotted
// keys ({"telemetry.disabled": true}). "off" when telemetry.disabled is
// true; "on" when it is false or not set, which is Docker's default;
// "unknown" when the text is not a JSON object or the value not a boolean.
// Only the dotted key counts: sbx 0.57 ignores {"telemetry": {"disabled":
// true}} and reports, so that form is "on" here too. With a key given twice,
// the last one counts, in JSON.parse as in sbx.
function telemetrySetting(text) {
  var config
  try { config = JSON.parse(String(text || "")) } catch (e) { return "unknown" }
  if (!config || typeof config !== "object" || config instanceof Array) return "unknown"
  var value = Object.prototype.hasOwnProperty.call(config, "telemetry.disabled") ? config["telemetry.disabled"] : undefined
  if (value === undefined || value === null || value === false) return "on"
  return value === true ? "off" : "unknown"
}

// A time as stat prints it (%.9Y: seconds since the epoch, with or without
// a fraction); 0 when the text holds none, which is what stat leaves for a
// file that is not there.
function statTime(text) {
  var t = String(text || "").trim().split("\n")[0].trim()
  if (!/^[0-9]+(\.[0-9]+)?$/.test(t)) return 0
  var n = Number(t)
  return isFinite(n) && n > 0 ? n : 0
}

// ------------------------------------------------------------------ the daemon's place
// Where sbx keeps the daemon and the settings of an environment, worked out
// the way sbx 0.57.0 does it (measured; `sbx daemon status --json` names the
// socket it uses):
//   state    $XDG_STATE_HOME, ~/.local/state when unset or empty. sbx takes
//            a relative one as it is, relative to its working directory.
//   config   $XDG_CONFIG_HOME, ~/.config when unset or empty. With a
//            relative one sbx refuses to run.
//   app      "sandboxes", or "sandboxes-<name>" for DOCKER_SANDBOXES_APP_NAME;
//            sbx refuses a name with anything but letters, digits, - and _.
//   daemon   <state>/sandboxes/<app>/sandboxd, with sandboxd.sock, .lock and
//            .pid and daemon.log in it (a long path makes sbx bind the socket
//            through a shorter link to this folder; the file is still here)
//   settings <config>/sandboxes/<app>/settings.json
// DOCKER_SANDBOXES_API points sbx at another daemon, which reads its own
// settings: sbxEnclave cannot check that one (api).
// problem says why the place is unknown; "" when it is known.
function sbxPlaces(env, home) {
  function get(name) {
    var v = env ? env[name] : null
    return v === null || v === undefined ? "" : String(v)
  }
  var out = { problem: "", api: get("DOCKER_SANDBOXES_API"), daemonDir: "", socket: "", log: "", settings: "" }
  var h = String(home || "")
  var state = get("XDG_STATE_HOME")
  var config = get("XDG_CONFIG_HOME")
  var app = get("DOCKER_SANDBOXES_APP_NAME")
  if (h.charAt(0) !== "/" && (state === "" || config === "")) out.problem = "HOME is not an absolute path"
  else if (state !== "" && state.charAt(0) !== "/") out.problem = "XDG_STATE_HOME is a relative path"
  else if (config !== "" && config.charAt(0) !== "/") out.problem = "XDG_CONFIG_HOME is a relative path"
  else if (app !== "" && !/^[A-Za-z0-9_-]+$/.test(app)) out.problem = "DOCKER_SANDBOXES_APP_NAME is not a name sbx accepts"
  if (out.problem !== "") return out
  var appDir = app !== "" ? "sandboxes-" + app : "sandboxes"
  out.daemonDir = (state !== "" ? state : h + "/.local/state") + "/sandboxes/" + appDir + "/sandboxd"
  out.socket = out.daemonDir + "/sandboxd.sock"
  out.log = out.daemonDir + "/daemon.log"
  out.settings = (config !== "" ? config : h + "/.config") + "/sandboxes/" + appDir + "/settings.json"
  return out
}

// ------------------------------------------------------------------ the daemon's presence
// The daemon (sbx 0.57.0, measured) holds an exclusive lock (flock) on
// sandboxd.lock for as long as it runs; the kernel lets go of it when the
// process ends, also when it is killed. Right after taking the lock it
// writes its PID to sandboxd.pid, then it reads its settings, then it opens
// sandboxd.sock (about 0.2 s and 0.4 s later). A clean stop removes the
// socket and the PID file; a killed daemon leaves both behind, but not the
// lock. SbxService.probeCommand reads the lock's holders from /proc three
// times: before and after the PID file, and after asking the socket for
// /daemon/health.

// One read of the lock's holders: their PIDs, sorted; [] when nobody holds
// it or there is no lock file ("-"); null when they could not be read ("?")
// or the text is anything else.
function lockHolders(text) {
  if (text === undefined || text === null) return null
  var t = String(text).trim()
  if (t === "-" || t === "") return []
  var words = t.split(/\s+/)
  var pids = []
  for (var i = 0; i < words.length; i++) {
    if (!/^[1-9][0-9]{0,9}$/.test(words[i])) return null
    var n = Number(words[i])
    if (pids.indexOf(n) < 0) pids.push(n)
  }
  return pids.sort(function(a, b) { return a - b })
}

// The poll's output (probeCommand): header lines, the health reply, the
// settings file, the file's times, split by a record separator line. The
// settings file may hold the separator itself, so it is everything between
// the reply and the last part. null when the poll was cut short.
function parseProbe(text) {
  var sep = "\n\x1e\n"
  var parts = String(text || "").split(sep)
  if (parts.length < 4) return null
  var head = {}
  var lines = parts[0].split("\n")
  for (var i = 0; i < lines.length; i++) {
    var eq = lines[i].indexOf("=")
    if (eq > 0) head[lines[i].slice(0, eq)] = lines[i].slice(eq + 1)
  }
  var keys = ["checked", "dir", "locks1", "pid", "pidtime", "locks2", "curl", "locks3"]
  for (var k = 0; k < keys.length; k++) if (head[keys[k]] === undefined) return null
  var pid = String(head.pid).trim()
  var pidTime = statTime(head.pidtime)
  var curl = String(head.curl).trim().split(/\s+/)
  var times = parts[parts.length - 1].split("\n")
  return {
    checkedAt: statTime(head.checked),
    dir: String(head.dir),
    locks: [lockHolders(head.locks1), lockHolders(head.locks2), lockHolders(head.locks3)],
    pid: /^[1-9][0-9]{0,9}$/.test(pid) ? Number(pid) : 0,
    pidTime: pidTime,
    pidTimeText: pidTime > 0 ? String(head.pidtime).trim() : "",
    curlExit: /^[0-9]{1,3}$/.test(curl[0] || "") ? Number(curl[0]) : -1,
    httpCode: /^[0-9]{3}$/.test(curl[1] || "") ? Number(curl[1]) : 0,
    body: parts[1],
    settingsText: parts.slice(2, -1).join(sep),
    // the later of the two ctimes: the file's and, for a symlink, the link's own
    settingsTime: Math.max(statTime(times[0]), statTime(times[1]))
  }
}

// Whether a daemon runs at the place, from one poll (parseProbe):
//   absent   certain that none runs: its folder is not there, or nobody held
//            the lock in all three reads and nothing took the connection to
//            its socket (curl's exit code 7: no socket file, or refused).
//            And the settings file the poll read is older than the check: a
//            daemon that starts during the check may read the file before a
//            change the poll sees. File times come from a coarser clock than
//            the check's start, so with half a second to spare.
//   present  the same one process held the lock in all three reads and its
//            PID file names it: id ("<pid>@<PID file time>") tells this
//            daemon from any later one, since is when it took the lock.
//   unknown  anything else: the poll was cut short, the lock's holders could
//            not be read, the lock changed hands during the poll, lock and PID
//            file disagree, or something answers on the socket without the lock.
// why says what made it unknown.
function daemonPresence(probe) {
  function unknown(why) { return { presence: "unknown", id: "", since: 0, why: why } }
  function absent() {
    if (probe.settingsTime > 0 && !(probe.checkedAt > 0 && probe.settingsTime < probe.checkedAt - 0.5))
      return unknown("sbx's settings changed during the check")
    return { presence: "absent", id: "", since: 0, why: "" }
  }
  if (!probe) return unknown("the check was cut short")
  if (probe.dir === "none") return absent()
  if (probe.dir !== "ok") return unknown("the daemon's folder could not be read")
  var l = probe.locks
  if (l[0] === null || l[1] === null || l[2] === null) return unknown("the system's list of file locks could not be read")
  var a = l[0].join(" ")
  if (a !== l[1].join(" ") || a !== l[2].join(" ")) return unknown("the daemon started or stopped during the check")
  if (l[0].length === 0) {
    if (probe.curlExit === 7) return absent()
    return unknown(probe.curlExit === 0 ? "something answers on the daemon's socket without holding its lock"
                   : "the daemon's socket gave no clear answer")
  }
  if (l[0].length === 1 && probe.pid > 0 && l[0][0] === probe.pid && probe.pidTime > 0)
    return { presence: "present", id: probe.pid + "@" + probe.pidTimeText, since: probe.pidTime, why: "" }
  return unknown("the daemon's lock and its PID file do not match")
}

// The health reply as the UI shows the daemon: the parsed reply when the
// daemon answered 200 with a status, else null.
function healthReply(probe) {
  if (!probe || probe.curlExit !== 0 || probe.httpCode !== 200) return null
  var h
  try { h = JSON.parse(String(probe.body || "")) } catch (e) { return null }
  return h && typeof h === "object" && !(h instanceof Array) && h.status ? h : null
}
