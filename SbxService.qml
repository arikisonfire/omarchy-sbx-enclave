pragma ComponentBehavior: Bound
import QtQuick
import Quickshell
import Quickshell.Io
import "Sbx.js" as Sbx
import "DemoData.js" as DemoData

// Reads Docker Sandboxes state: the poll from the daemon's API socket, the
// rest through the sbx CLI.
//
// The poll does not run the CLI: every sbx 0.45.1 call opens about 25 Secret
// Service sessions with gnome-keyring, and polling the CLI every few seconds
// crashed gnome-keyring-daemon 50.0 (the restarted daemon then asks for the
// login password). curl on sandboxd.sock (GET /daemon/health, /sandbox,
// /user-prompts) reads the same data without the keyring. CLI calls are left
// for actions and for data a tab asks for, and those loads are cached. One
// action goes to the socket as well: removing a sandbox (see remove). Start
// needs no CLI call either: saving a plugin file reloads the widget, and a
// burst of reloads that each asked the CLI crashed gnome-keyring again.
//
// sbx calls can hang: in 0.45.1 listing the ports of a running sandbox never
// returned and left the daemon's API stuck for every later command. So every
// call runs under `timeout -k`, and that and the call itself under `setpriv
// --pdeathsig KILL` (each dies with its parent, nothing lingers after a shell
// restart or crash), a daemon that does not answer two health checks in a row
// is reported as "unresponsive", and polling then slows down.
//
// What comes back is limited: an agent decides how many hosts it asks for and
// what they are called, and everything here ends up in the desktop shell's
// own process. So each reply is cut at a size, only so many rows are kept,
// and a list that did not change is not set again.
//
// The poll never starts the daemon: a bar widget must not keep a VM daemon
// alive on its own. It finds the daemon where sbx does for the shell's
// environment (Sbx.sbxPlaces) and tells whether one runs from the daemon's
// lock, not from its socket alone (daemon-probe.sh, Sbx.daemonPresence).
//
// sbx reports usage to Docker unless its setting telemetry.disabled is saved
// (Docker's default is on; measured with sbx 0.57.0): the CLI reports each
// command it runs (the command, whether it worked, how long it took, the OS
// and the signed-in Docker account ID), and the daemon each request on its
// socket except GET /daemon/health, the poll's other reads and the requests
// of every CLI command included. The CLI follows a saved opt-out at once,
// the daemon only from its next start. Up to 1.2.1 the plugin turned the
// CLI's reports off for its own calls with SBX_NO_TELEMETRY=1; sbx 0.57
// retired the variable and left no switch for a single call. So until the
// reports are off for both, or the user lets sbxEnclave work with them on,
// nothing here runs sbx or reads more from the socket than the daemon's
// health (cliAllowed; the popup asks, see UsageNotice). "Off for the daemon"
// needs proof: no daemon runs (confirmed, not merely unanswered), or the one
// that runs started after the opt-out was saved. Whatever the poll cannot
// tell for certain keeps sbx shut.
Item {
  id: svc

  property bool panelOpen: false
  property int refreshSeconds: 15
  property bool autoPoll: true
  property bool demo: false
  readonly property string home: Quickshell.env("HOME") || ""

  // ---------------------------------------------------------------- discovery
  property string sbx: "sbx"
  property bool resolved: false
  property bool installed: true
  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, ""))
  // Where sbx keeps the daemon and its settings for the shell's environment,
  // the same place the sbx calls started from here use (Sbx.sbxPlaces). Read
  // once: the shell's environment does not change while it runs.
  readonly property var places: Sbx.sbxPlaces({
    XDG_STATE_HOME: Quickshell.env("XDG_STATE_HOME"),
    XDG_CONFIG_HOME: Quickshell.env("XDG_CONFIG_HOME"),
    DOCKER_SANDBOXES_APP_NAME: Quickshell.env("DOCKER_SANDBOXES_APP_NAME"),
    DOCKER_SANDBOXES_API: Quickshell.env("DOCKER_SANDBOXES_API")
  }, home)
  // The poll can tell what the daemon does only for a daemon at a known
  // place that reads the settings file below. With DOCKER_SANDBOXES_API, sbx
  // uses another daemon, which reads its own settings.
  readonly property bool placeKnown: places.problem === "" && places.api === ""
  readonly property string daemonDir: places.daemonDir

  // ---------------------------------------------------------------- state
  property string daemon: "unknown"        // running | stopped | unresponsive | unknown
  property string daemonLog: defaultLog
  property string clientVersion: ""
  property string serverVersion: ""
  property var sandboxes: []
  property var approvals: []               // at most Sbx.MAX_APPROVALS of the requests that wait
  property int approvalsTotal: 0           // how many wait in all
  property bool approvalsCut: false        // and there were more than one poll reads
  property var details: ({})               // name → `sbx inspect --json`
  property string error: ""
  // The daemon answers but refuses until you sign in to Docker (`sbx login`).
  property bool signedOut: false

  // ---------------------------------------------------------------- usage reports
  // telemetry: what sbx's settings file says (Sbx.telemetrySetting), read
  // without running sbx: off | on | unknown, pending before the first read.
  // The file holds sbx's overrides only, so a missing one means the reports
  // are on (Docker's default). settingsSince: when the file last changed
  // (its ctime, which a rename or `touch` moves forward too; for a symlink
  // also the link's), in seconds since the epoch; -1 before the first poll,
  // 0 for a file that is not there.
  readonly property string settingsFile: places.settings
  property string settingsText: ""
  property double settingsSince: -1
  readonly property string telemetry: settingsSince < 0 ? "pending"
    : settingsSince === 0 ? "on" : Sbx.telemetrySetting(settingsText)

  // What the poll found out about the daemon (Sbx.daemonPresence), from the
  // same read as the settings (daemon-probe.sh):
  //   daemonPresence  absent (certain that none runs), present, or unknown
  //   daemonId        "<pid>@<time>" of the present daemon, "" otherwise
  //   daemonSince     when it took its lock (the mtime of its PID file,
  //                   written before it reads its settings); -1 before the
  //                   first poll, 0 when none is present
  //   presenceWhy     what made the presence unknown
  //   unclearPolls    polls in a row that left it unknown
  property string daemonPresence: "unknown"
  property string daemonId: ""
  property double daemonSince: -1
  property string presenceWhy: ""
  property int unclearPolls: 0

  // The user's choice in the popup: allowUsageReports in shell.json (the
  // panel hands it in), or "Allow until the daemon restarts", which holds
  // for the daemon that runs now (its daemonId) and is not saved.
  property bool reportsAllowed: false
  property string interimFor: ""
  readonly property bool interimAllowed: placeKnown && daemonPresence === "present"
    && interimFor !== "" && interimFor === daemonId

  // The daemon reads telemetry.disabled when it starts, so it reports
  // nothing only when it is certain that none runs (one that starts later
  // reads the saved setting), or when the one that runs took its lock after
  // the setting was saved. A daemon that does not answer counts as running:
  // only its free lock shows that it is gone. One that started while the
  // file said off stays quiet until it stops, whatever the file says later:
  // the poll remembers it by its id (quietDaemon), so that a later save, of
  // another setting or of the opt-out again, asks for no restart. One that
  // was there while the file said on reports until it stops (loudDaemon),
  // also when the clock was set back since, which makes a file saved later
  // look older than the daemon.
  property string quietDaemon: ""
  property string loudDaemon: ""
  readonly property bool daemonQuiet: placeKnown && (daemonPresence === "absent"
    || (daemonPresence === "present" && daemonId !== "" && daemonId !== loudDaemon && daemonSince > 0
        && (daemonId === quietDaemon || (settingsSince > 0 && daemonSince > settingsSince))))
  // "" lets sbx run. "ask": the reports are on (or the setting is unknown)
  // and the user has not chosen. "restart": telemetry.disabled is saved, but
  // the daemon that runs took its lock before that and still reports.
  // "check": telemetry.disabled is saved, but the poll cannot tell whether
  // the daemon follows it (presenceWhy, places.problem, places.api).
  readonly property string reportsState: reportsAllowed ? ""
    : telemetry !== "off" ? "ask"
    : daemonQuiet || interimAllowed ? ""
    : placeKnown && daemonPresence === "present" ? "restart" : "check"
  readonly property bool cliAllowed: reportsState === ""
  // Enough is known to show the notice: the setting read and, with the
  // opt-out saved, the daemon checked. A daemon that starts, stops or
  // restarts during a poll leaves it unknown for that poll only, so the
  // notice says "check" only after two such polls in a row.
  readonly property bool reportsSettled: telemetry !== "pending"
    && (telemetry !== "off" || !placeKnown || daemonPresence !== "unknown" || unclearPolls >= 2)
  // Why the daemon's state is not known, for the notice.
  readonly property string checkReason: places.problem !== "" ? places.problem
    : places.api !== "" ? "sbx is set to use the daemon in DOCKER_SANDBOXES_API, which reads its own settings"
    : presenceWhy

  // Once sbx may run, the list and the approvals are read right away. Later,
  // not at once: the change can come from inside the poll's own onExited,
  // where Quickshell already counts that process as stopped.
  onCliAllowedChanged: {
    if (!cliAllowed) Qt.callLater(svc.stopReads)
    else if (autoPoll && !demo) Qt.callLater(svc.refresh)
  }

  // Once sbx may not run (the Allow was taken back, another daemon started),
  // a read that makes several calls ends before its next one. What it brought
  // is dropped (see its onExited), and it is due again.
  function stopReads() {
    if (cliAllowed) return
    listProc.running = false
    var reads = [policyProc, catalogProc]
    for (var i = 0; i < reads.length; i++) {
      if (!reads[i].running) continue
      reads[i].triedAt = 0
      reads[i].running = false
    }
  }

  readonly property int runningCount: {
    var n = 0
    for (var i = 0; i < sandboxes.length; i++) if (sandboxes[i].status === "running") n++
    return n
  }
  // Sandboxes in a state that is neither running, stopped nor on its way
  // (Sbx.statusKind "alert").
  readonly property var hungNames: {
    var out = []
    for (var i = 0; i < sandboxes.length; i++)
      if (Sbx.statusKind(sandboxes[i].status) === "alert") out.push(sandboxes[i].name)
    return out
  }
  // missing | offline | idle | running | alert (see EnclaveIcon)
  readonly property string status: !installed ? "missing"
    : daemon === "stopped" || (daemon === "running" && signedOut) ? "offline"
    : daemon === "unresponsive" || approvalsTotal > 0 || hungNames.length > 0 ? "alert"
    : runningCount > 0 ? "running" : "idle"

  // Every poll asks for health and approvals. GET /sandbox makes the daemon
  // upload a telemetry event, and that upload reads a Docker token from the
  // keyring (8 Secret Service sessions), so the list is read only when it is
  // older than listMaxAge or when refresh() asks for it (popup opened, after
  // an action, middle click, `r`). listAt is when the last read that worked
  // began: what happened before that is in the list. A refresh() during a
  // read may be about something that read missed, so another one follows.
  property double listAt: 0
  property bool listDue: true
  property bool pollAgain: false

  // The sandboxes in the list that do not say "stopped".
  function activeNames() {
    return sandboxes.filter(function(s) { return s.status !== "stopped" }).map(function(s) { return s.name })
  }

  // For an action that ends every sandbox that runs (stopping the daemon):
  // the list may be older than what matters, so it is read anew first.
  // done(names) gets the sandboxes that do not say "stopped", from a poll that
  // began after this call; [] when no daemon runs; null when that poll could
  // not tell (the daemon hangs, wants a sign-in, sends no list) or none ended
  // in time.
  property int polls: 0                 // how many have begun
  property var looks: []                // those that wait: { after, done }

  function look(done) {
    if (demo) { done(activeNames()); return }
    looks = looks.concat([{ after: polls, done: done }])
    lookLimit.restart()
    refresh()
  }

  // The poll that ends now has this answer for the looks that waited for it.
  // One that was asked for while it ran gets the next poll.
  function answerLooks(names) {
    var due = looks.filter(function(l) { return l.after < polls })
    looks = looks.filter(function(l) { return l.after >= polls })
    if (looks.length > 0) { listDue = true; Qt.callLater(svc.refresh) }
    due.forEach(function(l) { l.done(names) })
  }

  function endLooks() {
    var due = looks
    looks = []
    due.forEach(function(l) { l.done(null) })
  }

  Timer { id: lookLimit; interval: 45000; onTriggered: svc.endLooks() }

  // While a sandbox started from here comes up ("Starting" on its card), the
  // list is read on every poll, so the card turns to running as soon as the
  // sandbox does, not at the next regular read up to 10 s later.
  readonly property bool starting: {
    for (var key in jobs) if (key.indexOf("attach:") === 0) return true
    return false
  }
  readonly property int listMaxAge: starting ? 1500 : panelOpen ? 10000 : 60000

  function poll(withList) {
    if (demo) return
    if (!resolved || !installed) return
    if (withList) listDue = true
    if (listProc.running) { if (withList) pollAgain = true; return }
    if (daemonProc.running) return
    polls += 1
    daemonProc.running = true
  }

  function refresh() { poll(true) }

  // Something may have changed outside the plugin (a terminal it opened:
  // sign-in, a stored key, the dashboard): every tab reads afresh next time.
  function invalidate() {
    listDue = true
    policyProc.triedAt = 0; catalogProc.triedAt = 0; pruneProc.triedAt = 0
    inspected = ({})
  }

  // The requests, set only when they changed: a new list builds every row
  // anew, under the pointer.
  function setApprovals(list, total, cut) {
    if (JSON.stringify(list) !== JSON.stringify(approvals)) approvals = list
    approvalsTotal = total
    approvalsCut = cut
  }

  // Looks for the sbx CLI again, e.g. after installing it while the shell runs.
  function resolve() {
    if (!resolveProc.running) resolveProc.running = true
  }

  // ------------------------------------------------------------------ demo
  readonly property string defaultLog: places.log

  onDemoChanged: {
    endLooks()
    if (demo) loadDemo()
    else {
      sandboxes = []; setApprovals([], 0, false); details = ({}); blockedHosts = []; allowedHosts = []; rules = []
      templates = []; mcpServers = []; mcpGateway = null; secrets = []; health = []; healthSummary = null
      pruneCandidates = []; daemon = "unknown"; clientVersion = ""; serverVersion = ""; signedOut = false
      daemonLog = defaultLog
      versionTriedAt = 0; listAt = 0; setReadTimes(0)
      invalidate()
      refresh()
    }
  }

  // No real home path here: demo data (and any screenshot taken from it)
  // must never reveal whose machine this is. DemoData.build() already
  // defaults to a placeholder "/home/demo" on its own.
  function loadDemo() {
    var d = DemoData.build()
    installed = true
    signedOut = false
    daemon = "running"
    daemonLog = d.daemonLog
    clientVersion = d.version.client
    serverVersion = d.version.server
    sandboxes = d.sandboxes
    details = d.details
    setApprovals(d.approvals.map(function(a) { return Object.assign({ plain: Sbx.isPlainHost(a.title) }, a) }), d.approvals.length, false)
    var activity = Sbx.policyActivity(d)
    blockedHosts = activity.blocked
    allowedHosts = activity.allowed
    rules = d.rules
    secrets = d.secrets
    mcpServers = d.mcp.servers
    mcpGateway = d.mcp.gateway
    templates = d.templates
    pruneCandidates = d.prune
    health = []
    healthSummary = null
    error = ""
    setReadTimes(Date.now())
  }

  // For the tabs: everything was read at this time (0: nothing yet), and
  // nothing went wrong.
  function setReadTimes(at) {
    policyAt = at; rulesAt = at; templatesAt = at; mcpAt = at; secretsAt = at; pruneAt = at
    policyError = ""; rulesError = ""; templatesError = ""; mcpError = ""; secretsError = ""; healthError = ""; pruneError = ""
  }

  // ------------------------------------------------------------------ helpers
  readonly property var guard: ["setpriv", "--pdeathsig", "KILL", "--"]

  // argv with a time limit, and gone with the shell: `timeout` dies with the
  // shell, and argv with `timeout`.
  function bounded(seconds, argv) {
    return guard.concat(["timeout", "-k", "3", String(seconds)], guard, argv)
  }

  // No SBX_NO_TELEMETRY here: sbx 0.57 retired it, and while it is set every
  // command except `version` fails until the opt-out is saved. The opt-out is
  // now the setting telemetry.disabled (`sbx settings set telemetry.disabled
  // true`), and it covers these calls too.
  //
  // Every sbx command of the service is built here, in checked() or in
  // batch(), except the opt-out itself (turnReportsOff). While cliAllowed is
  // false they, and send(), hand out `refused`, which runs nothing, so a call
  // that slips past its own check still reports nothing.
  readonly property var refused: ["false"]

  function timed(seconds, argv) {
    if (!svc.cliAllowed) return svc.refused
    return bounded(seconds, [svc.sbx].concat(argv))
  }

  // An sbx command that can do more than it was asked for (Sbx.precheck). Right
  // before it, in the same process, sbx has to say that it will not. Without a
  // clear yes, also without jq, the command does not run.
  function checked(seconds, argv, check) {
    if (!svc.cliAllowed) return svc.refused
    var script = 'want=$1 name=$2 why=$3; shift 3; setpriv --pdeathsig KILL -- "$1" ' + check.ask + ' | head -c 4194304 '
      + '| jq -se --arg name "$name" "$want" > /dev/null 2>&1 || { printf "error: %s\\n" "$why" >&2; exit 1; }; exec setpriv --pdeathsig KILL -- "$@"'
    return bounded(seconds, ["bash", "-c", script, "sbx-enclave", check.want, check.name, check.why, svc.sbx].concat(argv))
  }

  // One or more sbx calls that only read, in one process, for
  // Sbx.batchReplies: a separator line follows each call on both outputs, on
  // stderr with its exit code. Of each reply at most 4 MiB are read (sbx ends
  // when nobody reads on). calls: argv arrays; every word is shell-quoted,
  // the sbx path is $1.
  function batch(seconds, calls) {
    if (!svc.cliAllowed) return svc.refused
    var script = calls.map(function(argv) {
      return 'setpriv --pdeathsig KILL -- "$1" ' + argv.map(Sbx.shellWord).join(" ") + " | head -c 4194304; "
        + "c=${PIPESTATUS[0]}; printf '\\n\\x1e\\n'; printf '\\n\\x1e%s\\n' \"$c\" >&2"
    }).join("; ")
    return bounded(seconds, ["bash", "-c", script, "sbx-enclave", svc.sbx])
  }

  // Several GETs on the daemon socket in one process, a separator line
  // between their replies. calls: [{ path, seconds, limit, stream }]; a stream
  // (NDJSON) is read for `seconds` and then cut, so its timeout is expected
  // and stays quiet. Of each reply at most `limit` bytes are read; a stream
  // with more to come ends in {"action":"cut"} (curl then fails with 23, it
  // could not write on). $1 is the daemon's folder: the socket is named
  // relative to it, like in daemon-probe.sh, so a long path does not run into
  // the limit on socket paths.
  function api(seconds, calls) {
    var script = '[ -n "$1" ] && cd -- "$1" || exit 0; ' + calls.map(function(c) {
      return "setpriv --pdeathsig KILL -- curl -q " + (c.stream ? "-sN" : "-sS") + " --max-time " + Math.max(1, Math.round(Number(c.seconds) || 1))
        + " --unix-socket sandboxd.sock " + Sbx.shellWord("http://localhost" + c.path) + (c.stream ? " 2>/dev/null" : "") + " | head -c " + c.limit
        + (c.stream ? "; case ${PIPESTATUS[0]} in 23|141) printf '\\n{\"action\":\"cut\"}\\n';; esac" : "")
    }).join("; printf '\\n\\x1e\\n'; ") + "; true"
    return bounded(seconds, ["bash", "-c", script, "sbx-enclave", svc.daemonDir])
  }

  // One request on the daemon's socket that changes something. Prints the
  // reply and, on a line of its own, the HTTP status, and ends with curl's exit
  // code. $1 is the daemon's folder, as in api(). curl -q: the user's .curlrc
  // must not change what is sent or printed.
  function send(seconds, method, path) {
    if (!svc.cliAllowed) return svc.refused
    return bounded(seconds + 5, ["bash", "-c", '[ -n "$1" ] && cd -- "$1" && setpriv --pdeathsig KILL -- curl -q -sS --max-time "$2" -X "$3" '
      + '--unix-socket sandboxd.sock -w "\\n%{http_code}\\n" "http://localhost$4" | head -c 65536; exit "${PIPESTATUS[0]}"',
      "sbx-enclave", svc.daemonDir, String(seconds), method, path])
  }

  // The poll's own reads, in one process (daemon-probe.sh): the daemon's
  // lock and PID file, its health (the one request the daemon does not
  // report), then sbx's settings file and the time that file last changed.
  // Sbx.parseProbe reads the output, Sbx.daemonPresence tells from it whether
  // a daemon runs. An empty folder or file (places.problem) leaves the
  // daemon unknown.
  readonly property var probeCommand: bounded(10,
    ["bash", pluginDir + "daemon-probe.sh", placeKnown ? places.daemonDir : "", places.settings])

  function parseJson(text) {
    try { return JSON.parse(String(text || "")) } catch (e) { return null }
  }

  // What the daemon listed goes while it may not be read (see cliAllowed).
  function clearList() {
    if (sandboxes.length) sandboxes = []
    setApprovals([], 0, false)
    signedOut = false
    error = ""
    listAt = 0
    listDue = true
  }

  // Why an action cannot start now, "" when nothing but a running one could
  // be in its way. The panel says it when a click is refused.
  readonly property string blockedBy: !resolved ? "Still looking for sbx. Try again in a moment."
    : !installed ? "sbx is not installed." : ""

  // ------------------------------------------------------------------ inspect queue
  // `sbx inspect` is a CLI call, so it runs only when a card is unfolded, and
  // not again for the same sandbox within inspectMaxAge (folding a card open
  // and shut must not turn into a stream of CLI calls). An action on a
  // sandbox drops its entry, so the next unfold reads it afresh.
  property var inspectQueue: []
  property var inspected: ({})            // name → { at, id, status } of the sandbox when it was inspected last
  readonly property int inspectMaxAge: 15000
  readonly property int uptimeMaxAge: 60000

  function inspect(name) {
    if (demo || !cliAllowed || !Sbx.isSandboxName(name) || inspectQueue.indexOf(name) >= 0) return
    if (fresh(inspected[name] ? inspected[name].at : 0, inspectMaxAge)) return
    inspectQueue = inspectQueue.concat([name])
    if (!inspectProc.running) nextInspect()
  }

  function forgetInspect(name) {
    if (inspected[name] === undefined) return
    var next = Object.assign({}, inspected)
    delete next[name]
    inspected = next
  }

  // After each list: details go with the sandbox they are about (a new one
  // may have the name of one that was removed), and how long it has been up
  // and who is in it only hold for a while.
  function trimDetails() {
    var next = {}
    var changed = false
    for (var name in details) {
      var box = Sbx.findSandbox(sandboxes, name)
      var seen = inspected[name]
      var d = details[name]
      if (!box || (seen && seen.id !== box.id)) {
        changed = true
        forgetInspect(name)
        continue
      }
      if ((d.uptime !== undefined || d.sessions !== undefined)
          && (!seen || seen.status !== box.status || !fresh(seen.at, uptimeMaxAge))) {
        d = Object.assign({}, d)
        delete d.uptime
        delete d.sessions
        changed = true
      }
      next[name] = d
    }
    if (changed) details = next
  }

  function nextInspect() {
    if (inspectQueue.length === 0 || daemon !== "running" || !cliAllowed) { inspectQueue = []; return }
    inspectProc.target = inspectQueue[0]
    inspectQueue = inspectQueue.slice(1)
    inspectProc.running = true
  }

  // ------------------------------------------------------------------ poll
  Process {
    id: resolveProc
    // A login shell sees PATH additions from ~/.bash_profile (tarball installs
    // put sbx in ~/.docker/sbx/bin). It runs the user's own profile, which may
    // print something, wait for a key or never end; then the usual places
    // count. `type -P` only finds files, no alias or function called sbx.
    command: svc.bounded(20, ["bash", "-c", "p=$(timeout -k 2 10 bash -lc 'type -P sbx' < /dev/null 2>/dev/null | tail -n 1); "
      + "for c in \"$p\" \"$(type -P sbx)\" \"$HOME/.docker/sbx/bin/sbx\" /usr/local/bin/sbx /usr/bin/sbx; do "
      + "case $c in /*/sbx) [ -f \"$c\" ] && [ -x \"$c\" ] && { printf '%s\\n' \"$c\"; break; };; esac; done; true"])
    stdout: StdioCollector { id: resolveOut; waitForEnd: true }
    onExited: {
      var lines = String(resolveOut.text || "").trim().split("\n")
      var path = lines[lines.length - 1].trim()
      svc.installed = path.charAt(0) === "/"
      if (svc.installed) svc.sbx = path
      svc.resolved = true
      if (svc.installed && !svc.demo && svc.autoPoll) svc.refresh()
    }
  }

  // Check again when a tab needs the version, at most once a minute.
  // Never run the CLI for this while usage reports are undecided.
  property double versionTriedAt: 0

  function loadVersion() {
    if (demo || !resolved || !installed || !cliAllowed || versionProc.running) return
    if (fresh(versionTriedAt, 60000)) return
    versionTriedAt = Date.now()
    versionProc.running = true
  }

  // Why sandbox commands wait, or "". Only a live health check tells the
  // version of a daemon. A stopped one counts as the CLI, because sbx starts
  // it from its own program file. The demo shows a current sbx and runs nothing.
  readonly property string tooOld: demo ? "" : Sbx.tooOld(resolved && installed && cliAllowed ? clientVersion : "",
    daemon === "running" ? serverVersion : daemon === "stopped" ? clientVersion : "")

  function heldBack(argv) {
    return tooOld !== "" && Sbx.needsVersion(argv) ? "Sandbox commands need " + tooOld : ""
  }

  Process {
    id: versionProc
    command: svc.batch(15, [["version", "--json"]])
    stdout: StdioCollector { id: versionOut; waitForEnd: true }
    stderr: StdioCollector { id: versionErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (svc.demo) return
      // batch reports the inner command's exit code on stderr. A timeout,
      // partial output or nonzero status invalidates the previous result.
      var ok = exitCode === 0 && svc.cliAllowed && String(versionErr.text || "").endsWith("\n\x1e0\n")
      var v = ok ? svc.parseJson(String(versionOut.text || "").split("\n\x1e\n")[0]) : null
      svc.clientVersion = v && v.client && typeof v.client.version === "string" ? v.client.version : ""
    }
  }

  // One poll (probeCommand). The presence decides what sbx may do
  // (daemonQuiet); the health reply only what the popup shows:
  //   running       the daemon answered its health check
  //   stopped       certain that no daemon runs (daemonPresence absent)
  //   unresponsive  curl gave up waiting (exit code 28), or the poll did
  //   unknown       anything else: starting, stopping, an answer that makes
  //                 no sense, a poll that could not tell
  // A poll cut short keeps the settings it read last, but not the daemon.
  // One health check without a good answer is no verdict on a daemon that
  // still holds its lock (a busy computer, or one that just woke up): the
  // poll looks again after a second and only then says so (missedPolls).
  property int missedPolls: 0

  Process {
    id: daemonProc
    command: svc.probeCommand
    stdout: StdioCollector { id: daemonOut; waitForEnd: true }
    onExited: function(exitCode) {
      if (svc.demo) return
      var probe = Sbx.parseProbe(daemonOut.text)
      var found = svc.placeKnown ? Sbx.daemonPresence(probe)
        : { presence: "unknown", id: "", since: 0, why: "" }
      var same = found.presence === "present" && found.id === svc.daemonId
      if (probe) {
        svc.settingsText = probe.settingsText
        svc.settingsSince = probe.settingsTime
      }
      svc.daemonPresence = found.presence
      svc.daemonId = found.id
      svc.daemonSince = found.since
      svc.presenceWhy = found.why
      svc.unclearPolls = found.presence === "unknown" ? svc.unclearPolls + 1 : 0
      // the file said off before this daemon took its lock: it stays quiet;
      // it says on, and this is no quiet one: it reports
      if (found.presence === "present" && svc.daemonQuiet && svc.telemetry === "off") svc.quietDaemon = found.id
      else if (found.presence === "present" && svc.telemetry === "on" && found.id !== svc.quietDaemon) svc.loudDaemon = found.id
      var h = Sbx.healthReply(probe)
      svc.missedPolls = h || found.presence === "absent" ? 0 : svc.missedPolls + 1
      if (!h && same && svc.missedPolls === 1 && svc.daemon === "running" && svc.autoPoll) { unclearRetry.restart(); return }
      if (found.presence === "absent") svc.daemon = "stopped"
      else if (h) svc.daemon = "running"
      else if ((probe && probe.curlExit === 28) || exitCode === 124 || exitCode === 137) svc.daemon = "unresponsive"
      else svc.daemon = "unknown"
      svc.serverVersion = h && typeof h.version === "string" ? h.version : ""
      // A daemon that starts, stops or restarts during a poll leaves it
      // unknown: look again soon instead of at the next regular poll.
      if (found.presence === "unknown" && svc.unclearPolls === 1 && svc.autoPoll) unclearRetry.restart()
      if (svc.daemon === "running") {
        // The daemon reports /sandbox and /user-prompts: not before the choice.
        if (!svc.cliAllowed) { svc.clearList(); svc.answerLooks(null); return }
        // A look waits for the list alone, and the stream takes its 2 s.
        var looking = svc.looks.length > 0
        var withList = looking || svc.listDue || !svc.fresh(svc.listAt, svc.listMaxAge)
        var calls = looking ? [] : [{ path: "/user-prompts", seconds: 2, limit: 524288, stream: true }]
        if (withList) calls.unshift({ path: "/sandbox", seconds: 10, limit: 4194304 })
        listProc.withList = withList
        listProc.command = svc.api(20, calls)
        listProc.startedAt = Date.now()
        listProc.running = true
      } else {
        svc.clearList()
        // a look waits for the second try
        if (!unclearRetry.running) svc.answerLooks(found.presence === "absent" ? [] : null)
      }
    }
  }

  Timer {
    id: unclearRetry
    interval: 1000
    onTriggered: svc.poll(false)
  }

  // The sandboxes (when due) and the pending approvals. /user-prompts is a
  // stream: it sends every waiting request, then {"action":"synced"}, then
  // stays open. A daemon that refuses (not signed in to Docker) answers both
  // with one {"message": …} object instead.
  Process {
    id: listProc
    property bool withList: false
    property double startedAt: 0
    stdout: StdioCollector { id: listOut; waitForEnd: true }
    stderr: StdioCollector { id: listErr; waitForEnd: true }
    onExited: {
      if (svc.demo || !svc.cliAllowed) { svc.pollAgain = false; svc.answerLooks(null); return }
      var parts = String(listOut.text || "").split("\n\x1e\n")
      var refused = ""
      var listed = false
      if (listProc.withList) {
        var body = svc.parseJson(parts.shift())
        var list = body instanceof Array ? body : body && body.sandboxes instanceof Array ? body.sandboxes : null
        if (list) {
          svc.sandboxes = list.map(Sbx.sandboxFromApi)
          svc.signedOut = false
          svc.error = ""
          svc.listAt = listProc.startedAt
          svc.listDue = false
          listed = true
          svc.clearFinishedAttachJobs()
          svc.trimDetails()
        } else {
          refused = body && body.message ? String(body.message) : ""
          svc.error = Sbx.errorLine(refused) || Sbx.errorLine(listErr.text) || "The daemon did not list its sandboxes"
        }
      }
      var stream = parts.length ? parts[0] : ""
      var prompts = Sbx.parsePromptStream(stream)
      if (prompts !== null) {
        svc.setApprovals(prompts.list, prompts.total, prompts.cut)
        if (svc.signedOut) { svc.signedOut = false; svc.listDue = true }
      } else if (refused === "") {
        var answer = svc.parseJson(stream)
        if (answer && answer.message) refused = String(answer.message)
      }
      // Signed out: nothing is listed until `sbx login`; the tabs say so
      // instead of showing what was there before.
      if (Sbx.signedOut(refused)) {
        svc.signedOut = true
        svc.sandboxes = []
        svc.setApprovals([], 0, false)
        svc.error = ""
        svc.listAt = listProc.startedAt
        svc.listDue = false
      }
      // asked for while this ran (later: not inside this onExited)
      if (svc.pollAgain) { svc.pollAgain = false; svc.listDue = true; Qt.callLater(svc.refresh) }
      svc.answerLooks(listed && !svc.signedOut ? svc.activeNames() : null)
    }
  }

  Process {
    id: inspectProc
    property string target: ""
    command: svc.batch(15, [["inspect", "--json", "--", inspectProc.target]])
    stdout: StdioCollector { id: inspectOut; waitForEnd: true }
    onExited: {
      var d = svc.parseJson(String(inspectOut.text || "").split("\n\x1e\n")[0])
      if (!svc.demo) {
        // also after a failure, so a broken sandbox is not asked again at once
        var box = Sbx.findSandbox(svc.sandboxes, inspectProc.target)
        var at = Object.assign({}, svc.inspected)
        at[inspectProc.target] = { at: Date.now(), id: box ? box.id : "", status: box ? box.status : "" }
        svc.inspected = at
        if (d && d.name) {
          var next = Object.assign({}, svc.details)
          next[d.name] = d
          svc.details = next
        }
      }
      svc.nextInspect()
    }
  }

  // ------------------------------------------------------------------ on demand
  // What a tab shows comes with the time the read that brought it began
  // (policyAt, …; 0 when none has worked yet) and the reason when the last
  // one failed (policyError, …). A failed read leaves the rows as they were:
  // an empty list would say that nothing is there.

  // Network: the policy log (blocked and allowed hosts) and the rules.
  property var blockedHosts: []
  property var allowedHosts: []
  property var rules: []
  property double policyAt: 0
  property double rulesAt: 0
  property string policyError: ""
  property string rulesError: ""

  // Tab loads are CLI calls: opening a tab reuses data younger than these
  // limits; `force` (after an action) always reloads, once more when a read
  // that began before the action is still on its way.
  readonly property int policyMaxAge: 15000
  readonly property int catalogMaxAge: 60000
  readonly property int pruneMaxAge: 30000

  function fresh(at, maxAge) { return at > 0 && Date.now() - at < maxAge && Date.now() >= at }

  // Starts a tab's read. proc has `triedAt`, when its last read began, and
  // `again`, which asks for one more after the one that runs.
  function load(proc, force, maxAge) {
    if (demo || !cliAllowed || daemon !== "running") return
    if (proc.running) { if (force) proc.again = true; return }
    if (!force && fresh(proc.triedAt, maxAge)) return
    proc.triedAt = Date.now()
    proc.running = true
  }

  // What stands in a list's place when it has no rows.
  function emptyText(at, error, none) {
    return error !== "" ? "Could not read this: " + error
      : at > 0 ? none
      : signedOut ? "Sign in to Docker to see this."
      : daemon === "running" ? "Loading …"
      : daemon === "stopped" ? "The daemon is not running." : "The daemon does not answer."
  }

  function loadPolicy(force) { load(policyProc, force, policyMaxAge) }

  Process {
    id: policyProc
    property double triedAt: 0
    property bool again: false
    command: svc.batch(25, [["policy", "log", "--json", "--limit", "80"], ["policy", "ls", "--json"]])
    stdout: StdioCollector { id: policyOut; waitForEnd: true }
    stderr: StdioCollector { id: policyErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (policyProc.again) { policyProc.again = false; Qt.callLater(svc.loadPolicy, true) }
      if (svc.demo || !svc.cliAllowed) return
      var replies = Sbx.batchReplies(policyOut.text, policyErr.text, exitCode, 2)
      var log = replies[0]
      svc.policyError = log.error
      if (log.ok) {
        var activity = Sbx.policyActivity(log.json)
        if (JSON.stringify(activity.blocked) !== JSON.stringify(svc.blockedHosts)) svc.blockedHosts = activity.blocked
        if (JSON.stringify(activity.allowed) !== JSON.stringify(svc.allowedHosts)) svc.allowedHosts = activity.allowed
        svc.policyAt = policyProc.triedAt
      }
      var ls = replies[1]
      svc.rulesError = ls.error
      if (ls.ok) {
        svc.rules = ls.json && ls.json.rules instanceof Array ? ls.json.rules.filter(function(r) { return r && typeof r === "object" }) : []
        svc.rulesAt = policyProc.triedAt
      }
    }
  }

  // Setup and Launch: templates, MCP servers and stored secrets (names only;
  // `sbx secret ls` never prints a value).
  property var templates: []
  property var mcpServers: []
  property var mcpGateway: null
  property var secrets: []
  property double templatesAt: 0
  property double mcpAt: 0
  property double secretsAt: 0
  property string templatesError: ""
  property string mcpError: ""
  property string secretsError: ""

  function loadCatalog(force) {
    loadVersion()
    load(catalogProc, force, catalogMaxAge)
  }

  Process {
    id: catalogProc
    property double triedAt: 0
    property bool again: false
    command: svc.batch(30, [["template", "ls", "--json"], ["mcp", "ls", "--json"], ["secret", "ls", "--json"]])
    stdout: StdioCollector { id: catalogOut; waitForEnd: true }
    stderr: StdioCollector { id: catalogErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (catalogProc.again) { catalogProc.again = false; Qt.callLater(svc.loadCatalog, true) }
      if (svc.demo || !svc.cliAllowed) return
      var replies = Sbx.batchReplies(catalogOut.text, catalogErr.text, exitCode, 3)
      function rows(list) { return list instanceof Array ? list.filter(function(r) { return r && typeof r === "object" }) : [] }
      svc.templatesError = replies[0].error
      if (replies[0].ok) {
        svc.templates = rows(Sbx.templateList(replies[0].json))
        svc.templatesAt = catalogProc.triedAt
      }
      svc.mcpError = replies[1].error
      if (replies[1].ok) {
        var mcp = Sbx.mcpList(replies[1].json)
        svc.mcpServers = rows(mcp.servers)
        svc.mcpGateway = mcp.gateway
        svc.mcpAt = catalogProc.triedAt
      }
      svc.secretsError = replies[2].error
      if (replies[2].ok) {
        var s = replies[2].json || {}
        svc.secrets = rows(s.secrets).concat(rows(s.custom_secrets))
        svc.secretsAt = catalogProc.triedAt
      }
    }
  }

  // Setup: `sbx diagnose` (collects daemon diagnostics, takes a few seconds).
  property var health: []
  property var healthSummary: null
  property string healthError: ""
  readonly property bool diagnosing: diagnoseProc.running || demoDiagnose.running

  function diagnose() {
    if (demo) { demoDiagnose.restart(); return }
    if (cliAllowed && !diagnoseProc.running) diagnoseProc.running = true
  }

  Timer {
    id: demoDiagnose
    interval: 1400
    onTriggered: {
      var d = DemoData.build()
      svc.health = d.health
      svc.healthSummary = d.healthSummary
    }
  }

  // The checks of the last run only: an old "all fine" does not stay on the
  // screen when a new run fails.
  Process {
    id: diagnoseProc
    command: svc.batch(60, [["diagnose", "--json"]])
    stdout: StdioCollector { id: diagnoseOut; waitForEnd: true }
    stderr: StdioCollector { id: diagnoseErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (svc.demo) return
      var reply = Sbx.batchReplies(diagnoseOut.text, diagnoseErr.text, exitCode, 1)[0]
      var ok = reply.ok && reply.json !== null && reply.json.checks instanceof Array
      svc.healthError = ok ? "" : reply.error || "sbx gave no readable answer"
      svc.health = ok ? reply.json.checks.filter(function(c) { return c && typeof c === "object" }) : []
      svc.healthSummary = ok && reply.json.summary ? reply.json.summary : null
    }
  }

  // Setup: what `sbx prune` would remove.
  property var pruneCandidates: []
  property double pruneAt: 0
  property string pruneError: ""

  function loadPrune(force) { load(pruneProc, force, pruneMaxAge) }

  Process {
    id: pruneProc
    property double triedAt: 0
    property bool again: false
    command: svc.batch(20, [["prune", "--dry-run", "--json"]])
    stdout: StdioCollector { id: pruneOut; waitForEnd: true }
    stderr: StdioCollector { id: pruneErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (pruneProc.again) { pruneProc.again = false; Qt.callLater(svc.loadPrune, true) }
      if (svc.demo) return
      var reply = Sbx.batchReplies(pruneOut.text, pruneErr.text, exitCode, 1)[0]
      svc.pruneError = reply.error
      if (!reply.ok) return
      var d = reply.json
      svc.pruneCandidates = d && d.would_remove instanceof Array ? d.would_remove.filter(function(c) { return c && typeof c === "object" }) : []
      svc.pruneAt = pruneProc.triedAt
    }
  }

  // ------------------------------------------------------------------ actions
  // Commands that change something (stop, remove, policy rules, …) run as
  // background jobs, one per key: asking for a key that is still running is
  // refused, which guards against double clicks. Their output is read line by
  // line, so a card can show how a Stop or Remove goes. `done(ok, message)`
  // runs when the job ends; the list is refreshed afterwards.
  property var jobs: ({})               // key → { since, last } while it runs
  readonly property string sbxName: Sbx.binName(sbx)

  function isBusy(key) { return jobs[key] !== undefined }

  function setJob(key, info) {
    var next = Object.assign({}, jobs)
    if (info) next[key] = info
    else delete next[key]
    jobs = next
  }

  // "attach" has no process of its own to watch (sbx run hands off to a
  // detached terminal), so its "Starting …" job is cleared here instead of
  // by a job exiting: once the next list confirms the sandbox is running, or
  // after a timeout in case it never comes up.
  readonly property int attachJobTimeout: 25000
  function clearFinishedAttachJobs() {
    var keys = Object.keys(jobs)
    for (var i = 0; i < keys.length; i++) {
      var key = keys[i]
      if (key.indexOf("attach:") !== 0) continue
      var name = key.slice(7)
      var sandbox = sandboxes.find(function(s) { return s.name === name })
      if ((sandbox && sandbox.status === "running") || Date.now() - jobs[key].since > attachJobTimeout) setJob(key, null)
    }
  }

  // The timeout counts also when no list comes: the daemon hangs, or wants a
  // sign-in.
  Timer {
    interval: 1000
    repeat: true
    running: svc.starting && !svc.demo
    onTriggered: svc.clearFinishedAttachJobs()
  }

  // Returns false when the key is busy or the call is not possible (also
  // while usage reports are undecided, see cliAllowed).
  function act(key, argv, seconds, done) {
    if (heldBack(argv) !== "") return false
    var check = Sbx.precheck(argv)
    return startJob(key, check ? checked(seconds || 30, argv, check) : timed(seconds || 30, argv), done, null)
  }

  // read: how to take the output of a command that is no sbx call; what it
  // returns, { how, why }, goes to done in place of ok and message.
  function startJob(key, command, done, read) {
    if (demo || !resolved || !installed || !cliAllowed || isBusy(key)) return false
    var job = jobComp.createObject(svc, { key: key, done: done || null, read: read, command: command })
    setJob(key, { since: Date.now(), last: "" })
    job.running = true
    return true
  }

  // Removes one sandbox, with the secrets stored for it alone. Whatever the
  // list says, the sandbox can start, or give its name to a new one, before
  // the removal arrives. So the conditions go with the request, and the daemon
  // checks them under the lock it also takes to start a sandbox: it must still
  // be the one with this id and, unless `running` says that it may run, must
  // not run or be in use (force=false). `sbx rm` sends the same request, but
  // without a terminal it works only with --force, which removes a running
  // sandbox too. Only daemons from 0.55 on hold a running sandbox back
  // (0.54.1 looks at open sessions only), hence removeProblem.
  // done(how, why): see Sbx.removeReply. Returns false like act().
  readonly property string removeProblem: Sbx.versionAtLeast(serverVersion, 0, 55) ? ""
    : "sbxEnclave removes sandboxes only with sandboxd 0.55 or newer" + (serverVersion !== "" ? " (this one is " + serverVersion + ")" : "")

  function remove(name, id, running, done) {
    if (removeProblem !== "" || !Sbx.isSandboxName(name) || String(id || "") === "") return false
    return startJob("rm:" + name, send(60, "DELETE", "/sandbox/" + encodeURIComponent(name) + "?expected_id=" + encodeURIComponent(id)
      + "&force=" + (running ? "true" : "false") + "&delete_scoped_secrets=true"), done, Sbx.removeReply)
  }

  // One line of sbx output without colour codes; a line that redraws itself
  // with \r gives its last part.
  function cleanLine(data) {
    var parts = String(data || "").split("\r").map(function(p) {
      return p.replace(/\x1b\[[0-9;?]*[ -\/]*[@-~]/g, "").replace(/\x1b\][^\x07\x1b]*(\x07|\x1b\\)?/g, "")
        .replace(/[\x00-\x08\x0b-\x1f\x7f]/g, "").trim()
    }).filter(function(p) { return p !== "" })
    return parts.length ? parts[parts.length - 1] : ""
  }

  // Splits buf+chunk on "\n" and calls onLine for each complete line. With
  // flush (the process just exited), also emits a trailing line that never
  // got its "\n" — plain SplitParser buffers that remainder internally and
  // drops it on exit, which can hide the one line that matters most: sbx's
  // final error. Returns the new buffer (empty when flushed). Of a line that
  // never ends, and of all the lines a job keeps, the last 64 KiB stay
  // (maxText): the error comes last.
  readonly property int maxText: 65536
  function drainLines(buf, chunk, flush, onLine) {
    var lines = String(buf || "").concat(chunk || "").split("\n")
    var rest = lines.pop().slice(-maxText)
    for (var i = 0; i < lines.length; i++) onLine(lines[i])
    if (!flush) return rest
    if (rest !== "") onLine(rest)
    return ""
  }

  // Headings ("── TITLE ──") are not shown as the job's last line, only its
  // own output content is.
  function jobRead(key, data) {
    var info = jobs[key]
    if (!info) return
    var line = cleanLine(data)
    if (line === "" || /^─/.test(line)) return
    setJob(key, { since: info.since, last: line })
  }

  function finishJob(job, exitCode, out, err) {
    setJob(job.key, null)
    pruneProc.triedAt = 0     // what is stopped may have changed: Setup re-reads the dry run
    var target = /^(stop|rm|ports):(.+)$/.exec(job.key)
    if (target) forgetInspect(target[2])
    if (job.read) {
      var reply = job.read(out, exitCode)
      if (job.done) job.done(reply.how, reply.why)
    } else {
      var ok = exitCode === 0
      var message = ok ? Sbx.errorLine(out) : (exitCode === 124 || exitCode === 137
        ? "sbx did not answer in time" : Sbx.errorLine(err) || Sbx.errorLine(out) || "sbx exited with code " + exitCode)
      if (job.done) job.done(ok, message)
    }
    refresh()
    job.destroy()
  }

  Component {
    id: jobComp
    Process {
      id: job
      property string key: ""
      property var done: null
      property var read: null
      property string out: ""
      property string err: ""
      property string outBuf: ""
      property string errBuf: ""
      function onOutLine(line) { job.out = (job.out + line + "\n").slice(-svc.maxText); if (!job.read) svc.jobRead(job.key, line) }
      function onErrLine(line) { job.err = (job.err + line + "\n").slice(-svc.maxText); if (!job.read) svc.jobRead(job.key, line) }
      stdout: SplitParser { splitMarker: ""; onRead: function(data) { job.outBuf = svc.drainLines(job.outBuf, data, false, job.onOutLine) } }
      stderr: SplitParser { splitMarker: ""; onRead: function(data) { job.errBuf = svc.drainLines(job.errBuf, data, false, job.onErrLine) } }
      onExited: function(exitCode) {
        job.outBuf = svc.drainLines(job.outBuf, "", true, job.onOutLine)
        job.errBuf = svc.drainLines(job.errBuf, "", true, job.onErrLine)
        svc.finishJob(job, exitCode, job.out, job.err)
      }
    }
  }

  // ------------------------------------------------------------------ create
  // `sbx create` takes a while (image pull, VM set-up), so it runs on its own
  // and its output is read line by line. sbx gives no percentage, but it heads
  // each step with "── TITLE" and closes it with a line starting with ✓, so
  // Launch shows the step, the seconds so far and the last line. One create at
  // a time.
  //
  // `sbx create` leaves the new sandbox running until sbx notices that no
  // session needs it (the docs give no timeout), so it showed as running for
  // a while after "Create only". With `mayStop` the plugin stops it right
  // away as a last step of its own: created means off until first use. It is
  // a function, asked when the sandbox is there: a create takes minutes, and
  // the sandbox may have been protected by then.
  readonly property var sbxCreateStepTitles: ["RESOLVE SETUP", "PREPARE IMAGE", "CREATE SANDBOX"]   // sbx 0.45
  readonly property string createStopTitle: "STOP SANDBOX"
  property bool createStopAfter: false
  readonly property var createStepTitles: createStopAfter ? sbxCreateStepTitles.concat([createStopTitle]) : sbxCreateStepTitles
  property string createName: ""
  property double createStartedAt: 0
  property string createLast: ""
  property string createError: ""       // the last line sbx marked as an error
  property string createStep: ""        // title of the step in progress
  property int createDone: 0            // steps closed with ✓
  readonly property int createSteps: Math.max(createStepTitles.length, createDone + (createStep !== "" ? 1 : 0))
  readonly property bool creating: createProc.running || createStopProc.running

  // Returns false while a create runs or when sbx is unavailable or too old.
  // `done(ok, message, stopped)` runs at the end. An image can be a few GB, so there is
  // half an hour for it.
  function create(name, argv, done, mayStop) {
    if (demo || !resolved || !installed || !cliAllowed || creating || heldBack(argv) !== "") return false
    createName = String(name || "")
    createStopAfter = !!mayStop
    createProc.mayStop = mayStop || null
    createStartedAt = Date.now()
    createLast = ""
    createError = ""
    createStep = ""
    createDone = 0
    createProc.done = done || null
    createProc.command = timed(1800, argv)
    createProc.running = true
    return true
  }

  function createRead(data) {
    var line = cleanLine(data)
    if (line === "") return
    if (/^─/.test(line)) { createStep = line.replace(/^─+\s*/, ""); return }
    // sbx may print the next heading only when that step is over. A real
    // image pull can print more than 3 checkmark lines (one per layer); cap
    // createDone at sbx's named steps so the track never shows "done" early.
    if (/^✓/.test(line)) {
      createDone = Math.min(createDone + 1, sbxCreateStepTitles.length)
      createStep = createDone < sbxCreateStepTitles.length ? sbxCreateStepTitles[createDone] : ""
    }
    // sbx prints what to try next below the error
    if (/^(error|fatal):/i.test(line)) createError = line
    createLast = line
  }

  Process {
    id: createProc
    property var done: null
    property var mayStop: null
    property string outBuf: ""
    property string errBuf: ""
    stdout: SplitParser { splitMarker: ""; onRead: function(data) { createProc.outBuf = svc.drainLines(createProc.outBuf, data, false, svc.createRead) } }
    stderr: SplitParser { splitMarker: ""; onRead: function(data) { createProc.errBuf = svc.drainLines(createProc.errBuf, data, false, svc.createRead) } }
    onExited: function(exitCode) {
      createProc.outBuf = svc.drainLines(createProc.outBuf, "", true, svc.createRead)
      createProc.errBuf = svc.drainLines(createProc.errBuf, "", true, svc.createRead)
      var ok = exitCode === 0
      var message = ok ? "" : exitCode === 124 || exitCode === 137 ? "it was not done after 30 minutes"
        : Sbx.errorLine(svc.createError) || Sbx.errorLine(svc.createLast) || "sbx exited with code " + exitCode
      if (ok && createProc.mayStop && createProc.mayStop()) {
        svc.createDone = svc.sbxCreateStepTitles.length
        svc.createStep = svc.createStopTitle
        svc.createLast = "Stopping " + svc.createName + " until its first use"
        // the card shows "Stopping …" too, and its Stop button waits
        svc.setJob("stop:" + svc.createName, { since: Date.now(), last: "" })
        createStopProc.command = svc.timed(60, ["stop", "--", svc.createName])
        createStopProc.running = true
        return
      }
      svc.finishCreate(ok, message)
    }
  }

  // The sandbox exists either way; a failed stop only means it keeps running
  // until sbx stops it on its own, which the message says.
  Process {
    id: createStopProc
    stdout: StdioCollector { id: createStopOut; waitForEnd: true }
    stderr: StdioCollector { id: createStopErr; waitForEnd: true }
    onExited: function(exitCode) {
      svc.setJob("stop:" + svc.createName, null)
      if (exitCode === 0) { svc.createDone = svc.createStepTitles.length; svc.finishCreate(true, "", true); return }
      var why = exitCode === 124 || exitCode === 137 ? "sbx did not answer in time"
        : Sbx.errorLine(createStopErr.text) || Sbx.errorLine(createStopOut.text) || "exit code " + exitCode
      svc.finishCreate(true, "It keeps running until sbx stops it on its own (" + why + ").")
    }
  }

  function finishCreate(ok, message, stopped) {
    var done = createProc.done
    createProc.done = null
    createProc.mayStop = null
    pruneProc.triedAt = 0     // what is stopped may have changed: Setup re-reads the dry run
    if (done) done(ok, message, stopped === true)
    refresh()
  }

  // ------------------------------------------------------------------ usage reports
  // The one sbx command that runs before the choice, on a click on "Turn
  // reports off" (UsageNotice, Setup): saving the opt-out. timed() would
  // refuse it. With SBX_NO_TELEMETRY=1, sbx 0.57 saves this one setting in
  // its file itself ("Updated local setting"): it reports nothing and does
  // not start a stopped daemon, which would start with the reports on and
  // keep them until its next start. Without the variable sbx saves it
  // through the daemon and starts one for that. The variable is meant for
  // this step, and nothing else here sets it. A daemon that runs keeps
  // reporting until it restarts (reportsState "restart").
  readonly property bool optingOut: optOutProc.running

  function turnReportsOff(done) {
    if (demo || !resolved || !installed || optOutProc.running) return false
    optOutProc.done = done || null
    optOutProc.running = true
    return true
  }

  Process {
    id: optOutProc
    property var done: null
    command: svc.bounded(60, ["env", "SBX_NO_TELEMETRY=1", svc.sbx, "settings", "set", "telemetry.disabled", "true"])
    stdout: StdioCollector { id: optOutOut; waitForEnd: true }
    stderr: StdioCollector { id: optOutErr; waitForEnd: true }
    onExited: function(exitCode) {
      var ok = exitCode === 0
      var message = ok ? "" : exitCode === 124 || exitCode === 137 ? "sbx did not answer in time"
        : Sbx.errorLine(optOutErr.text) || Sbx.errorLine(optOutOut.text) || "sbx exited with code " + exitCode
      svc.poll(false)       // reads the file again, with its time
      var done = optOutProc.done
      optOutProc.done = null
      if (done) done(ok, message)
    }
  }

  // ------------------------------------------------------------------ cadence
  Timer {
    interval: svc.daemon === "unresponsive" ? (svc.panelOpen ? 15000 : 60000)
      : svc.starting ? 2000 : svc.panelOpen ? 3000 : Math.max(5, svc.refreshSeconds) * 1000
    running: svc.resolved && svc.installed && svc.autoPoll && !svc.demo
    repeat: true
    onTriggered: svc.poll(false)
  }

  // Opening the popup reads afresh; without sbx it looks for it again, so
  // installing sbx while the shell runs needs no restart.
  onPanelOpenChanged: if (panelOpen) {
    if (resolved && !installed) resolve()
    else refresh()
  }

  Component.onCompleted: {
    if (demo) loadDemo()
    resolveProc.running = true
  }
}
