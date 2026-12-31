import QtQuick
import "PulseBus.js" as Bus
Item {
  id: bridge
  property var panel: null
  property var source: null
  readonly property bool ready: !!panel && panel.acceptNotices
  Binding {
    target: bridge.panel
    property: "inbox"
    when: !!bridge.panel
    value: bridge.source
    restoreMode: Binding.RestoreBindingOrValue
  }
  Component.onCompleted: Bus.connectLink(bridge)
  Component.onDestruction: Bus.disconnectLink(bridge)
}
