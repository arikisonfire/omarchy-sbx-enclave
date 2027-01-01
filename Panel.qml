import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Sbx.js" as Sbx

// sbxEnclave: Docker Sandboxes (sbx) from the bar. The bar mark shows whether
// sandboxes run and whether one waits for a network approval; the popup has
// Sandboxes · Launch · Network · Setup · Guide.
Panel {
  id: root
  moduleName: "io.github.arikisonfire.sbx-enclave"
  ipcTarget: "io.github.arikisonfire.sbx-enclave"
  manageIpc: false

  readonly property string appName: "sbxEnclave"

  // ------------------------------------------------------------------ look
  readonly property color fg: bar ? bar.foreground : Commons.Color.foreground
  readonly property string ff: bar ? bar.fontFamily : Style.font.family
  readonly property color accent: Commons.Color.accent
  readonly property color urgent: bar ? bar.urgent : Commons.Color.urgent
  readonly property color dim: Qt.rgba(fg.r, fg.g, fg.b, 0.62)
  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string pluginDir: decodeURIComponent(String(Qt.resolvedUrl(".")).replace(/^file:\/\//, ""))

  function glyph(cp) { return String.fromCodePoint(cp) }
  readonly property var icons: ({
    play: glyph(0xF040A), console: glyph(0xF018D), stop: glyph(0xF04DB), folder: glyph(0xF024B),
    folderOpen: glyph(0xF0770), folderPlus: glyph(0xF0257), history: glyph(0xF02DA), copy: glyph(0xF018F),
    trash: glyph(0xF01B4), refresh: glyph(0xF0450), plus: glyph(0xF0415), check: glyph(0xF012C),
    close: glyph(0xF0156), alert: glyph(0xF0026), shield: glyph(0xF0498), lan: glyph(0xF0317),
    key: glyph(0xF0306), rocket: glyph(0xF14DE), cube: glyph(0xF01A7), git: glyph(0xF02A2),
    chevronDown: glyph(0xF0140), chevronUp: glyph(0xF0143), power: glyph(0xF0425), restart: glyph(0xF0709),
    broom: glyph(0xF00E2), stethoscope: glyph(0xF04D9), cancel: glyph(0xF073A), swap: glyph(0xF04E1),
    monitor: glyph(0xF0379), login: glyph(0xF0342), text: glyph(0xF0EAF), puzzle: glyph(0xF0A66),
    package: glyph(0xF03D6), magnify: glyph(0xF0349), openIn: glyph(0xF03CC),
    lock: glyph(0xF033E), lockOpen: glyph(0xF0FC6)
  })

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight


  // ------------------------------------------------------------------ data
  // Demo mode (IPC `demo on`): made-up sandboxes, nothing is asked of sbx.
  // A placeholder home, not the real one — this fills the Launch form, and a
  // demo screenshot must never reveal whose machine it was taken on. The form
  // stays light on purpose: with thirteen agent tiles (four rows), a second
  // folder, a port and an MCP server no longer fit the popup's 740 px.
  readonly property string demoHome: "/home/demo"
  property bool demoMode: false
  onDemoModeChanged: {
    disarm()                  // a question about one is none about the other
    spec = demoMode ? Object.assign(defaultSpec(), { path: demoHome + "/Work/webshop-v2" }) : defaultSpec()
  }

  SbxService {
    id: sbxService
    panelOpen: root.opened
    refreshSeconds: Number(root.setting("refreshSeconds", 15)) || 15
    demo: root.demoMode
    reportsAllowed: root.reportsAllowed
  }
  readonly property var svc: sbxService

  // ------------------------------------------------------------------ usage reports
  // sbx and its daemon report to Docker unless telemetry.disabled is saved
  // and the daemon started with it (SbxService). Until then, or until the
  // user allows the reports for sbxEnclave, every tab but Guide shows
  // UsageNotice instead, no sbx command runs and the poll reads only the
  // daemon's health. allowUsageReports is read from shell.json like
  // protectedSandboxes (see protectedFile below); usage-reports.sh writes it.
  // Only the file counts for it, not the `settings` the bar hands in: those
  // are as old as the bar, and a choice taken back must stay taken back.
  readonly property string telemetryDocs: "https://docs.docker.com/sandboxes-cli/faq/#what-telemetry-do-the-cli-and-local-daemon-collect"
  property var fileReports: null        // bool from shell.json, null when unknown
  readonly property bool reportsAllowed: fileReports === true
  // The notice's state: "ask", "restart", "check" or "" (no notice), never
  // in demo mode.
  readonly property string reportsAsk: demoMode || !svc.resolved || !svc.installed || !svc.reportsSettled ? "" : svc.reportsState
  readonly property bool askReports: reportsAsk !== "" && tab !== "guide"
  // sbx 0.57 refuses every command while this is set and the opt-out is not saved
  readonly property bool noTelemetryEnv: {
    var v = Quickshell.env("SBX_NO_TELEMETRY")
    return v !== null && v !== undefined
  }
  readonly property string reportsQuestion: svc.reportsState === "restart"
    ? "The daemon reports until it restarts: restart it when you can, or allow sbxEnclave until then."
    : svc.reportsState === "check"
    ? "sbxEnclave cannot tell yet whether the daemon has applied the opt-out, so it runs no sbx command for now."
    : "First choose how sbx may report usage to Docker: Turn reports off, or Allow for sbxEnclave."

  function turnReportsOff() {
    if (demoMode) { flash("Demo · would run:  " + cmdLine(["settings", "set", "telemetry.disabled", "true"]), false); return }
    var started = svc.turnReportsOff(function(ok, message) {
      if (!ok) { flash("Could not turn the reports off: " + message, true); return }
      // A daemon that starts later reads the setting, and one that started
      // while the file said off (quietDaemon) never reported.
      var quiet = svc.placeKnown && (svc.daemonPresence === "absent" || (svc.daemonId !== "" && svc.daemonId === svc.quietDaemon))
      flash(quiet ? "Saved: neither sbx nor its daemon report to Docker from now on."
                  : "Saved: sbx commands report nothing from now on. The daemon follows after its next restart.", false)
    })
    if (!started) flash("Still saving …", false)
  }

  // Not saved: holds for the daemon that runs now, until it restarts (which
  // makes it read the saved opt-out) or the shell does.
  function allowUntilRestart() {
    if (svc.daemonId === "") { flash("sbxEnclave cannot tell which daemon runs. Try again in a moment.", true); return }
    svc.interimFor = svc.daemonId
    flash("Allowed until the daemon restarts. It reports each request it gets until then.", false)
  }

  readonly property bool savingReports: reportsProc.running

  function setReportsAllowed(on) {
    if (demoMode) { flash("Demo · would " + (on ? "allow usage reports for sbxEnclave" : "ask again about usage reports"), false); return }
    if (!on) svc.interimFor = ""
    if (!on && !reportsAllowed) { flash("sbxEnclave asks again before it works with usage reports on.", false); return }
    if (reportsProc.running) { flash("Still saving the last change …", false); return }
    reportsProc.allow = on
    reportsProc.command = ["bash", pluginDir + "usage-reports.sh", on ? "allow" : "ask"]
    reportsProc.running = true
  }

  Process {
    id: reportsProc
    property bool allow: false
    stderr: StdioCollector { id: reportsErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        protectedFile.reload()
        root.flash(reportsProc.allow ? "Allowed: sbxEnclave works with Docker's usage reports on. Setup takes it back."
                                     : "sbxEnclave asks again before it works with usage reports on.", false)
      } else root.flash("Could not save the choice: " + (Sbx.errorLine(reportsErr.text) || "exit code " + exitCode), true)
    }
  }

  // The tab that was waiting for the choice, the daemon or a sign-in reads
  // its data once it can (later, not inside the poll's onExited).
  Connections {
    target: sbxService
    function onCliAllowedChanged() { if (sbxService.cliAllowed) Qt.callLater(root.loadForTab) }
    function onDaemonChanged() { if (sbxService.daemon === "running") Qt.callLater(root.loadForTab) }
    function onSignedOutChanged() { if (!sbxService.signedOut) Qt.callLater(root.loadForTab) }
  }

  // ------------------------------------------------------------------ view state
  property string tab: "sandboxes"
  readonly property var tabOrder: ["sandboxes", "launch", "network", "setup", "guide"]

  function setTab(t) {
    if (tabOrder.indexOf(t) < 0) return
    tab = t
    loadForTab()
  }

  function loadForTab() {
    if (!opened) return
    if (tab === "network") svc.loadPolicy()
    if (tab === "launch" || tab === "setup") svc.loadCatalog()
    if (tab === "setup") svc.loadPrune()
    if (tab === "guide" || tab === "sandboxes") svc.loadVersion()
  }

  onOpenedChanged: if (opened) { loadForTab(); scan.restart() }

  // ------------------------------------------------------------------ launch spec
  property var spec: defaultSpec()
  property bool advancedOpen: false

  function defaultSpec() {
    return { path: "", agent: "claude", name: "", clone: false, extra: [], cpus: 0, memory: "",
             ports: [], env: [], envFiles: [], template: "", pull: "always", skills: "", mcp: [], kits: [], deny: [] }
  }

  function setSpec(key, value) {
    var next = Object.assign({}, spec)
    next[key] = value
    spec = next
  }

  function advancedSummary() {
    var parts = []
    parts.push(spec.cpus ? spec.cpus + " cpu" : "auto cpu")
    parts.push(spec.memory ? spec.memory : "auto ram")
    if (spec.ports.length) parts.push(spec.ports.length + " port" + (spec.ports.length > 1 ? "s" : ""))
    if (spec.env.length) parts.push(spec.env.length + " var" + (spec.env.length > 1 ? "s" : ""))
    if (spec.envFiles.length) parts.push(spec.envFiles.length + " env file" + (spec.envFiles.length > 1 ? "s" : ""))
    if (spec.template) parts.push("template")
    if (spec.mcp.length) parts.push(spec.mcp.length + " mcp")
    if (spec.deny.length) parts.push(spec.deny.length + " blocked")
    if (spec.kits.length) parts.push(spec.kits.length + " kit" + (spec.kits.length > 1 ? "s" : ""))
    if (spec.pull !== "always") parts.push("pull " + spec.pull)
    if (spec.skills) parts.push("skills " + spec.skills)
    return parts.join(" · ")
  }

  // Whether a sandbox of this name gets a stored key for the service.
  function hasSecret(service, sandboxName) { return Sbx.hasSecret(svc.secrets, service, sandboxName, svc.sandboxes) }

  // ------------------------------------------------------------------ flash line
  property string flashText: ""
  property bool flashAlert: false
  function flash(text, alert) {
    flashText = String(text || "")
    flashAlert = !!alert
    flashTimer.restart()
  }
  Timer { id: flashTimer; interval: 7000; onTriggered: root.flashText = "" }

  // ------------------------------------------------------------------ actions
  function cmdLine(argv) { return Sbx.commandLine(argv, svc.sbxName) }

  // Sandboxes named in the `protectedSandboxes` setting (Sbx.nameList) get
  // no Stop or Remove, are never pruned, and block stopping or restarting the
  // daemon.
  //
  // The value comes from shell.json itself, not only from the `settings` the
  // bar hands in: when the plugin reloads, the bar hands it the entry as it
  // was when the bar was built, without the changes protect.sh made since
  // (those reach a running widget only as patches). The card then shows a
  // stale lock, and unlocking writes nothing new, so it stays. Protection
  // decides what Stop, Remove and Prune may touch, so it follows the file.
  // A file that cannot be read, or that someone saved with a mistake in it,
  // changes nothing: what it said last counts. `setting()` is the fallback
  // for the names while the file has no entry for the widget.
  readonly property string pluginId: "io.github.arikisonfire.sbx-enclave"
  property var fileProtected: null      // names from shell.json, null when unknown

  FileView {
    id: protectedFile
    path: root.home + "/.config/omarchy/shell.json"
    watchChanges: true
    printErrors: false
    onLoaded: {
      var config = text()
      if (!Sbx.configReadable(config)) return
      root.fileProtected = Sbx.protectedSetting(config, root.pluginId, "io.github.arikisonfire.bar-folder")
      root.fileReports = Sbx.reportsSetting(config, root.pluginId, "io.github.arikisonfire.bar-folder")
    }
    onFileChanged: reload()
  }

  // Demo mode protects one made-up sandbox, so that the lock can be seen
  // without touching shell.json.
  readonly property var demoProtected: ["codex-api"]

  readonly property var protectedNames: demoMode ? demoProtected
    : fileProtected !== null ? fileProtected : Sbx.nameList(setting("protectedSandboxes", ""))

  function isProtected(name) {
    return name !== "" && protectedNames.indexOf(String(name)) >= 0
  }

  // The lock on a card: protect.sh changes the setting in shell.json with
  // Omarchy's own helper, and protectedFile reads the new value back.
  readonly property bool protecting: protectProc.running

  function setProtected(name, on) {
    if (demoMode) { flash("Demo · would " + (on ? "protect " : "unprotect ") + name, false); return }
    if (protectProc.running) { flash("Still saving the last change …", false); return }
    protectProc.target = name
    protectProc.on = on
    protectProc.command = ["bash", pluginDir + "protect.sh", on ? "on" : "off", name]
    protectProc.running = true
  }

  Process {
    id: protectProc
    property string target: ""
    property bool on: true
    stderr: StdioCollector { id: protectErr; waitForEnd: true }
    onExited: function(exitCode) {
      if (exitCode === 0) {
        protectedFile.reload()
        root.flash(protectProc.target + (protectProc.on ? " is protected: no Stop, Remove or Prune from here." : " is no longer protected."), false)
      } else root.flash("Could not change the protection: " + (Sbx.errorLine(protectErr.text) || "exit code " + exitCode), true)
    }
  }

  // Two clicks for anything destructive: the first arms the key for a few
  // seconds and says what would happen, the second one runs. A double click
  // is one decision: its second click comes before anyone has read the
  // question, so it does not count. The key holds what the question is
  // about: when that changed meanwhile, the second click asks anew.
  property string armedKey: ""
  property double armedAt: 0
  readonly property int confirmDelay: 500
  Timer { id: armTimer; interval: 5000; onTriggered: root.armedKey = "" }
  function confirmed(key, question) {
    if (armedKey === key) {
      if (Date.now() - armedAt < confirmDelay) return false
      disarm()
      return true
    }
    armedKey = key
    armedAt = Date.now()
    armTimer.restart()
    flash(question + "  Click again to confirm.", true)
    return false
  }
  function disarm() { armedKey = ""; armTimer.stop() }

  // Why a click started nothing. argv: the sbx command it was for, if any.
  function refused(argv) {
    var held = argv ? svc.heldBack(argv) : ""
    if (svc.blockedBy !== "") flash(svc.blockedBy, true)
    else if (!svc.cliAllowed) flash(reportsQuestion, true)
    else if (held !== "") flash(held, true)
    else flash("Still working on the last request …", false)
  }

  // Runs one sbx command in the background and reports the result. Returns
  // whether it started.
  // opts: seconds, ok (text on success), fail (text on failure), after(success)
  function run(key, argv, opts) {
    var o = opts || {}
    if (demoMode) { flash("Demo · would run:  " + cmdLine(argv), false); return false }
    var started = svc.act(key, argv, o.seconds || 30, function(success, message) {
      if (success) flash((o.ok || "Done") + (message && message.length <= 90 && !o.quiet ? "  ·  " + message : ""), false)
      else flash((o.fail || "Failed") + ": " + message, true)
      if (o.after) o.after(success)
    })
    if (!started) refused(argv)
    return started
  }

  // Terminal windows: "tile" opens a tiled TUI window, "float" a floating one
  // that waits for a key when the command ends. A tiled agent terminal gets a
  // per-agent window class (see Sbx.terminalAppId).
  // Returns whether the terminal was opened: not while usage reports are
  // undecided, because the terminal would run sbx with them on.
  function terminal(args, mode, agentId) {
    if (demoMode) { flash("Demo · would open a terminal:  " + cmdLine(args), false); return false }
    if (svc.blockedBy !== "" || !svc.cliAllowed) { refused(); return false }
    var held = svc.heldBack(args)
    if (held !== "") { flash(held, true); return false }
    if (mode === "float") shellFloat(cmdLine(args))
    else {
      var appId = Sbx.terminalAppId(agentId)
      var argv = ["omarchy-launch-tui"]
      if (appId !== "") argv.push("--app-id=" + appId)
      Quickshell.execDetached(argv.concat([svc.sbxName], args))
    }
    // signing in, storing a key or the dashboard change what the tabs show
    if (["login", "secret", "tui"].indexOf(String(args[0])) >= 0) svc.invalidate()
    return true
  }

  // Gives the keyboard back to the popup, e.g. after the field that had it
  // went away with its card.
  function focusKeys() { if (opened) keys.forceActiveFocus() }

  function shellFloat(script) {
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", script])
  }

  function removeKey(sandbox) {
    return ["rm", sandbox.name, sandbox.id, Sbx.statusKind(sandbox.status)].join(":")
  }

  function sandboxAction(kind, sandbox) {
    var name = String(sandbox.name || "")
    var path = (sandbox.workspaces || []).length ? Sbx.splitMount(sandbox.workspaces[0]).path : ""
    if (!Sbx.isSandboxName(name)) { flash("sbxEnclave cannot work with a sandbox of this name. Use sbx in a terminal.", true); return }
    if (kind === "attach" || kind === "shell") {
      // `sbx exec` starts a stopped sandbox first, just like `sbx run`
      if (!terminal(kind === "attach" ? ["run", "--name", name] : ["exec", "-it", name, "bash"], "tile",
                    kind === "attach" ? sandbox.agent : "shell")) return
      // "Starting" until the list says it runs; the service reads the list
      // on every poll meanwhile (SbxService.starting)
      if (sandbox.status !== "running") svc.setJob("attach:" + name, { since: Date.now(), last: "" })
      svc.refresh()
    } else if (kind === "stop") {
      if (isProtected(name)) flash(name + " is protected, so it is not stopped from here (setting protectedSandboxes).", true)
      else run("stop:" + name, ["stop", "--", name], { seconds: 60, ok: "Stopped " + name, fail: "Could not stop " + name, quiet: true })
    } else if (kind === "remove") {
      var stopped = Sbx.statusKind(sandbox.status) === "stopped"
      if (isProtected(name)) flash(name + " is protected, so it is not removed from here (setting protectedSandboxes).", true)
      else if (svc.removeProblem !== "" && !demoMode) flash(svc.removeProblem + ". In a terminal: sbx rm " + name, true)
      else if (confirmed(removeKey(sandbox), "Remove " + name + (stopped ? "" : ", which is " + Sbx.oneLine(sandbox.status, 40).toLowerCase() + ",")
                         + " with everything inside it and the secrets stored for it?")) removeNow(sandbox, !stopped)
      else svc.refresh()       // the second click goes by how it is then
    } else if (kind === "protect") setProtected(name, true)
    else if (kind === "unprotect") {
      if (confirmed("unprotect:" + name, "Unprotect " + name + "? Stop, Remove and Prune work on it again.")) setProtected(name, false)
    } else if (kind === "folder") {
      if (demoMode) flash("Demo · would open " + path, false)
      else if (path.charAt(0) === "/") Quickshell.execDetached(["xdg-open", path])
    } else if (kind === "copy") copyText(name)
  }

  // running: the question said that it is not stopped. Asked about a stopped
  // one, the daemon refuses when it runs by then (SbxService.remove).
  function removeNow(sandbox, running) {
    var name = sandbox.name
    if (demoMode) { flash("Demo · would remove " + name, false); return }
    var started = svc.remove(name, sandbox.id, running, function(how, why) {
      flash(how === "removed" ? "Removed " + name
        : how === "gone" ? name + " was already gone."
        : how === "kept" ? name + " stays: " + why + "."
        : "Could not remove " + name + ": " + why, how !== "removed" && how !== "gone")
    })
    if (!started) refused()
  }

  // Returns whether the command started; done(success) runs when it ended.
  function publishPort(sandbox, spec, done) {
    var name = String(sandbox.name || "")
    var s = String(spec || "").trim()
    var problem = Sbx.portProblem(s)
    if (problem !== "") { flash(problem, true); return false }
    return run("ports:" + name, Sbx.portPublishArgs(name, s, svc.clientVersion || svc.serverVersion),
               { seconds: 60, ok: "Published " + s + " on " + name + ". It is open while the sandbox runs.", fail: "Could not publish " + s, quiet: true, after: done || null })
  }

  // Starting, stopping or restarting the daemon takes a few seconds and
  // otherwise looks like the click did nothing, so while the job runs Setup,
  // the Sandboxes tab and the header say what is going on, with the seconds
  // and sbx's last line.
  property string daemonVerb: ""        // start | stop | restart, of the running daemon job
  readonly property var daemonJob: svc.jobs["daemon"] || null
  readonly property string daemonBusy: !daemonJob ? ""
    : (daemonVerb === "stop" ? "Stopping" : daemonVerb === "restart" ? "Restarting" : "Starting") + " the daemon"
  readonly property int daemonSeconds: daemonTimer.seconds
  readonly property string daemonProgress: !daemonJob ? ""
    : daemonSeconds + " s" + (daemonJob.last ? "  ·  " + daemonJob.last : "")
  ElapsedSeconds { id: daemonTimer; active: root.daemonJob !== null; since: root.daemonJob ? root.daemonJob.since : 0 }

  // Stop and Restart end every sandbox that runs, and sbx has no condition for
  // them. So neither click goes by the list that is there: each one has it
  // read anew first (svc.look) and only then decides. The first asks with what
  // that list says. The second runs the command when nothing else would stop
  // than the question named, and asks again otherwise. While a protected
  // sandbox runs, or the daemon does not say whether one does, nothing is
  // stopped from here.
  property bool daemonLooking: false
  property var daemonNamed: null        // the sandboxes the question named, null when it said "every"

  function daemonAction(action) {
    if (daemonJob) { flash(daemonBusy + " …", false); return }
    if (action === "start") {
      daemonVerb = action
      run("daemon", ["daemon", "start", "-d"], { seconds: 90, ok: "Daemon started", fail: "Could not start the daemon", quiet: true })
      return
    }
    if (daemonLooking) return
    if (!demoMode && (svc.blockedBy !== "" || !svc.cliAllowed)) { refused(); return }
    var key = "daemon:" + action
    var sure = armedKey === key         // the second click of a question
    if (sure && !confirmed(key, "")) return
    var named = sure ? daemonNamed : []
    var demo = demoMode
    // nothing left to find out: the question said "every", and none is protected
    if (sure && named === null && protectedNames.length === 0) { endDaemon(action); return }
    daemonLooking = true
    flash("Checking which sandboxes run …", false)
    flashTimer.stop()         // stays until the answer
    svc.look(function(active) {
      daemonLooking = false
      if (demo !== demoMode) { flash("", false); return }
      var guarded = demoMode ? [] : active === null ? protectedNames : active.filter(isProtected)
      if (guarded.length > 0) {
        flash((active === null ? "Not now: sbxEnclave cannot tell whether " + guarded.join(", ") + " (protected) runs, and this would stop it."
                               : "Not now: " + guarded.join(", ") + (guarded.length > 1 ? " are" : " is") + " protected and running, and this would stop it.")
              + " To do it anyway, in a terminal: sbx daemon " + action, true)
        return
      }
      if (sure && (named === null || (active !== null && active.every(function(name) { return named.indexOf(name) >= 0 })))) {
        endDaemon(action)
        return
      }
      daemonNamed = active
      disarm()
      confirmed(key, (action === "stop" ? "Stop the daemon" : "Restart the daemon")
        + (active === null ? " and every running sandbox?" : active.length ? " and " + active.length + " running sandbox" + (active.length > 1 ? "es" : "") + "?" : "?"))
    })
  }

  // Only from daemonAction, which has made sure.
  function endDaemon(action) {
    daemonVerb = action
    flash("", false)          // from here on the header and the daemon's row say it
    run("daemon", ["daemon", action], { seconds: action === "stop" ? 60 : 90, ok: action === "stop" ? "Daemon stopped" : "Daemon restarted", fail: "Daemon " + action + " failed", quiet: true })
  }

  // Launch attaches in a terminal. Create only runs `sbx create` in the
  // background and then stops the new sandbox (sbx would leave it running
  // for a while), the Launch tab shows the steps, and afterwards the popup
  // turns to the new sandbox's card.
  function launch(argv, attach, agentId) {
    if (attach) { terminal(argv, "tile", agentId); return }
    var held = svc.heldBack(argv)
    if (held !== "") { flash(held, true); return }
    if (demoMode) { flash("Demo · would run:  " + cmdLine(argv), false); return }
    var i = argv.indexOf("--name")
    var name = i >= 0 ? String(argv[i + 1]) : "the sandbox"
    // Only a sandbox we can name gets stopped, and never a protected one.
    var started = svc.create(name, argv, function(ok, message, stopped) {
      if (!ok) { flash("Could not create " + name + ": " + message, true); return }
      flash("Created " + name + (message ? ".  " + message : stopped ? ". It stays stopped until you start it." : ". It runs until sbx stops it on its own."), false)
      setTab("sandboxes")
      sandboxesTab.expandName(name)
    }, i >= 0 ? function() { return !isProtected(name) } : null)
    if (started) return
    if (svc.creating) flash("Still creating " + svc.createName + " …", false)
    else refused()
  }

  function answerApproval(approval, option) {
    var what = Sbx.host(approval.title) + (approval.sandbox ? " for " + approval.sandbox : "")
    run("approval:" + approval.id, ["policy", "approval", "respond", "--option", option, "--", approval.id],
        { ok: option === "allow" ? "Allowed " + what : option === "dismiss" ? "Dismissed the request: " + what : "Answered \"" + option + "\": " + what,
          fail: "Could not answer", quiet: true, after: function() { svc.loadPolicy(true) } })
  }

  // host: what you typed (sbx takes a comma separated list of hosts and
  // patterns), or one plain host from the Activity list. scope: a sandbox, ""
  // for every one. Returns whether the command started; done(success) runs
  // when it ended.
  function addRule(decision, host, scope, done) {
    var h = String(host || "").trim()
    if (h === "") return false
    // sbx lets a deny win over any allow: the new rule would change nothing
    var deny = decision !== "deny" && Sbx.isPlainHost(h) ? Sbx.denyRuleFor(svc.rules, h, scope) : null
    if (deny) {
      flash("Still blocked: the deny rule " + Sbx.ruleTitle(deny) + " wins over any allow. Remove it under Rules first.", true)
      return false
    }
    var argv = ["policy", decision === "deny" ? "deny" : "allow", "network"]
    if (scope) argv.push("--sandbox", scope)
    argv.push("--", h)
    return run("rule:" + decision + ":" + h, argv, { ok: (decision === "deny" ? "Blocked " : "Allowed ") + h + (scope ? " for " + scope : " for every sandbox"),
      fail: "Could not change the rule", quiet: true, after: function(success) {
        svc.loadPolicy(true)
        if (done) done(success)
      } })
  }

  // Adds a permanent deny rule for the sandbox that raised the approval (not
  // whatever scope the separate Rules section happens to have selected),
  // then drops the request (only once the rule is in place, so a failed
  // rule leaves the request waiting instead of silently vanishing; only if
  // the daemon actually offered a "dismiss" option for it).
  function blockApproval(approval) {
    var scope = String(approval.sandbox || "")
    if (!approval.plain || !Sbx.isSandboxName(scope)) { flash("Answer this request in a terminal: sbx policy approval ls", true); return }
    var h = Sbx.ruleHost(approval.title)
    var argv = ["policy", "deny", "network", "--sandbox", scope, "--", h]
    var canDismiss = (approval.options || []).some(function(o) { return o.id === "dismiss" })
    run("rule:deny:" + h, argv, { ok: "Blocked " + h + " for " + scope, fail: "Could not add the rule", quiet: true, after: function(success) {
      svc.loadPolicy(true)
      if (success && canDismiss) answerApproval(approval, "dismiss")
    } })
  }

  // Removing a deny rule lets traffic through again, so it takes two clicks
  // like everything else that cannot be undone from here.
  function removeRule(rule) {
    var label = Sbx.ruleTitle(rule)
    var argv = Sbx.ruleRemoveArgs(rule)
    if (!argv) { flash("Remove this rule in a terminal: sbx policy rm network", true); return }
    if (!confirmed("rule-rm:" + rule.id, "Remove the " + (rule.decision === "deny" ? "deny" : "allow") + " rule " + label + "?")) return
    run("rule-rm:" + rule.id, argv,
        { ok: "Rule removed", fail: "Could not remove the rule", quiet: true, after: function() { svc.loadPolicy(true) } })
  }

  // The same service can have a secret for every sandbox and another one for
  // a single sandbox; the question, the command and the row all go by whose
  // it is (Sbx.secretRemoveArgs).
  function removeSecret(secret) {
    var argv = Sbx.secretRemoveArgs(secret, svc.secrets, svc.sandboxes)
    if (!argv) { flash("Remove this one in a terminal: sbx secret rm", true); return }
    var key = Sbx.secretKey(secret)
    var what = "the " + Sbx.oneLine(secret.name, 60) + " secret stored for " + Sbx.secretOwner(secret, svc.sandboxes)
    if (!confirmed("secret:" + key, "Delete " + what + "?")) return
    run("secret:" + key, argv, { ok: "Deleted " + what, fail: "Could not delete the secret", quiet: true, after: function(success) {
      // Don't make the row wait for the separate, slower catalog reload: a
      // successful delete can't be undone, so drop it from the list now.
      if (success) svc.secrets = svc.secrets.filter(function(s) { return Sbx.secretKey(s) !== key })
      svc.loadCatalog(true)
    } })
  }

  // The last dry run of `sbx prune`, split into what Prune removes and the
  // protected sandboxes it leaves alone.
  function prunePlan() {
    var plan = { remove: [], keep: [] }
    var list = svc.pruneCandidates || []
    for (var i = 0; i < list.length; i++) {
      var name = String(list[i].name || "")
      if (name !== "") (isProtected(name) ? plan.keep : plan.remove).push(name)
    }
    return plan
  }

  function stoppedNow(name) {
    var box = Sbx.findSandbox(svc.sandboxes, name)
    return box !== null && box.status === "stopped"
  }

  // Prune takes two clicks. The first reads the list and the dry run afresh and
  // then asks with exactly the names that would go; clicks while it checks do
  // nothing. The second removes those sandboxes one at a time, each only if it
  // is still the one the question named and still stopped: the daemon itself
  // checks that when it removes (SbxService.remove), because a sandbox can
  // start at any moment. `sbx prune --force` is not used: it cannot spare a
  // protected sandbox, and it removes whatever is stopped when it runs, named
  // in the question or not.
  property double pruneCheckAt: 0
  property var pruneBoxes: []           // { name, id } of those the question named
  readonly property var pruneNames: pruneBoxes.map(function(b) { return b.name })
  property bool pruning: false
  property int pruneFinished: 0         // removed, failed or left alone so far
  property string pruneCurrent: ""      // the one being removed
  property var pruneResult: ({ removed: [], failed: [], left: [] })

  function prune() {
    if (pruning) { flash("Still removing …", false); return }
    if (pruneCheckAt > 0) return
    if (svc.daemon !== "running" && !demoMode) { flash("The daemon is not running.", true); return }
    if (svc.removeProblem !== "" && !demoMode) { flash(svc.removeProblem + ". In a terminal: sbx prune", true); return }
    if (armedKey === "prune") {
      if (!confirmed("prune", "")) return
      if (demoMode) { flash("Demo · would remove " + pruneNames.join(", "), false); return }
      pruneResult = { removed: [], failed: [], left: [] }
      pruning = true
      pruneNext()
      return
    }
    pruneCheckAt = Date.now()
    svc.refresh()
    svc.loadPrune(true)
    flash("Checking which sandboxes are stopped …", false)
    pruneCheck.restart()
  }

  // Asks once the list and the dry run are newer than the first click.
  Timer {
    id: pruneCheck
    interval: 200
    repeat: true
    onTriggered: {
      var fresh = root.demoMode || (root.svc.listAt >= root.pruneCheckAt && root.svc.pruneAt >= root.pruneCheckAt)
      if (!fresh && Date.now() - root.pruneCheckAt < 30000) return
      stop()
      root.pruneCheckAt = 0
      if (!fresh) { root.flash("Could not read which sandboxes are stopped. Try again.", true); return }
      var plan = root.prunePlan()
      var names = plan.remove.filter(function(name) { return root.demoMode || root.stoppedNow(name) })
      var stays = plan.keep.length ? "  Protected, stays: " + plan.keep.join(", ") + "." : ""
      if (names.length === 0) { root.flash("Nothing to remove: no stopped sandbox that is not protected." + stays, false); return }
      root.pruneBoxes = names.map(function(name) { return { name: name, id: root.demoMode ? "" : Sbx.findSandbox(root.svc.sandboxes, name).id } })
      // the number first: the line may be too short for every name, and Setup
      // lists them all right above the button
      root.confirmed("prune", (names.length === 1 ? "Remove " + names[0] + " and the secrets stored for it?"
                               : "Remove " + names.length + " sandboxes and the secrets stored for them: " + names.join(", ") + "?") + stays)
    }
  }

  // One at a time: the daemon opens the keyring for the secrets of each, and
  // many at once are what strained gnome-keyring.
  function pruneNext() {
    var r = pruneResult
    pruneFinished = r.removed.length + r.failed.length + r.left.length
    pruneCurrent = pruneFinished < pruneBoxes.length ? pruneBoxes[pruneFinished].name : ""
    if (pruneCurrent === "") { pruneEnd(""); return }
    if (isProtected(pruneCurrent)) { pruned("left", "protected"); return }
    var started = svc.remove(pruneCurrent, pruneBoxes[pruneFinished].id, false, function(how, why) {
      // no answer: the ones after it would wait for nothing
      if (how === "lost") pruneEnd("Stopped at " + pruneCurrent + ": " + why + ".  ")
      else if (how === "kept") pruned("left", why)
      else if (how === "failed") pruned("failed", why)
      else pruned("removed", "")
    })
    if (!started) pruned("failed", "")
  }

  function pruned(how, why) {
    pruneResult[how].push(pruneCurrent + (why ? " (" + why + ")" : ""))
    pruneNext()
  }

  function pruneEnd(problem) {
    var r = pruneResult
    pruning = false
    svc.loadPrune(true)
    svc.loadCatalog(true)
    flash(problem + "Removed " + (r.removed.length ? r.removed.join(", ") : "nothing")
          + (r.failed.length ? "  ·  failed: " + r.failed.join(", ") : "")
          + (r.left.length ? "  ·  left alone: " + r.left.join(", ") : ""), problem !== "" || r.failed.length > 0)
  }

  function openLog() {
    if (demoMode) { flash("Demo · would open the daemon's log in a terminal", false); return }
    if (svc.daemonLog === "") { flash("The daemon reports no log file.", true); return }
    shellFloat("less +G " + Sbx.shellWord(svc.daemonLog))
  }

  // The demo shows the commands of a current sbx, whatever is installed here,
  // so it keeps them out of the clipboard.
  function mayCopy(text) {
    if (demoMode) flash("Demo · would copy:  " + text, false)
    return !demoMode
  }

  function copyText(text) {
    if (!mayCopy(text)) return
    Quickshell.execDetached(Sbx.copyJob(text))
    flash("Copied  " + text, false)
  }

  // ------------------------------------------------------------------ bar mark
  // How many requests wait, "850+" when there were more than one poll reads.
  readonly property string waiting: svc.approvalsTotal + (svc.approvalsCut ? "+" : "")

  readonly property string tooltip: {
    if (!svc.installed) return appName + " · sbx is not installed"
    if (daemonJob) return appName + " · " + daemonBusy.toLowerCase() + " …"
    if (svc.daemon === "stopped") return appName + " · daemon stopped"
    if (svc.daemon === "unresponsive") return appName + " · the sandbox daemon is not responding"
    if (reportsAsk === "ask") return appName + (svc.daemon === "running" ? " · daemon running" : "") + " · usage reports: your choice, in the popup"
    if (reportsAsk === "restart") return appName + (svc.daemon === "running" ? " · daemon running" : "") + " · usage reports: waiting for a daemon restart"
    if (reportsAsk === "check") return appName + " · usage reports: cannot tell what the daemon does, see the popup"
    if (svc.signedOut && !demoMode) return appName + " · not signed in to Docker"
    var parts = [appName + (demoMode ? " (demo)" : "")]
    parts.push(svc.runningCount + " of " + svc.sandboxes.length + " sandboxes running")
    if (svc.approvalsTotal) parts.push(waiting + " network request" + (svc.approvalsTotal > 1 ? "s" : "") + " waiting")
    if (svc.hungNames.length) parts.push("not responding: " + svc.hungNames.join(", "))
    return parts.join(" · ")
  }

  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    labelVisible: false
    hasVisualContent: true
    fixedWidth: vertical ? -1 : mark.implicitWidth + Style.space(12)
    fixedHeight: vertical ? mark.implicitHeight + Style.space(12) : -1
    tooltipText: root.tooltip
    onPressed: function(b) {
      if (b === Qt.MiddleButton) { root.svc.refresh(); return }
      if (b === Qt.RightButton) { root.setTab(root.svc.approvalsTotal ? "network" : "launch"); root.open(); return }
      root.toggle()
    }

    EnclaveIcon {
      id: mark
      anchors.centerIn: parent
      height: Style.bar.iconCanvas
      width: implicitWidth
      color: button.foreground
      accent: root.accent
      urgent: button.activeColor
      fontFamily: button.fontFamily
      status: root.svc.status
      count: root.svc.runningCount
      pulse: root.svc.status === "alert"
    }
  }

  // ------------------------------------------------------------------ popup
  KeyboardPanel {
    id: panel
    anchorItem: button
    owner: root
    bar: root.bar
    open: root.opened
    focusTarget: keys
    contentWidth: panel.fittedContentWidth(Style.space(640))
    contentHeight: panel.fittedContentHeight(Style.space(720), Style.space(740))

    Item {
      id: keys
      anchors.fill: parent
      focus: true

      readonly property bool editing: (sandboxesTab.visible && sandboxesTab.editing) || (launchTab.visible && launchTab.editing) || (networkTab.visible && networkTab.editing) || (guideTab.visible && guideTab.editing)

      Keys.onPressed: function(event) {
        if (event.key === Qt.Key_Escape) {
          if (keys.editing) keys.forceActiveFocus()
          else root.close()
          event.accepted = true
          return
        }
        if (keys.editing) return
        // Super+S and the like belong to the desktop
        if (event.modifiers & (Qt.ControlModifier | Qt.AltModifier | Qt.MetaModifier)) return
        // A key held down moves the cursor on; it does not open one terminal
        // after the other.
        if (event.isAutoRepeat && [Qt.Key_Down, Qt.Key_Up, Qt.Key_J, Qt.Key_K].indexOf(event.key) < 0) { event.accepted = true; return }
        var n = "12345".indexOf(event.text)
        if (n >= 0 && event.text !== "") { root.setTab(root.tabOrder[n]); event.accepted = true; return }
        if (root.askReports) return
        if (root.tab === "sandboxes") {
          if (event.key === Qt.Key_Down || event.text === "j") { sandboxesTab.move(1); event.accepted = true }
          else if (event.key === Qt.Key_Up || event.text === "k") { sandboxesTab.move(-1); event.accepted = true }
          else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter || event.key === Qt.Key_Space) { sandboxesTab.activate(); event.accepted = true }
          else if (event.text === "o" && sandboxesTab.selected()) { root.sandboxAction("attach", sandboxesTab.selected()); event.accepted = true }
          else if (event.text === "s" && sandboxesTab.selected()) { root.sandboxAction("shell", sandboxesTab.selected()); event.accepted = true }
          else if (event.text === "p" && sandboxesTab.selected()) {
            root.sandboxAction(root.isProtected(sandboxesTab.selected().name) ? "unprotect" : "protect", sandboxesTab.selected())
            event.accepted = true
          }
          else if (event.text === "r") { root.svc.refresh(); event.accepted = true }
          else if (event.text === "n") { root.setTab("launch"); event.accepted = true }
        } else if (root.tab === "guide" && event.text === "/") {
          guideTab.focusSearch()
          event.accepted = true
        }
      }

      // clicking empty panel space hands the keys back from a text field
      MouseArea {
        anchors.fill: parent
        onPressed: function(mouse) { keys.forceActiveFocus(); mouse.accepted = false }
      }

      // ---- hero
      Item {
        id: hero
        width: parent.width
        implicitHeight: Math.max(heroMark.height, heroText.implicitHeight)

        EnclaveIcon {
          id: heroMark
          anchors.left: parent.left
          anchors.verticalCenter: parent.verticalCenter
          height: Math.round(Style.font.display * 1.25)
          width: implicitWidth
          color: root.fg
          accent: root.accent
          urgent: root.urgent
          fontFamily: root.ff
          status: root.svc.status
          count: 0
          pulse: root.opened && (root.svc.status === "alert" || root.svc.status === "running")
        }

        Column {
          id: heroText
          anchors.left: heroMark.right
          anchors.leftMargin: Style.space(14)
          anchors.right: tabs.left
          anchors.rightMargin: Style.space(12)
          anchors.verticalCenter: parent.verticalCenter
          spacing: Style.space(2)

          Text {
            textFormat: Text.PlainText
            text: root.appName + (root.demoMode ? "  ·  demo" : "")
            color: root.fg
            font.family: root.ff
            font.pixelSize: Style.font.title
            font.bold: true
          }
          Text {
            width: parent.width
            elide: Text.ElideRight
            textFormat: Text.PlainText
            text: !root.svc.installed ? "SBX NOT INSTALLED"
              : root.daemonJob ? root.daemonBusy.toUpperCase() + " · " + root.daemonSeconds + " S"
              : root.svc.daemon === "stopped" ? "DAEMON OFFLINE"
              : root.svc.daemon === "unresponsive" ? "DAEMON NOT RESPONDING"
              : root.reportsAsk === "check" ? "USAGE REPORTS: DAEMON UNCLEAR"
              : root.svc.daemon === "unknown" ? "CONNECTING"
              : root.reportsAsk === "ask" ? "USAGE REPORTS: YOUR CHOICE"
              : root.reportsAsk === "restart" ? "USAGE REPORTS: RESTART PENDING"
              : root.svc.signedOut ? "NOT SIGNED IN TO DOCKER"
              : root.svc.runningCount + " RUNNING · " + root.svc.sandboxes.length + " TOTAL" + (root.svc.approvalsTotal ? " · " + root.waiting + " WAITING" : "")
            color: root.daemonJob && root.svc.installed ? root.accent
              : root.svc.status === "alert" || root.svc.status === "missing" || root.svc.signedOut ? root.urgent : root.dim
            font.family: root.ff
            font.pixelSize: Style.font.caption
            font.bold: true
            font.letterSpacing: 1.2
          }
        }

        HudTabs {
          id: tabs
          anchors.right: parent.right
          anchors.verticalCenter: parent.verticalCenter
          foreground: root.fg
          accent: root.accent
          urgent: root.urgent
          fontFamily: root.ff
          value: root.tab
          tabs: [
            { value: "sandboxes", label: "Sandboxes" },
            { value: "launch", label: "Launch" },
            { value: "network", label: "Network", badge: root.svc.approvalsTotal ? root.waiting : "", alert: true },
            { value: "setup", label: "Setup" },
            { value: "guide", label: "Guide" }
          ]
          onChanged: function(v) { root.setTab(v) }
        }
      }

      // ---- rule under the hero; a light sweeps across when the popup opens
      Item {
        id: rule
        anchors.top: hero.bottom
        anchors.topMargin: Style.space(12)
        width: parent.width
        height: Math.max(1, Style.space(1))
        clip: true

        Rectangle {
          anchors.fill: parent
          color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.14)
        }
        Rectangle {
          id: sweep
          width: parent.width * 0.35
          height: parent.height + 1
          x: -width
          gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0.0; color: "transparent" }
            GradientStop { position: 0.5; color: root.accent }
            GradientStop { position: 1.0; color: "transparent" }
          }
        }
        NumberAnimation {
          id: scan
          target: sweep
          property: "x"
          from: -sweep.width
          to: rule.width
          duration: 900
          easing.type: Easing.InOutQuad
        }
      }

      // Messages get a fixed two-line slot: one that comes or goes never moves
      // the tab below, so a button stays under the pointer. Each line takes
      // whole pixels: with one too few, Text leaves the second line out.
      Text {
        id: flashLine
        anchors.top: rule.bottom
        anchors.topMargin: Style.space(8)
        width: parent.width
        height: Math.ceil(flashMetrics.lineSpacing) * 2
        textFormat: Text.PlainText
        wrapMode: Text.WrapAnywhere
        maximumLineCount: 2
        elide: Text.ElideRight
        text: root.flashText
        color: root.flashAlert ? root.urgent : root.accent
        font.family: root.ff
        font.pixelSize: Style.font.caption

        FontMetrics { id: flashMetrics; font: flashLine.font }
      }

      // ---- tab bodies
      Item {
        id: body
        anchors.top: flashLine.bottom
        anchors.topMargin: Style.space(4)
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.bottom: parent.bottom

        SandboxesTab {
          id: sandboxesTab
          anchors.fill: parent
          visible: root.tab === "sandboxes" && !root.askReports
          panel: root
        }
        LaunchTab {
          id: launchTab
          anchors.fill: parent
          visible: root.tab === "launch" && !root.askReports
          panel: root
        }
        NetworkTab {
          id: networkTab
          anchors.fill: parent
          visible: root.tab === "network" && !root.askReports
          panel: root
        }
        SetupTab {
          id: setupTab
          anchors.fill: parent
          visible: root.tab === "setup" && !root.askReports
          panel: root
        }
        GuideTab {
          id: guideTab
          anchors.fill: parent
          visible: root.tab === "guide"
          panel: root
        }
        UsageNotice {
          anchors.fill: parent
          visible: root.askReports
          panel: root
        }
      }
    }
  }

  // ------------------------------------------------------------------ IPC
  IpcHandler {
    target: root.ipcTarget
    function open(): void { root.open() }
    function close(): void { root.close() }
    function show(tab: string): void { if (tab) root.setTab(tab); root.open() }
    function hide(): void { root.close() }
    function toggle(): void { root.toggle() }
    function refresh(): string { root.svc.refresh(); return "ok" }
    function status(): string { return root.tooltip }

    // open the popup on Sandboxes with one card unfolded
    function expand(name: string): void {
      root.setTab("sandboxes")
      if (Sbx.isSandboxName(name)) sandboxesTab.expandName(name)
      root.open()
    }

    function demo(on: string): string {
      root.demoMode = on === "on" || on === "true" || on === "1"
      return root.demoMode ? "demo on" : "demo off"
    }
  }
}
