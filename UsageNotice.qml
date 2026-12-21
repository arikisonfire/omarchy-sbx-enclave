pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls as QQC
import Quickshell
import qs.Commons
import qs.Ui
import "Sbx.js" as Sbx

// Asks before sbxEnclave works through sbx while Docker's usage reports are
// on. The sbx CLI reports each command it runs, with the signed-in Docker
// account ID, and its daemon reports each request it gets, until the setting
// telemetry.disabled is saved and, for the daemon, until it starts again
// after that (SbxService). The popup shows this in place of every tab except
// Guide. Three cases (panel.reportsAsk):
//   ask      the reports are on: turn them off, or allow them for sbxEnclave
//   restart  the opt-out is saved, but the daemon that runs started before
//            it and still reports: restart it, or allow sbxEnclave until then
//   check    the opt-out is saved, but sbxEnclave cannot tell whether the
//            daemon follows it (svc.checkReason): restart it, or allow
// Nothing here runs sbx except the opt-out itself, on a click.
Item {
  id: root

  required property var panel
  readonly property var svc: panel.svc
  readonly property bool restart: panel.reportsAsk === "restart"
  readonly property bool check: panel.reportsAsk === "check"
  readonly property bool ask: !restart && !check

  Flickable {
    id: flick
    anchors.fill: parent
    contentWidth: width
    contentHeight: column.implicitHeight
    clip: true
    boundsBehavior: Flickable.StopAtBounds
    interactive: contentHeight > height
    QQC.ScrollBar.vertical: QQC.ScrollBar { policy: QQC.ScrollBar.AsNeeded }

    Column {
      id: column
      width: flick.width - (flick.contentHeight > flick.height ? Style.space(10) : 0)
      spacing: Style.space(10)

      HudHeader {
        width: parent.width
        topGap: 0
        text: "Usage reports"
        trailing: root.restart ? "restart pending" : root.check ? "daemon unclear"
          : root.svc.telemetry === "unknown" ? "setting unknown" : "on"
        trailingAlert: true
        foreground: root.panel.fg
        accent: root.panel.accent
        urgent: root.panel.urgent
        fontFamily: root.panel.ff
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: root.restart ? "sbx commands report nothing now. The daemon still reports until it restarts."
          : root.check ? "sbx commands report nothing now. sbxEnclave cannot tell whether the daemon does too."
          : root.svc.telemetry === "unknown" ? "sbxEnclave could not read sbx's setting for usage reports, so it treats them as on."
          : "sbx reports usage to Docker. That is Docker's default, and it is on here."
        color: root.panel.fg
        font.family: root.panel.ff
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        lineHeight: 1.15
        text: root.restart
          ? "telemetry.disabled is saved, but the daemon that runs started before that, and it reads the setting only when it starts."
            + " Until it starts again, it reports each request it gets, and every tab, button and terminal of sbxEnclave goes through it."
          : root.check
          ? "telemetry.disabled is saved, and the daemon reads it when it starts. So sbxEnclave works through sbx only when it is certain that no daemon runs, or that the one that runs started after the setting was saved. Here it cannot tell: "
            + (root.svc.checkReason || "the check gave no clear answer") + "."
            + (root.svc.placeKnown ? " A daemon that is just starting or stopping clears up within seconds." : "")
          : "The sbx CLI reports each command it runs: which command, whether it worked, how long it took, your operating system and the ID of the Docker account you are signed in with. The sbx daemon reports the requests it gets, such as the reads for the sandbox list. Your prompts and code are not part of it.\n\n"
            + "sbxEnclave works through sbx and its daemon: for the bar icon's count, to fill a tab, to show a sandbox's details, and for every button and terminal it opens. Until you choose, it only checks whether the daemon is up, which the daemon does not report."
        color: root.panel.dim
        font.family: root.panel.ff
        font.pixelSize: Style.font.bodySmall
      }

      // SBX_NO_TELEMETRY in the shell's own environment: sbx 0.57 refuses
      // every command until the opt-out is saved, so allowing would not help.
      Text {
        visible: root.panel.noTelemetryEnv && root.ask
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: root.panel.icons.alert + "  Your session sets SBX_NO_TELEMETRY. sbx 0.57 no longer accepts it and refuses its commands until the opt-out is saved, so turn the reports off here."
        color: root.panel.urgent
        font.family: root.panel.ff
        font.pixelSize: Style.font.caption
      }

      Item { width: 1; height: Style.space(2) }

      // ---- ask: turn off (recommended)
      Row {
        visible: root.ask
        width: parent.width
        spacing: Style.space(14)

        PrimaryButton {
          id: offButton
          enabled: !root.svc.optingOut
          text: root.svc.optingOut ? "Saving …" : "Turn reports off"
          iconText: root.panel.icons.shield
          fontFamily: root.panel.ff
          accent: root.panel.accent
          foreground: root.panel.fg
          onClicked: root.panel.turnReportsOff()
        }
        Text {
          width: parent.width - offButton.width - parent.spacing
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          text: "Saves telemetry.disabled for every sbx call on this computer, yours in a terminal too. sbx commands follow it at once, the daemon from its next start; a stopped daemon stays stopped."
          color: root.panel.dim
          font.family: root.panel.ff
          font.pixelSize: Style.font.caption
        }
      }

      // ---- restart, and check with the daemon at its place: how to apply it now
      Text {
        visible: root.restart || (root.check && root.svc.placeKnown)
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        text: root.check
          ? "If it stays like this, restart the daemon when no sandbox needs it. That stops every running sandbox:"
          : "To apply it now, restart the daemon when no sandbox needs it. That stops every running sandbox:"
        color: root.panel.fg
        font.family: root.panel.ff
        font.pixelSize: Style.font.bodySmall
      }

      CommandLine {
        visible: root.restart || (root.check && root.svc.placeKnown)
        width: parent.width
        command: Sbx.commandLine(["daemon", "restart"], root.svc.sbxName)
        live: false
        foreground: root.panel.fg
        accent: root.panel.accent
        fontFamily: root.panel.ff
      }

      // ---- ask and check: allow (in ask, right below Turn reports off: the
      // hint and the command above are hidden there)
      Row {
        visible: !root.restart
        width: parent.width
        spacing: Style.space(14)

        Button {
          id: allowButton
          enabled: !root.panel.savingReports
          opacity: enabled ? 1 : 0.45
          text: root.panel.savingReports ? "Saving …" : "Allow for sbxEnclave"
          iconText: root.panel.icons.check
          bordered: true
          foreground: root.panel.fg
          fontFamily: root.panel.ff
          fontSize: Style.font.caption
          onClicked: root.panel.setReportsAllowed(true)
        }
        Text {
          width: parent.width - allowButton.width - parent.spacing
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          text: root.check
            ? "Lets sbxEnclave work although the daemon may report each request it gets. Saved as allowUsageReports in shell.json; Setup takes it back."
            : "Keeps Docker's default and lets sbxEnclave work with the reports on. Saved as allowUsageReports in shell.json; Setup takes it back."
          color: root.panel.dim
          font.family: root.panel.ff
          font.pixelSize: Style.font.caption
        }
      }

      // ---- restart: allow until then
      Row {
        visible: root.restart
        width: parent.width
        spacing: Style.space(14)

        Button {
          id: untilButton
          text: "Allow until the daemon restarts"
          iconText: root.panel.icons.check
          bordered: true
          foreground: root.panel.fg
          fontFamily: root.panel.ff
          fontSize: Style.font.caption
          onClicked: root.panel.allowUntilRestart()
        }
        Text {
          width: parent.width - untilButton.width - parent.spacing
          anchors.verticalCenter: parent.verticalCenter
          textFormat: Text.PlainText
          wrapMode: Text.WordWrap
          text: "sbxEnclave works as usual meanwhile, and the daemon reports its requests until the restart. Not saved: after a shell restart, this asks again."
          color: root.panel.dim
          font.family: root.panel.ff
          font.pixelSize: Style.font.caption
        }
      }

      Item { width: 1; height: Style.space(2) }

      Button {
        text: "What Docker collects"
        iconText: root.panel.icons.openIn
        foreground: root.panel.accent
        fontFamily: root.panel.ff
        fontSize: Style.font.caption
        tooltipText: root.panel.telemetryDocs
        onClicked: Quickshell.execDetached(["xdg-open", root.panel.telemetryDocs])
      }
    }
  }
}
