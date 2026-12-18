import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// Bar button for meeting-rec (https://github.com/snouhaud/meeting-rec).
// The plugin holds no audio logic: it starts and stops the meeting-rec command and
// follows its state file. Everything read from that file or from the command is
// untrusted: shown as plain text, only ever passed to commands as separate argv items.
BarWidget {
  id: root
  moduleName: "io.github.snouhaud.meeting-rec"
  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  Commons.Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

  // ---------------------------------------------------------------- settings
  readonly property var languages: ["fr", "en", "es", "de", "auto"]
  readonly property string language: languages.indexOf(String(setting("language", "fr"))) !== -1
    ? String(setting("language", "fr")) : "fr"
  readonly property int speakers: Math.max(0, Math.min(20, parseInt(String(setting("speakers", 0)), 10) || 0))
  readonly property bool diarize: setting("diarize", true) !== false
  readonly property bool review: setting("review", false) === true

  // ---------------------------------------------------------------- state
  readonly property string home: Quickshell.env("HOME") || ""
  readonly property string stateFile: (Quickshell.env("XDG_STATE_HOME") || (home + "/.local/state"))
    + "/meeting-rec/state.json"

  property string recState: "idle"        // idle | recording | transcribing | error
  property string meetingName: ""
  property double startedAt: 0            // ms since epoch
  property int progress: 0
  property string lastNote: ""
  property string lastError: ""
  property var warnings: []
  property bool cliChecked: false
  property bool cliMissing: false
  property bool modelsMissing: false
  property string notesDir: ""
  property string cliVersion: ""          // meeting-rec version, from `status --json`
  property var recordings: []             // from `meeting-rec list --json`, validated
  property string armedAudio: ""          // recording clicked once: the next click retranscribes it
  property double now: Date.now()
  property bool popupOpen: false
  property bool starting: false           // between the click and the first busy state
  property bool startingWork: false       // ...for a retranscription rather than a recording
  property bool stateWatched: false       // the state file has been read at least once

  readonly property bool recording: recState === "recording"
  readonly property bool transcribing: recState === "transcribing"
  readonly property string elapsed: recording && startedAt > 0 ? formatDuration((now - startedAt) / 1000) : ""
  // --review and retranscribe arrived in meeting-rec 0.2.0 and 0.3.0.
  readonly property bool canReview: atLeast(cliVersion, [0, 2, 0])
  readonly property bool canRetranscribe: atLeast(cliVersion, [0, 3, 0])
  readonly property bool canStart: cliChecked && !cliMissing && !modelsMissing
    && (recState === "idle" || recState === "error") && !starting

  // Nerd Font (Material Design) glyphs.
  readonly property string glyphIdle: String.fromCodePoint(0xF0EC3)       // record-circle-outline
  readonly property string glyphRec: String.fromCodePoint(0xF0EC2)        // record-circle
  readonly property string glyphWork: String.fromCodePoint(0xF113D)       // text-recognition
  readonly property string glyphAlert: String.fromCodePoint(0xF05D6)      // alert-circle-outline
  readonly property string glyphStop: String.fromCodePoint(0xF0666)       // stop-circle
  readonly property string glyphNote: String.fromCodePoint(0xF09EE)       // file-document-outline
  readonly property string glyphFolder: String.fromCodePoint(0xF0770)     // folder-open
  readonly property string glyphDoctor: String.fromCodePoint(0xF04D9)     // stethoscope
  readonly property string glyphDownload: String.fromCodePoint(0xF01DA)   // download
  readonly property string glyphRedo: String.fromCodePoint(0xF0450)       // refresh

  function close() { popupOpen = false }

  function atLeast(version, wanted) {
    var v = String(version || "").split(".")
    for (var i = 0; i < wanted.length; i++) {
      var n = parseInt(v[i], 10) || 0
      if (n !== wanted[i]) return n > wanted[i]
    }
    return true
  }

  function formatDuration(sec) {
    var s = Math.max(0, Math.floor(sec))
    var h = Math.floor(s / 3600), m = Math.floor(s % 3600 / 60), r = s % 60
    var mm = (h > 0 && m < 10 ? "0" : "") + m
    return (h > 0 ? h + ":" : "") + mm + ":" + (r < 10 ? "0" : "") + r
  }

  function clip(value, max) {
    return String(value === undefined || value === null ? "" : value).replace(/\s+/g, " ").trim().substring(0, max)
  }

  // Only absolute paths to a Markdown note, without control characters.
  function validNote(p) {
    var s = String(p || "")
    return s.length < 1024 && s.charAt(0) === "/" && /\.md$/.test(s) && !/[\u0000-\u001f]/.test(s)
  }

  // Only absolute paths to an audio file meeting-rec reads, without control characters.
  function validAudio(p) {
    var s = String(p || "")
    return s.length < 1024 && s.charAt(0) === "/" && /\.(wav|flac|ogg|opus|mp3|m4a|mp4|webm)$/i.test(s)
      && !/[\u0000-\u001f]/.test(s)
  }

  function applyRecordings(text) {
    var list = null
    try {
      var raw = String(text || "").trim()
      if (raw.length > 0 && raw.length < 200000) list = JSON.parse(raw)
    } catch (e) {
      list = null
    }
    var clean = []
    if (Array.isArray(list)) {
      for (var i = 0; i < list.length && clean.length < 8; i++) {
        var r = list[i]
        if (!r || typeof r !== "object" || !validAudio(r.audio)) continue
        var t = Date.parse(String(r.started_at || ""))
        var d = parseInt(String(r.duration), 10)
        clean.push({
          audio: String(r.audio),
          name: clip(r.name, 80),
          startedAt: isFinite(t) ? t : 0,
          duration: isFinite(d) && d >= 0 ? d : -1,
          hasNote: validNote(r.note)
        })
      }
    }
    recordings = clean
    if (armedAudio !== "" && !clean.some(function(r) { return r.audio === armedAudio })) armedAudio = ""
  }

  function recordingLabel(r) {
    var when = r.startedAt > 0
      ? new Date(r.startedAt).toLocaleString(Qt.locale(Commons.I18n.formatLocale), Locale.ShortFormat) : "?"
    var label = strings.t("recording.row").arg(when).arg(r.duration >= 0 ? formatDuration(r.duration) : "?").arg(r.name)
    return r.hasNote ? label : strings.t("recording.noNote").arg(label)
  }

  function applyState(text) {
    var obj = null
    try {
      var raw = String(text || "")
      if (raw.length > 0 && raw.length < 100000) obj = JSON.parse(raw)
    } catch (e) {
      obj = null
    }
    if (!obj || typeof obj !== "object") obj = { state: "idle" }
    var st = String(obj.state || "idle")
    recState = ["idle", "recording", "transcribing", "error"].indexOf(st) !== -1 ? st : "idle"
    meetingName = clip(obj.name, 120)
    var t = Date.parse(String(obj.started_at || ""))
    startedAt = isFinite(t) ? t : 0
    var p = parseInt(String(obj.progress || 0), 10)
    progress = isFinite(p) ? Math.max(0, Math.min(100, p)) : 0
    lastNote = validNote(obj.last_note) ? String(obj.last_note) : lastNote
    lastError = clip(obj.error, 300)
    var w = Array.isArray(obj.warnings) ? obj.warnings.slice(0, 5) : []
    var clean = []
    for (var i = 0; i < w.length; i++) clean.push(clip(w[i], 400))
    warnings = clean
    if (recState !== "idle" && recState !== "error") { starting = false; startingWork = false }
    // A stale "recording" left by a crash is corrected by `meeting-rec status`,
    // which runs on every state change (onRecStateChanged).
  }

  // ---------------------------------------------------------------- commands
  // A FileView whose folder did not exist when it was set up (first use, before
  // meeting-rec ever ran) never sees the file appear. Setting the path again
  // once meeting-rec answers arms the watch.
  function rearmStateWatch() {
    if (stateWatched) return
    stateView.path = ""
    stateView.path = root.stateFile
  }

  function probe() {
    if (!statusProcess.running) statusProcess.running = true
  }

  function listRecordings() {
    if (canRetranscribe && !listProcess.running) listProcess.running = true
  }

  // Options shared by start and retranscribe; every value comes from a fixed list or a number.
  function tuningArgs() {
    var args = ["--language", language]
    if (speakers > 0) args.push("--speakers", String(speakers))
    if (!diarize) args.push("--no-diarize")
    if (canReview) args.push(review ? "--review" : "--no-review")
    return args
  }

  // meeting-rec runs as a transient user service, so closing the bar or the shell does not
  // stop a recording or a transcription.
  function runService(args) {
    Quickshell.execDetached(["systemd-run", "--user", "--collect", "--quiet", "--unit=meeting-rec",
                             "--setenv=PATH=" + (Quickshell.env("PATH") || "/usr/bin"), "meeting-rec"]
                            .concat(args))
  }

  function runInTerminal(command) {
    // Fixed command strings only: nothing read from files is interpolated here.
    Quickshell.execDetached(["omarchy-launch-floating-terminal-with-presentation", command])
  }

  function start() {
    if (!cliChecked || cliMissing || recording || transcribing || starting) return
    starting = true
    startTimeout.restart()
    runService(["start", "--notify"].concat(tuningArgs()))
    close()
  }

  // First click arms the row, the second one starts: a retranscription replaces the note
  // and keeps the processor busy for a while.
  function retranscribe(audio) {
    if (!canStart || !canRetranscribe || !validAudio(audio)) return
    if (armedAudio !== audio) { armedAudio = audio; return }
    armedAudio = ""
    starting = true
    startingWork = true
    startTimeout.restart()
    runService(["retranscribe", "--notify"].concat(tuningArgs()).concat(["--", audio]))
    close()
  }

  function stop() {
    if (!recording) return
    Quickshell.execDetached(["meeting-rec", "stop"])
  }

  function toggle() {
    if (recording) stop()
    else if (canStart) start()
    else popupOpen = !popupOpen
  }

  function openNote() {
    if (validNote(lastNote)) Quickshell.execDetached(["xdg-open", lastNote])
    close()
  }

  function openFolder() {
    if (notesDir.charAt(0) === "/") Quickshell.execDetached(["xdg-open", notesDir])
    close()
  }

  function install() {
    runInTerminal("command -v uv >/dev/null || omarchy pkg add uv; uv tool install git+https://github.com/snouhaud/meeting-rec && meeting-rec setup")
    close()
  }

  function setupModels() {
    runInTerminal("meeting-rec setup --language " + language)  // language is one of a fixed list
    close()
  }

  function doctor() {
    runInTerminal("meeting-rec doctor")
    close()
  }

  // ---------------------------------------------------------------- watchers
  FileView {
    id: stateView
    path: root.stateFile
    watchChanges: true
    printErrors: false
    onFileChanged: reload()
    onLoaded: { root.stateWatched = true; root.applyState(text()) }
    onLoadFailed: root.applyState("")
  }

  // Installed? models present? notes folder? Checked at start, when the popup opens,
  // and when a recording ends (state file changes).
  Process {
    id: statusProcess
    running: false
    // Through sh: a missing meeting-rec then exits 127 like any failure, whereas a
    // binary Process cannot start never reports an exit, and the widget would
    // believe the command is there.
    command: ["sh", "-c", "command -v meeting-rec >/dev/null 2>&1 || exit 127; exec meeting-rec status --json"]
    stdout: StdioCollector { id: statusOut; waitForEnd: true }
    onExited: function(exitCode) {
      root.cliChecked = true
      if (exitCode !== 0) { root.cliMissing = true; return }
      root.cliMissing = false
      root.rearmStateWatch()
      try {
        var obj = JSON.parse(String(statusOut.text || "").trim().split("\n").pop())
        root.modelsMissing = Array.isArray(obj.models_missing) && obj.models_missing.length > 0
        root.cliVersion = /^[0-9]+(\.[0-9]+){0,3}$/.test(String(obj.version || "")) ? String(obj.version) : ""
        var dir = String(obj.notes_dir || "")
        root.notesDir = dir.length < 1024 && dir.charAt(0) === "/" ? dir : ""
        root.applyState(JSON.stringify(obj))
      } catch (e) {}
    }
  }

  // Recordings, read only while the card is open: an idle widget runs nothing.
  Process {
    id: listProcess
    running: false
    command: ["sh", "-c", "command -v meeting-rec >/dev/null 2>&1 || exit 127; exec meeting-rec list --json --limit 8"]
    stdout: StdioCollector { id: listOut; waitForEnd: true }
    onExited: function(exitCode) { root.applyRecordings(exitCode === 0 ? listOut.text : "") }
  }

  Component.onCompleted: probe()
  onPopupOpenChanged: {
    armedAudio = ""
    if (popupOpen) { probe(); listRecordings() }
  }
  onCanRetranscribeChanged: if (popupOpen) listRecordings()
  onRecStateChanged: probe()

  // Elapsed time, only while recording.
  Timer {
    interval: 1000
    repeat: true
    running: root.recording
    triggeredOnStart: true
    onTriggered: root.now = Date.now()
  }

  // Safety net while the state file is not watched yet: ask meeting-rec directly.
  Timer {
    interval: 3000
    repeat: true
    running: !root.stateWatched && (root.starting || root.recording || root.transcribing)
    onTriggered: root.probe()
  }

  // The state file arrives within a second or two; if not, look at what happened.
  Timer {
    id: startTimeout
    interval: 8000
    onTriggered: { root.starting = false; root.startingWork = false; root.probe() }
  }

  // ---------------------------------------------------------------- bar button
  WidgetButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    active: root.recording
    dimmed: root.cliChecked && root.cliMissing
    text: root.recording ? root.glyphRec + " " + root.elapsed
      : root.transcribing ? root.glyphWork + " " + root.progress + "%"
      : root.starting ? (root.startingWork ? root.glyphWork : root.glyphRec)
      : root.recState === "error" ? root.glyphAlert
      : root.glyphIdle
    tooltipText: root.popupOpen ? ""
      : root.cliMissing ? strings.t("tooltip.missing")
      : root.recording ? strings.t("tooltip.recording").arg(root.elapsed)
      : root.transcribing ? strings.t("tooltip.transcribing").arg(root.progress)
      : root.recState === "error" ? strings.t("tooltip.error").arg(root.lastError)
      : strings.t("tooltip.idle")
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.RightButton) root.popupOpen = !root.popupOpen
      else root.toggle()
    }
  }

  // ---------------------------------------------------------------- popup
  PopupCard {
    id: popup
    anchorItem: root
    bar: root.bar
    owner: root
    open: root.popupOpen
    contentWidth: popup.fittedContentWidth(Style.space(320))
    contentHeight: popup.fittedContentHeight(column.implicitHeight)

    Column {
      id: column
      width: parent.width
      spacing: Style.space(6)

      Text {
        width: parent.width
        textFormat: Text.PlainText
        text: strings.t("title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.subtitle
        font.bold: true
      }

      Text {
        width: parent.width
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: !root.cliChecked ? strings.t("state.unknown")
          : root.recording ? strings.t("state.recording").arg(root.elapsed) + (root.meetingName ? " · " + root.meetingName : "")
          : root.transcribing ? strings.t("state.transcribing").arg(root.progress) + (root.meetingName ? " · " + root.meetingName : "")
          : root.recState === "error" ? strings.t("state.error") + (root.lastError ? " : " + root.lastError : "")
          : strings.t("state.idle")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      Text {
        width: parent.width
        visible: !root.cliMissing
        textFormat: Text.PlainText
        text: strings.t(root.review && root.canReview ? "settings.review" : "settings").arg(root.language)
          .arg(root.speakers > 0 ? String(root.speakers) : strings.t("speakers.auto"))
        color: Commons.Color.popups.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      // Prerequisites
      Text {
        width: parent.width
        visible: root.cliMissing
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: strings.t("alert.missing")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
      Button {
        width: parent.width
        visible: root.cliMissing
        iconText: root.glyphDownload
        text: strings.t("action.install")
        leftAlign: true
        onClicked: root.install()
      }
      Text {
        width: parent.width
        visible: !root.cliMissing && root.modelsMissing
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: strings.t("alert.models")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }
      Button {
        width: parent.width
        visible: !root.cliMissing && root.modelsMissing
        iconText: root.glyphDownload
        text: strings.t("action.models")
        leftAlign: true
        onClicked: root.setupModels()
      }

      // Warnings from meeting-rec (an app playing on another output…)
      Text {
        width: parent.width
        visible: root.recording && root.warnings.length > 0
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: strings.t("warnings") + "\n" + root.warnings.join("\n")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
      }

      // Actions
      Button {
        width: parent.width
        visible: !root.cliMissing && !root.modelsMissing && !root.transcribing
        iconText: root.recording ? root.glyphStop : root.glyphRec
        text: root.recording ? strings.t("action.stop") : strings.t("action.start")
        active: root.recording
        leftAlign: true
        onClicked: root.recording ? root.stop() : root.start()
      }
      Button {
        width: parent.width
        visible: root.lastNote !== ""
        iconText: root.glyphNote
        text: strings.t("action.lastNote")
        leftAlign: true
        onClicked: root.openNote()
      }
      Button {
        width: parent.width
        visible: root.notesDir !== ""
        iconText: root.glyphFolder
        text: strings.t("action.folder")
        leftAlign: true
        onClicked: root.openFolder()
      }

      // Past recordings, to transcribe again with the current settings
      Text {
        width: parent.width
        visible: root.canRetranscribe && root.canStart && root.recordings.length > 0
        topPadding: Style.space(6)
        textFormat: Text.PlainText
        text: strings.t("recordings.title")
        color: Commons.Color.popups.text
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        font.bold: true
      }
      Repeater {
        model: root.canRetranscribe && root.canStart ? root.recordings : []
        delegate: Button {
          required property var modelData
          width: column.width
          iconText: root.glyphRedo
          text: root.armedAudio === modelData.audio
            ? strings.t("action.confirmRetranscribe").arg(modelData.name)
            : root.recordingLabel(modelData)
          active: root.armedAudio === modelData.audio
          leftAlign: true
          onClicked: root.retranscribe(modelData.audio)
        }
      }
      Text {
        width: parent.width
        visible: root.armedAudio !== ""
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: strings.t("recordings.hint")
        color: Commons.Color.popups.text
        opacity: 0.7
        font.family: Style.font.family
        font.pixelSize: Style.font.body * 0.9
      }

      Button {
        width: parent.width
        visible: !root.cliMissing
        iconText: root.glyphDoctor
        text: strings.t("action.doctor")
        leftAlign: true
        onClicked: root.doctor()
      }

      Text {
        width: parent.width
        visible: !root.recording && !root.transcribing
        textFormat: Text.PlainText
        wrapMode: Text.Wrap
        text: strings.t("hint")
        color: Commons.Color.popups.text
        opacity: 0.6
        font.family: Style.font.family
        font.pixelSize: Style.font.body * 0.9
      }
    }
  }
}
