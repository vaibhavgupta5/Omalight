import QtQuick
import Quickshell
import Quickshell.Io
import qs.Ui

// Bottom-bar icon for Omalight. A left click opens the control popup above
// the icon. The icon is highlighted while the light is on. The popup is an
// Omarchy KeyboardPanel anchored to this button, so it appears next to the
// icon, not at a fixed spot on the screen.
BarWidget {
  id: root
  moduleName: "io.github.vaibhavgupta5.omalight"

  // A third-party widget gets the bar's plugin API as `bar`. That API carries
  // a scoped `shell`, whose serviceFor(own id) returns the service with all the
  // state. A bar widget gets no `shell` property of its own.
  readonly property var pluginShell: bar && bar.shell ? bar.shell : null
  readonly property var directService: pluginShell ? pluginShell.serviceFor("io.github.vaibhavgupta5.omalight") : null
  // Replacement bars (e.g. david.bar) get a service-less facade, so
  // serviceFor() returns null there. Fall back to a proxy that drives the
  // plugin's own IPC (status / lightOn / lightOff / setValue).
  readonly property var service: directService || ipcProxy

  QtObject {
    id: ipcProxy
    property var settings: ({ intensity: 70, width: 28, kelvin: 4000, scope: "all" })
    property bool isOn: false
    property var pending: null
    property var queue: []

    function call(method, arg) {
      queue = queue.concat([[method, arg || ""]])
      pump()
    }
    function pump() {
      if (ipcProc.running || queue.length === 0) return
      var next = queue[0]
      queue = queue.slice(1)
      ipcProc.method = next[0]
      ipcProc.command = ["omarchy-shell", "shell", "call", "io.github.vaibhavgupta5.omalight", next[0], next[1]]
      ipcProc.running = true
    }
    function refresh() { call("status", "") }
    function setLight(on) {
      isOn = on === true
      call(isOn ? "lightOn" : "lightOff", "")
    }
    function update(patch, persist) {
      var merged = {}
      for (var k in settings) merged[k] = settings[k]
      for (var k2 in patch) merged[k2] = patch[k2]
      settings = merged
      var p = pending || {}
      for (var k3 in patch) p[k3] = patch[k3]
      pending = p
      if (persist) flush(); else if (!throttle.running) throttle.start()
    }
    function flush() {
      throttle.stop()
      if (!pending) return
      var payload = JSON.stringify(pending)
      pending = null
      call("setValue", payload)
    }
  }

  Timer { id: throttle; interval: 120; onTriggered: ipcProxy.flush() }

  Process {
    id: ipcProc
    property string method: ""
    stdout: StdioCollector {
      onStreamFinished: {
        if (ipcProc.method !== "status") return
        try {
          var st = JSON.parse(text.trim())
          ipcProxy.isOn = st.enabled === true
          ipcProxy.settings = { intensity: st.intensity, width: st.width, kelvin: st.kelvin, scope: st.scope }
        } catch (e) {}
      }
    }
    onExited: Qt.callLater(ipcProxy.pump)
  }

  // Keep icon state in sync with keybind toggles; only when proxying.
  Timer {
    interval: popupLoader.item && popupLoader.item.open ? 1500 : 10000
    running: !root.directService
    repeat: true
    triggeredOnStart: true
    onTriggered: ipcProxy.refresh()
  }

  implicitWidth: button.implicitWidth
  implicitHeight: button.implicitHeight

  BarIconButton {
    id: button
    anchors.fill: parent
    bar: root.bar
    text: "󰌵"
    active: root.service ? root.service.isOn : false
    tooltipText: root.service && root.service.isOn ? "Omalight: on" : "Omalight: off"
    onPressed: function(mouseButton) {
      if (mouseButton === Qt.LeftButton && popupLoader.item) {
        if (!root.directService && !popupLoader.item.open) ipcProxy.refresh()
        popupLoader.item.open = !popupLoader.item.open
      }
    }
  }

  // The popup is loaded from its file, as the shell loads plugin entries, and
  // wired to the icon and the service once it exists.
  Loader {
    id: popupLoader
    // Bind the live service once the popup exists. A one-time binding made
    // before the loader had an item would never take effect.
    onLoaded: item.service = Qt.binding(function() { return root.service })
  }

  // Create the popup once the bar has been handed to us, so its required
  // properties are set at creation.
  onBarChanged: {
    if (bar && !popupLoader.item)
      popupLoader.setSource(Qt.resolvedUrl("EdgeLightPopup.qml"), {
        anchorItem: button,
        bar: root.bar,
        owner: root
      })
  }


  // Lets the shortcut open the popup: omarchy-shell omalight toggle
  IpcHandler {
    target: "omalight"

    function toggle(): void { if (popupLoader.item) popupLoader.item.open = !popupLoader.item.open }
    function open(): void { if (popupLoader.item) popupLoader.item.open = true }
    function close(): void { if (popupLoader.item) popupLoader.item.open = false }
  }
}
