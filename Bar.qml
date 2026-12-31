import Quickshell
import Quickshell.Hyprland
import Quickshell.Io
import Quickshell.Services.Pipewire
import Quickshell.Wayland
import QtQuick
import QtQuick.Effects
import QtQuick.Layouts
import QtQml.Models
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "BarModel.js" as BarModel
import "Meters.js" as Meters
import "PulseBus.js" as Bus

Item {
  id: root
  Commons.Translations { id: pulseStrings; directory: Qt.resolvedUrl("i18n") }

  // The omarchy-shell host injects omarchyPath from OMARCHY_PATH.
  property string omarchyPath: Quickshell.env("OMARCHY_PATH")
  // Injected by the host shell so bar slots can resolve enabled widgets.
  property var barWidgetRegistry: fallbackBarWidgetRegistry
  // Read-only registry view for third-party full bars; the built-in bar does
  // not otherwise need it, but declaring it keeps clone construction atomic.
  property var pluginRegistry: null
  // Injected by the host shell every time shell.json is reloaded. Holds the
  // `bar:` subtree: position, background, layout. The host owns file IO;
  // the bar just renders whatever it's handed. The bar font follows the
  // OS-level fontconfig monospace binding — it is not stored in shell.json.
  property var barConfig: ({})
  // Injected by the host shell. Used for shell-wide actions such as opening
  // settings and persisting inline widget state.
  property var shell: null
  // Manifest for the active bar option. Present for custom bars and useful for
  // diagnostics; the built-in bar does not otherwise need it.
  property var manifest: null
  QtObject {
    id: fallbackBarWidgetRegistry
    property var widgets: ({})
    property int revision: 0
    function metadataFor(id) { return null }
  }
  // Mirrors the on-disk `bar-off` flag so the user can hide the bar without
  // killing the entire shell. Hidden panels stay mapped but park off-screen
  // without an exclusion zone; updated by the FileView watcher further down.
  property bool barHidden: false
  readonly property bool sessionLocked: !!(root.shell && root.shell.sessionLocked)
  property string home: Quickshell.env("HOME")
  property string stateHome: home + "/.local/state"
  property string omarchyConfigDir: home + "/.config/omarchy"
  property var fallbackBarConfig: ({
    position: "top",
    background: "none",
    layout: { left: [], centerBegin: [], center: [], centerEnd: [], right: [] }
  })
  property var layoutConfig: fallbackBarConfig.layout
  property bool requestedTransparent: false
  property bool useTransparentForeground: false
  property bool transparent: false
  // A soft edge gradient behind a clear bar when the wallpaper strip cannot
  // hold readable contrast on its own, matching the dock's mist.
  property bool barMist: false
  // The shell has just started. A bar going clear at runtime keeps its
  // background until its text color is known, but at startup there is no bar
  // on screen to keep: holding the background there shows a solid bar for the
  // second the color takes, then drops it. So a starting bar goes clear at
  // once, in the theme's text color until its own arrives.
  property bool starting: true
  // A see-through bar that Hyprland blurs behind (the bar-glassy toggle), so
  // its theme background stays faintly. A transparent bar wins over it.
  property bool glassy: false
  // The look the blur behind the bar was last synced for. A background set by
  // editing shell.json skips the CLI, so the bar syncs Hyprland's blur itself.
  property string glassSyncedLook: ""
  property int barConfigSerial: 0
  property string position: "top"
  // Resolves through fontconfig at paint time (Style.font.family defaults
  // to "monospace"), so changing the system font (via `omarchy-font-set`)
  // updates the bar without a reload.
  property string fontFamily: Style.font.family
  // Bound to the central Color singleton so the bar tracks shell.toml's
  // [bar] section. Property names kept for the rest of this file's bindings.
  property color themeForeground: Commons.Color.bar.text
  property color themeContrastForeground: Commons.Color.background
  property color transparentForeground: Commons.Color.bar.text
  property color foreground: themeForeground
  // While the Quake console is down, a clear or glassy bar fills in with the
  // theme background so it reads as the top of the console panel rather than a
  // strip of dimmed wallpaper, and its text goes back to the theme color. Every
  // screen's bar fills: the text color is one for the whole bar, like the
  // wallpaper-contrast color it replaces, so a screen left clear would show
  // theme text over its wallpaper.
  //
  // The monitor the console is open on, from Hyprland's activespecial events,
  // which land the moment it starts to slide. Moving it between screens can
  // report the open before the close, so a close only counts for its monitor.
  property string consoleMonitor: ""
  readonly property bool consoleShown: consoleMonitor !== ""

  function noteSpecial(workspace, monitorName) {
    if (workspace === "special:qconsole") consoleMonitor = monitorName
    else if (monitorName === consoleMonitor) consoleMonitor = ""
  }

  // 0 with the console up, 1 with it down, on the console's own slide timing
  // (qconsole.lua: specialWorkspaceIn speed 3, Out speed 2, easeOutQuint, which
  // Style.easeOut matches). The fill and the text both follow it, with the
  // bar's and every label's own color fades held off meanwhile: stacked, those
  // chase each other and leave text trailing well behind the icons.
  property real consoleBlend: consoleShown ? 1 : 0
  Behavior on consoleBlend {
    NumberAnimation {
      id: consoleBlendAnimation
      duration: Style.duration(root.consoleShown ? 300 : 200)
      easing.type: Easing.Bezier
      easing.bezierCurve: Style.easeOut
    }
  }
  // A binding, so it is already true when the console flips, before any color
  // moves.
  readonly property bool consoleFading: consoleBlendAnimation.running || consoleBlend !== (consoleShown ? 1 : 0)

  // Alpha is mixed too, so translucent theme text stays translucent.
  property color barForeground: useTransparentForeground ? Util.mix(transparentForeground, themeForeground, consoleBlend) : themeForeground
  property bool foregroundAnimationWanted: true
  readonly property bool foregroundAnimationEnabled: foregroundAnimationWanted && !consoleFading
  property color background: Commons.Color.bar.background
  readonly property color glassBackground: Qt.rgba(background.r, background.g, background.b, Math.min(background.a, 0.35))
  property color urgent: Commons.Color.bar.active

  // A theme change cross-fades the bar's colors. Cycling the background
  // between opaque, glassy and clear jumps, text color included.
  //
  // Everything on the bar that changes color with the theme or the wallpaper
  // moves on this one fade: text, icons, fill and mist. Widgets take
  // barForeground as it comes and add no fade of their own to it, which
  // would chase this one and trail behind.
  readonly property int colorFadeDuration: Style.duration(250)
  readonly property int colorFadeEasing: Easing.OutCubic
  Behavior on barForeground { enabled: root.foregroundAnimationEnabled; ColorAnimation { duration: root.colorFadeDuration; easing.type: root.colorFadeEasing } }
  Behavior on background { ColorAnimation { duration: root.colorFadeDuration; easing.type: root.colorFadeEasing } }
  Behavior on urgent { ColorAnimation { duration: root.colorFadeDuration; easing.type: root.colorFadeEasing } }
  property var tooltipTarget: null
  property var pendingTooltipTarget: null
  property string tooltipText: ""
  property string pendingTooltipText: ""
  property bool tooltipShown: false
  property int tooltipRequest: 0
  property var activePopout: null
  // Where the open panel's card stands, and in which section of the bar, so
  // a panel taking over in the same section can start its card from there.
  property var popoutCard: null

  // The section a panel's widget sits in, the center's pieces counted as one,
  // as keyboard switching between panels counts them.
  function popoutSectionOf(owner) {
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (slot && slot.activeItem === owner) return BarModel.navigationRegions(slot.region).join(" ")
    }
    return ""
  }

  // Reported by the open panel. Only a screen name and four numbers are kept,
  // whoever reports them; the section comes from the bar's own layout.
  function notePopoutCard(card) {
    popoutCard = card ? { screen: String(card.screen || ""), section: popoutSectionOf(activePopout),
                          x: Number(card.x) || 0, y: Number(card.y) || 0,
                          width: Number(card.width) || 0, height: Number(card.height) || 0 } : null
  }

  // The last card, copied, for a panel taking over in the same section: one
  // switching across the bar opens fresh instead of flying the card over it.
  function popoutCardFor(owner) {
    var card = popoutCard
    if (!card || !card.section || card.section !== popoutSectionOf(owner)) return null
    return { screen: card.screen, x: card.x, y: card.y, width: card.width, height: card.height }
  }
  // A widget is being dragged that could go into the tray section, so the
  // tray's drawer opens to show where.
  readonly property bool traySectionDragActive: !!barDragSource && !barDragSource.hostsTraySection
  // An open panel from a widget in the tray section keeps the tray's drawer
  // open, so the panel's widget stays on screen under it.
  readonly property bool traySectionPopoutOpen: {
    var owner = activePopout
    if (!owner) return false
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (slot && slot.activeItem === owner) return slot.region === "tray"
    }
    return false
  }
  property var barDragSource: null
  // Where the dragged widget would land: { slot, after } beside a widget, or
  // { region, after } at an end of a section (see BarModel.centerDropTarget
  // and BarModel.traySectionDropTarget).
  property var barDragTarget: null
  readonly property string barDragRegion: barDragTarget ? (barDragTarget.slot ? barDragTarget.slot.region : barDragTarget.region) : ""
  // Where room is open for the dragged widget (BarModel.dropRoom), and that
  // room's length along the bar.
  property var barDragRoom: null
  property real barDragExtent: 0
  // The room as the dragged widget's ghost draws it: its length along the
  // bar, and across it the widget's own size, as its spacers have.
  readonly property real barDragGhostWidth: vertical ? (barDragSource ? barDragSource.widgetWidth : 0) : barDragExtent
  readonly property real barDragGhostHeight: vertical ? barDragExtent : (barDragSource ? barDragSource.widgetHeight : 0)
  // How much of the room each place holds, keyed "region:index"
  // (BarModel.fadeShares), and so its length there in whole pixels
  // (BarModel.roomLengths). The places holding some of it, as one string,
  // change only as a place opens or closes, so a section's rows aren't worked
  // out again on every frame of a move. The dragged widget's own place is
  // `barDragHome`, where it keeps its room in its slot.
  property var barDragShares: ({})
  readonly property var barDragLengths: BarModel.roomLengths(barDragExtent, barDragShares)
  readonly property string barDragPlaces: Object.keys(barDragShares).filter(function(place) { return barDragShares[place] > 0 }).sort().join(",")
  property string barDragHome: ""
  // The keys each section showed as the drag started (layoutWidgets). They
  // hold while no widget moves about.
  property string barDragKeys: ""
  // The spacers a drag has put in the sections, where a released widget can
  // land (DragSpacer).
  property var dragSpacers: []
  // A released widget's ghost gliding from the pointer to where it lands
  // (settleBarDrag), and how far along it is.
  property var barSettle: null
  property real barSettleProgress: 0
  property var barDragWindow: null
  property var barDragScreen: null
  property url barDragImageUrl: ""
  property real barDragSceneX: 0
  property real barDragSceneY: 0
  property real barDragScreenX: 0
  property real barDragScreenY: 0
  property real barDragOffsetX: 0
  property real barDragOffsetY: 0
  // True once the drag has pulled far enough off the bar that letting go
  // removes the widget instead of moving it. Its room closes meanwhile, as
  // though it were gone already (fadeDragRoom).
  property bool barDragRemoveArmed: false
  // Pulling a widget this far past the bar arms its removal. Generous enough
  // that overshooting a drop keeps reading as a move.
  readonly property real barDragRemoveDistance: Style.spaceReal(48)
  // A widget let go of past that, until its entry is written out of the
  // layout once its poof has played: { key, region, id }.
  property var barRemoval: null
  // The poof a removed widget vanishes in, while it plays: { screen, x, y,
  // width, height, image, seed }, the ghost as it was let go (its center,
  // size and picture) and a seed that lays each poof out a little
  // differently.
  property var barPoof: null
  property bool barMoveActive: false
  property string barMoveCandidate: ""
  property var barMoveWindow: null
  property var barMoveScreen: null
  property var clickTargets: []
  // Every widget's place on every bar surface (ModuleSlot), and every widget
  // itself (WidgetHost), which its slot borrows from its surface's pool.
  property var moduleSlots: []
  property var widgetHosts: []
  property var centerBoxes: []
  property var pluginBarApis: ({})
  // target -> { target, pluginId, clickTarget, popout }. Keyed by object so a
  // registration edits one entry in place instead of copying and rescanning an
  // array in QML; Qt's Map still finds a key by a native linear scan.
  readonly property var pluginObjectOwners: new Map()
  property bool pluginBarApiSyncQueued: false

  Component {
    id: pluginBarApiComponent
    PluginBarApi {
      // The button is one row high. Popovers need the entire screen-specific strip.
      function barSizeFor(screenName) { return root.barSizeFor(screenName) }
    }
  }

  function publicLayoutConfig() {
    return JSON.parse(JSON.stringify(root.layoutConfig || {}))
  }

  function bindPluginBarApi(api) {
    if (!api) return
    api.foreground = Qt.binding(function() { return root.foreground })
    api.barForeground = Qt.binding(function() { return root.barForeground })
    api.background = Qt.binding(function() { return root.background })
    api.urgent = Qt.binding(function() { return root.urgent })
    api.fontFamily = Qt.binding(function() { return root.fontFamily })
    api.position = Qt.binding(function() { return root.position })
    api.vertical = Qt.binding(function() { return root.vertical })
    api.barHidden = Qt.binding(function() { return root.barHidden })
    api.sessionLocked = Qt.binding(function() { return root.sessionLocked })
    api.barSize = Qt.binding(function() { return root.barSize })
    api.transparent = Qt.binding(function() { return root.transparent })
    api.foregroundAnimationEnabled = Qt.binding(function() { return root.foregroundAnimationEnabled })
    api.traySectionDragActive = Qt.binding(function() { return root.traySectionDragActive })
    api.traySectionPopoutOpen = Qt.binding(function() { return root.traySectionPopoutOpen })
    root.syncPluginBarApiObjects(api)
  }

  // Each api keeps its own detached copy of the layout. A flush serialises
  // the layout once and passes the string in so it is not re-serialised for
  // every plugin.
  function syncPluginBarApiObjects(api, layoutSnapshot) {
    if (!api) return
    api.activePopout = root.pluginOwnsBarObject(api.pluginId, root.activePopout)
      ? root.activePopout : (root.activePopout ? api.foreignPopoutMarker : null)
    api.clickTargets = root.pluginClickTargets(api.pluginId)
    api.layoutConfig = layoutSnapshot !== undefined
      ? JSON.parse(layoutSnapshot) : root.publicLayoutConfig()
  }

  function pluginObjectRecord(target) {
    return target ? (pluginObjectOwners.get(target) || null) : null
  }

  function markPluginObject(pluginId, target, role) {
    var key = String(pluginId || "")
    if (!key || !target) return false
    var record = root.pluginObjectRecord(target)
    if (record && record.pluginId !== key) return false
    if (!record) {
      record = { target: target, pluginId: key, clickTarget: false, popout: false }
      pluginObjectOwners.set(target, record)
    }
    record[role] = true
    return true
  }

  function unmarkPluginObject(pluginId, target, role) {
    var key = String(pluginId || "")
    var record = root.pluginObjectRecord(target)
    if (!record || record.pluginId !== key) return
    record[role] = false
    if (!record.clickTarget && !record.popout) pluginObjectOwners.delete(target)
  }

  function pluginOwnsBarObject(pluginId, target) {
    var record = target ? root.pluginObjectRecord(target) : null
    return !!record && record.pluginId === String(pluginId || "")
  }

  function pluginClickTargets(pluginId) {
    var out = []
    for (var i = 0; i < root.clickTargets.length; i++) {
      var target = root.clickTargets[i]
      if (root.pluginOwnsBarObject(pluginId, target)) out.push(target)
    }
    return out
  }

  // Every click target registration, popout change and layout change used to
  // resync every plugin api synchronously. Startup alone is hundreds of
  // registrations, each walking every api and every target, so coalesce them
  // into one resync per event-loop turn (as onWidgetHostsChanged already does
  // for prunePluginBarApis). bindPluginBarApi still syncs a brand-new api
  // directly so a widget never sees an empty api on its first read.
  function schedulePluginBarApiSync() {
    if (pluginBarApiSyncQueued) return
    pluginBarApiSyncQueued = true
    Qt.callLater(root.syncAllPluginBarApiObjects)
  }

  function syncAllPluginBarApiObjects() {
    if (!root || typeof root.syncPluginBarApiObjects !== "function") return
    pluginBarApiSyncQueued = false
    var layoutSnapshot = JSON.stringify(root.layoutConfig || {})
    for (var id in pluginBarApis) {
      var api = pluginBarApis[id]
      if (api) root.syncPluginBarApiObjects(api, layoutSnapshot)
    }
  }

  function registerPluginClickTarget(pluginId, target) {
    if (!root.markPluginObject(pluginId, target, "clickTarget")) return
    root.registerClickTarget(target)
  }

  function unregisterPluginClickTarget(pluginId, target) {
    if (!root.pluginOwnsBarObject(pluginId, target)) return
    root.unregisterClickTarget(target)
    root.unmarkPluginObject(pluginId, target, "clickTarget")
  }

  // A plugin may read api.activePopout right after asking for its popout, so
  // its own api is brought up to date inline; everyone else waits for the
  // coalesced resync.
  function requestPluginPopout(pluginId, owner) {
    if (!root.markPluginObject(pluginId, owner, "popout")) return
    root.requestPopout(owner)
    root.syncPluginBarApiObjects(pluginBarApis[String(pluginId || "")])
  }

  function releasePluginPopout(pluginId, owner) {
    if (!root.pluginOwnsBarObject(pluginId, owner)) return
    root.releasePopout(owner)
    root.unmarkPluginObject(pluginId, owner, "popout")
    root.syncPluginBarApiObjects(pluginBarApis[String(pluginId || "")])
  }

  function pluginBarApiFor(pluginId, moduleName, registered) {
    var key = String(pluginId || "")
    if (!key) return null

    var pluginShell = null
    if (registered && root.shell && typeof root.shell.pluginShellForId === "function") {
      // Only the trusted built-in bar receives ShellRoot and can request a
      // service-capable facade for the widget it is instantiating.
      pluginShell = root.shell.pluginShellForId(moduleName)
    } else if (root.shell && typeof root.shell.pluginShellForBarEntry === "function") {
      // Replacement bars receive a service-less entry facade. Giving an
      // untrusted bar a generic facade factory would let it retrieve another
      // third-party plugin's live service object.
      pluginShell = root.shell.pluginShellForBarEntry(key, moduleName)
    }

    if (pluginBarApis[key]) {
      pluginBarApis[key].shell = pluginShell
      return pluginBarApis[key]
    }

    var api = pluginBarApiComponent.createObject(null, {
      pluginId: key,
      moduleName: String(moduleName || ""),
      shell: pluginShell,
      _showTooltip: function(target, text) { root.showTooltip(target, text) },
      _hideTooltip: function(target) { root.hideTooltip(target) },
      _registerClickTarget: function(target) { root.registerPluginClickTarget(key, target) },
      _unregisterClickTarget: function(target) { root.unregisterPluginClickTarget(key, target) },
      _requestPopout: function(owner) { root.requestPluginPopout(key, owner) },
      _releasePopout: function(owner) { root.releasePluginPopout(key, owner) },
      _switchPanelFrom: function(owner, direction) { return root.switchPanelFrom(owner, direction) },
      _notePopoutCard: function(card) { root.notePopoutCard(card) },
      _popoutCardFor: function(owner) { return root.popoutCardFor(owner) },
      _targetBelongsToWindow: function(target, window) { return root.targetBelongsToWindow(target, window) },
      _moduleWidgets: function(requestedId) {
        return String(requestedId || "") === String(moduleName || "")
          ? root.moduleWidgets(moduleName) : []
      },
      _run: function(command) { root.run(command) }
    })
    if (!api) return null
    root.bindPluginBarApi(api)

    var next = ({})
    for (var id in pluginBarApis) next[id] = pluginBarApis[id]
    next[key] = api
    pluginBarApis = next
    return api
  }

  function pluginBarApiUsed(pluginId) {
    for (var i = 0; i < widgetHosts.length; i++) {
      var host = widgetHosts[i]
      if (host && host.pluginApiId === pluginId) return true
    }
    return false
  }

  function releasePluginObjects(pluginId) {
    var owned = Array.from(pluginObjectOwners.values())
    for (var i = 0; i < owned.length; i++) {
      var record = owned[i]
      if (!record || record.pluginId !== pluginId) continue
      if (record.clickTarget) root.unregisterClickTarget(record.target)
      if (record.popout && root.activePopout === record.target) root.releasePopout(record.target)
      pluginObjectOwners.delete(record.target)
    }
  }

  function prunePluginBarApis() {
    if (!root || typeof root.pluginBarApiUsed !== "function") return
    var next = ({})
    for (var id in pluginBarApis) {
      var api = pluginBarApis[id]
      if (root.pluginBarApiUsed(id)) {
        next[id] = api
        continue
      }
      root.releasePluginObjects(id)
      if (api && typeof api.destroy === "function") api.destroy()
    }
    pluginBarApis = next
  }

  onActivePopoutChanged: schedulePluginBarApiSync()
  onClickTargetsChanged: schedulePluginBarApiSync()
  onLayoutConfigChanged: schedulePluginBarApiSync()
  // A layout written from elsewhere that moves widgets about mid-drag leaves
  // the drag's room in the wrong places, so the drag lets go and the layout
  // stands as written. A widget whose settings change keeps its key
  // (BarModel.layoutWidgets), so that alone leaves the drag be. Later, since
  // the change is still reaching the sections' models.
  onLayoutWidgetsChanged: if (barDragSource && JSON.stringify(layoutWidgets.sections) !== barDragKeys) Qt.callLater(clearBarDrag)
  onWidgetHostsChanged: Qt.callLater(prunePluginBarApis)

  Component.onDestruction: {
    for (var id in pluginBarApis) {
      root.releasePluginObjects(id)
      if (pluginBarApis[id] && typeof pluginBarApis[id].destroy === "function")
        pluginBarApis[id].destroy()
    }
    pluginBarApis = ({})
  }

  function registerClickTarget(target) {
    if (!target || clickTargets.indexOf(target) !== -1) return
    var next = clickTargets.slice()
    next.push(target)
    clickTargets = next
  }

  function unregisterClickTarget(target) {
    var next = clickTargets.filter(function(item) { return item !== target })
    clickTargets = next
  }

  function registerModuleSlot(slot) {
    if (!slot || moduleSlots.indexOf(slot) !== -1) return
    var next = moduleSlots.slice()
    next.push(slot)
    moduleSlots = next
  }

  function unregisterModuleSlot(slot) {
    var next = moduleSlots.filter(function(item) { return item !== slot })
    moduleSlots = next
  }

  function registerWidgetHost(host) {
    if (!host || widgetHosts.indexOf(host) !== -1) return
    widgetHosts = widgetHosts.concat([host])
  }

  function unregisterWidgetHost(host) {
    widgetHosts = widgetHosts.filter(function(item) { return item !== host })
  }

  function registerCenterBox(box) {
    if (!box || centerBoxes.indexOf(box) !== -1) return
    centerBoxes = centerBoxes.concat([box])
  }

  function unregisterCenterBox(box) {
    centerBoxes = centerBoxes.filter(function(item) { return item !== box })
  }

  // The center box drawn on a bar surface. Each surface declares one in the
  // middle of the bar and one beside the right section, and draws one of them.
  function centerBoxFor(window) {
    for (var i = 0; i < centerBoxes.length; i++) {
      var box = centerBoxes[i]
      if (box && box.active && root.sameWindow(box.window, window)) return box
    }
    return null
  }

  // Where a drop lands in the box, in scene coordinates. During a drag it
  // takes in any room the box has opened for the dragged widget, so a drop
  // that lands in the box keeps landing there until the pointer leaves that
  // room, and it reaches the bar's thickness at least, so an empty box,
  // which takes no room, can still be hit.
  function centerBoxDropRect(box) {
    if (!box) return null
    try {
      var point = box.mapToItem(null, 0, 0)
      const z=box.window ? box.window.islandZoom : 1
      return BarModel.centerDropZone({ x: point.x, y: point.y, width: box.width*z, height: box.height*z }, box.crossSize*z, root.vertical)
    } catch (e) {
      return null
    }
  }

  function debugBarGeometry() {
    var out = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.activeItem) continue
      var point = { x: slot.x, y: slot.y }
      try {
        point = slot.mapToItem(null, 0, 0)
      } catch (e) {
      }
      out.push({
        id: slot.moduleName,
        section: slot.region,
        x: Math.round(point.x),
        y: Math.round(point.y),
        width: Math.round(slot.width),
        height: Math.round(slot.height),
        visible: slot.visible === true && slot.width > 0 && slot.height > 0,
        itemVisible: slot.activeItem.visible === true,
        itemWidth: Math.round(slot.activeItem.implicitWidth || 0),
        itemHeight: Math.round(slot.activeItem.implicitHeight || 0)
      })
    }
    return out
  }

  function targetWindow(target) {
    return target && target.QsWindow ? target.QsWindow.window : null
  }

  function targetBelongsToWindow(target, window) {
    return !!target && !!window && targetWindow(target) === window
  }

  function slotWindow(slot) {
    if (!slot) return null
    return targetWindow(slot.activeItem) || targetWindow(slot)
  }

  function sameScreen(left, right) {
    if (!left || !right) return false
    if (left === right) return true
    return !!left.name && !!right.name && left.name === right.name
  }

  function sameWindow(left, right) {
    if (!left || !right) return false
    if (left === right) return true
    return sameScreen(left.screen, right.screen)
  }

  function targetTooltipHovered(target) {
    return !!target && target.visible !== false && target.opacity !== 0 && target.tooltipHovered === true
  }

  function clearTooltip() {
    tooltipTimer.stop()
    if (tooltipShown) tooltipWarmTimer.restart()
    pendingTooltipTarget = null
    pendingTooltipText = ""
    tooltipTarget = null
    tooltipText = ""
    tooltipShown = false
  }

  function clearBarDrag() {
    barDragSource = null
    barDragWindow = null
    barDragScreen = null
    barDragImageUrl = ""
    barDragTarget = null
    barDragRoom = null
    barDragExtent = 0
    barDragKeys = ""
    barDragRemoveArmed = false
    barDragRegrab.stop()
    barSettle = null
    barSettleAnimation.stop()
    // The room closes at once: a drop now fills it, and anything else is
    // already back in place.
    barDragShares = {}
    barDragHome = ""
    roomFader.stop()
    barDragSceneX = 0
    barDragSceneY = 0
    barDragScreenX = 0
    barDragScreenY = 0
    barDragOffsetX = 0
    barDragOffsetY = 0
  }

  function windowScreenPoint(scenePoint, window) {
    var x = scenePoint ? scenePoint.x : 0
    var y = scenePoint ? scenePoint.y : 0
    if (!window || !window.screen) return { x: x, y: y }

    if (root.position === "bottom")
      y += Math.max(0, window.screen.height - window.height)
    else if (root.position === "right")
      x += Math.max(0, window.screen.width - window.width)

    return { x: x, y: y }
  }

  function barDragScreenPoint(scenePoint) {
    return windowScreenPoint(scenePoint, barDragWindow)
  }

  // Split the screen along its diagonals (in normalized space, so widescreens
  // don't bias toward left/right): whichever triangle holds the cursor names
  // the candidate edge.
  function nearestScreenEdge(point, screen) {
    var nx = screen.width > 0 ? Util.clamp(point.x / screen.width, 0, 1) : 0.5
    var ny = screen.height > 0 ? Util.clamp(point.y / screen.height, 0, 1) : 0.5

    var edge = "top"
    var best = ny
    if (1 - ny < best) { edge = "bottom"; best = 1 - ny }
    if (nx < best) { edge = "left"; best = nx }
    if (1 - nx < best) { edge = "right"; best = 1 - nx }
    return edge
  }

  function beginBarMove(window) {
    barMoveWindow = window
    barMoveScreen = window ? window.screen : null
    barMoveCandidate = position
    barMoveActive = true
  }

  function updateBarMove(screenPoint) {
    if (!barMoveActive || !barMoveScreen) return
    barMoveCandidate = nearestScreenEdge(screenPoint, barMoveScreen)
  }

  function clearBarMove() {
    barMoveActive = false
    barMoveCandidate = ""
    barMoveWindow = null
    barMoveScreen = null
  }

  function finishBarMove() {
    var edge = barMoveCandidate
    if (!barMoveActive || !edge || edge === position) {
      clearBarMove()
      return
    }

    clearBarMove()
    setBarPosition(edge)
  }

  function setBarPosition(value) {
    var next = normalizePosition(value)
    if (root.shell && typeof root.shell.mutateShellConfig === "function") {
      root.shell.mutateShellConfig(function(config) {
        if (!Util.isPlainObject(config.bar)) config.bar = {}
        config.bar.position = next
      })
    } else {
      root.position = next
    }
  }

  // A copy of the widget for its ghost and its room to show. A widget that
  // changes size mid-drag is copied again, keeping the last copy until then.
  function captureBarDragGhost(slot) {
    var item = slot && slot.activeItem ? slot.activeItem : null
    if (!item || typeof item.grabToImage !== "function") return

    var grabWidth = Math.max(1, Math.ceil(slot.widgetWidth))
    var grabHeight = Math.max(1, Math.ceil(slot.widgetHeight))
    item.grabToImage(function(result) {
      if (root.barDragSource !== slot || !result || !result.url) return
      root.barDragImageUrl = result.url
    }, Qt.size(grabWidth, grabHeight))
  }

  function requestPopout(owner) {
    if (activePopout === owner) return
    if (activePopout) {
      if ("closeForPopoutSwitch" in activePopout) activePopout.closeForPopoutSwitch()
      else if ("close" in activePopout) activePopout.close()
    }
    activePopout = owner
  }

  function releasePopout(owner) {
    if (activePopout === owner) activePopout = null
  }

  readonly property bool vertical: position === "left" || position === "right"
  readonly property int barSize: vertical ? Style.bar.sizeVertical : (floatingTop ? Math.max(22, Style.bar.sizeHorizontal - 2) : Style.bar.sizeHorizontal)

  // Display cutouts (a camera notch) the platform's own package describes in
  // the fixed platform root, which no environment variable moves. Most machines
  // have none. It is read as the shell starts (blockLoading), so a bar surface
  // knows before it maps whether its screen may have one. See
  // BarModel.parseCutouts.
  // Read synchronously at startup (the FileView blocks loading, so the bar
  // knows before it maps whether its screen may have a cutout), then kept
  // current by its load handlers below. Binding this to the missing flag
  // the handlers write — as it was — loops on every shell start.
  property var displayCutouts: BarModel.parseCutouts(displayCutoutsFile.text())
  FileView {
    id: displayCutoutsFile

    // A file that went away describes nothing, whatever text() still holds.
    property bool missing: false

    path: "/usr/share/omarchy-platform/display-cutouts.json"
    blockLoading: true
    watchChanges: true
    printErrors: false
    onLoaded: {
      missing = false
      root.displayCutouts = BarModel.parseCutouts(text())
    }
    onLoadFailed: {
      missing = true
      root.displayCutouts = []
    }
    onFileChanged: reload()
  }

  // The physical mode Hyprland reports for a screen, as hyprctl monitors does.
  // Qt's whole-number devicePixelRatio can't rebuild it at a fractional scale.
  function panelModeFor(screen) {
    var monitor = screen ? Hyprland.monitorFor(screen) : null
    return monitor ? ({
      width: monitor.width,
      height: monitor.height,
      transform: monitor.lastIpcObject ? monitor.lastIpcObject.transform : 0
    }) : null
  }

  // How thick the bar is on a screen. A top bar shorter than a panel's camera
  // cutout leaves a sliver of every window peeking out beside the camera, so
  // the cutout is this panel's minimum sensible top-bar height. An
  // intentionally taller bar still wins.
  function islandInsetFor(screen) {
    if(!screen || !root.floatingTop || motion.design!==3) return 0
    const panel=root.panelModeFor(screen)
    const actual=BarModel.cutoutTop(root.displayCutouts,screen.name,screen.width,screen.height,screen.devicePixelRatio,panel)
    if(!actual) return 0
    return Math.max(actual,Math.round(Number(Style.bar.notchHeight)||0))
  }

  function thicknessFor(screen) {
    if(root.vertical || !screen) return root.barSize
    if(root.floatingTop && motion.design===3) {
      const strip=root.slimIsland ? root.barSize+7 : 1+Math.ceil((2*root.barSize+22)*(motion.pin ? 1 : motion.zoomFor(screen)))
      return strip+root.islandInsetFor(screen)
    }
    const floor=BarModel.notchFloor(root.displayCutouts,root.position,screen.name,screen.width,screen.height,screen.devicePixelRatio,root.panelModeFor(screen),Style.bar.notchHeight)
    return Math.max(root.barSize+(root.floatingTop ? 5 : 0),floor)
  }

  // Each screen's bar thickness, by screen name: barSize, or more where a notch
  // floor raises a top bar. Toasts and plugins clear the bar by it; barSize
  // stays the configured size the widgets are drawn at.
  readonly property var screenBarSizes: {
    var sizes = ({})
    var screens = Quickshell.screens
    for (var i = 0; i < screens.length; i++) sizes[screens[i].name] = root.thicknessFor(screens[i])
    return sizes
  }

  function barSizeFor(screenName) {
    return BarModel.barSizeFor(root.screenBarSizes, screenName, root.barSize)
  }

  function normalizePosition(value) {
    return BarModel.normalizePosition(value)
  }

  // The shared layout normalization, so the bar host and scriptable config
  // helpers can't drift on entry shape.
  function normalizeLayout(layout) {
    return Util.normalizeLayout(Util.isPlainObject(layout) ? layout : fallbackBarConfig.layout)
  }

  function applyBarConfig() {
    var config = Util.isPlainObject(barConfig) ? barConfig : fallbackBarConfig

    position = normalizePosition(config.position)
    // opaque, glassy or none; a config from before background says
    // transparent instead.
    var look = config.background || (config.transparent === false ? "opaque" : "none")
    setRequestedTransparency(look === "none")
    // A bar going clear waits for its text color before dropping its
    // background, so a glassy one stays glassy until then rather than
    // flashing opaque. Once clear, transparent wins over a stale glassy.
    if (look !== "none") glassy = look === "glassy"
    if (look !== glassSyncedLook) {
      glassSyncedLook = look
      Util.execDetached("omarchy-bar sync-glass")
    }

    // Each widget keeps its key while it stays in the layout, wherever it
    // moves and whatever its settings, so a config write builds just the
    // widgets it adds (layoutWidgets).
    // Append a local control without changing the saved positions of user widgets.
    var displayLayout = normalizeLayout(config.layout)
    displayLayout.left.push({id: "io.github.argo1619.pulse"})
    layoutConfig = displayLayout
    barConfigSerial++
  }

  // Every widget on the bar, each under a key it keeps wherever it moves
  // (BarModel.layoutWidgets): the keys each section shows, in order, and each
  // key's entry. Every bar surface keeps one widget per key in its pool and
  // hands it to the slot of whichever section shows it (WidgetPool).
  property var widgetMemo: ({})
  readonly property var layoutWidgets: BarModel.layoutWidgets(layoutConfig, widgetMemo)

  onBarConfigChanged: applyBarConfig()

  function layoutEntries(region) {
    var serial = barConfigSerial
    var entries = layoutConfig ? layoutConfig[region] : null
    return Array.isArray(entries) ? entries : []
  }

  // Tab order for the panels in one bar region, with the three center
  // sections taken as one. Scoped to a single bar surface so tabbing walks the
  // bar the open panel belongs to instead of hopping the panel to another
  // monitor's copy of the same widget.
  function panelNavigationSlots(region, window) {
    var regions = BarModel.navigationRegions(region)
    var slots = []
    for (var r = 0; r < regions.length; r++) {
      var entries = layoutEntries(regions[r])
      for (var i = 0; i < entries.length; i++) {
        var id = entryId(entries[i])
        for (var j = 0; j < moduleSlots.length; j++) {
          var slot = moduleSlots[j]
          if (!slot || slot.region !== regions[r] || slot.moduleName !== id) continue
          if (window && !sameWindow(slotWindow(slot), window)) continue
          var item = slot.activeItem
          if (!item || item.visible !== true || slot.visible !== true || slot.width <= 0 || slot.height <= 0) continue
          if (typeof item.open !== "function" || typeof item.close !== "function" || item.opened === undefined) continue
          slots.push(slot)
          break
        }
      }
    }
    return slots
  }

  // The Nth panel in a bar region, counted the way the bar reads: layout order,
  // and only the panels actually on screen. A widget with no panel (the tray)
  // and one that is hiding itself are passed over, so the number lands on the
  // Nth panel icon the user can see rather than the Nth layout entry.
  // One-based, because it exists for hotkeys; anything else lands on no slot.
  //
  // Counting any bar surface is enough: every monitor lays its bar out from the
  // one layout, and summoning the id routes through pickPanelSlot, which opens
  // the focused monitor's copy whichever surface was counted.
  function panelWidgetIdAt(region, index) {
    var slots = panelNavigationSlots(String(region || ""), null)
    var slot = slots[Math.round(Number(index)) - 1]
    return slot ? String(slot.moduleName || "") : ""
  }

  function switchPanelFrom(owner, direction) {
    if (!owner) return false

    var currentSlot = null
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (slot && slot.activeItem === owner) {
        currentSlot = slot
        break
      }
    }
    if (!currentSlot) return false

    var slots = panelNavigationSlots(currentSlot.region, slotWindow(currentSlot))
    if (slots.length < 2) return false

    var currentIndex = -1
    for (var j = 0; j < slots.length; j++) {
      if (slots[j] === currentSlot) {
        currentIndex = j
        break
      }
    }
    if (currentIndex < 0) return false

    var step = direction < 0 ? -1 : 1
    var nextSlot = slots[(currentIndex + step + slots.length) % slots.length]
    if (!nextSlot || !nextSlot.activeItem || nextSlot.activeItem === owner) return false

    nextSlot.activeItem.open()
    return true
  }

  // Every live instance of a widget id. A bar surface is built per monitor, so
  // a widget that appears once in the layout is still live once per screen.
  function moduleWidgets(pluginId) {
    var id = String(pluginId || "")
    var items = []
    if (!id) return items
    for (var i = 0; i < widgetHosts.length; i++) {
      var host = widgetHosts[i]
      if (!host || !host.activeItem || host.moduleName !== id) continue
      items.push(host.activeItem)
    }
    return items
  }

  function slotScreenName(slot) {
    var window = slotWindow(slot)
    return window && window.screen ? String(window.screen.name || "") : ""
  }

  // The output Hyprland has focused, which is where a keyboard-summoned panel
  // belongs. Empty until Hyprland reports one, which leaves panel routing on
  // its per-monitor fallback rather than guessing at an output.
  function focusedScreenName() {
    var monitor = Hyprland.focusedMonitor
    return monitor ? String(monitor.name || "") : ""
  }

  // Resolve the live bar-widget instance for a plugin id (e.g. "omarchy.bluetooth").
  // Only widgets that expose popup open/close methods count; plain indicators
  // (clock, workspaces, tray) return null. Used by shell.summon/toggle so
  // panel hotkeys route through the bar instead of a per-target IPC handler
  // that only reaches whichever per-monitor instance claimed the target.
  function findPanelWidget(pluginId) {
    var id = String(pluginId || "")
    if (!id) return null
    var candidates = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.activeItem) continue
      if (slot.moduleName !== id) continue
      var item = slot.activeItem
      if (typeof item.open !== "function" || typeof item.close !== "function" || item.opened === undefined) continue
      candidates.push({ slot: slot, screenName: slotScreenName(slot), opened: item.opened === true })
    }
    // One copy per monitor, some of which may not be drawn. See
    // BarModel.pickPanelSlot for which one a hotkey acts on.
    var chosen = BarModel.pickPanelSlot(candidates, focusedScreenName())
    return chosen ? chosen.activeItem : null
  }

  function summonBarWidget(pluginId) {
    var item = findPanelWidget(pluginId)
    if (!item || typeof item.open !== "function") return false
    item.open()
    return true
  }

  function hideBarWidget(pluginId) {
    var item = findPanelWidget(pluginId)
    if (!item || typeof item.close !== "function") return false
    item.close()
    return true
  }

  function isBarWidgetOpen(pluginId) {
    var item = findPanelWidget(pluginId)
    return !!item && item.opened === true
  }

  function entrySettings(entry) {
    return BarModel.entrySettings(entry)
  }

  function entryId(entry) {
    return BarModel.entryId(entry)
  }

  function moduleString(entry, key, fallback) {
    return BarModel.moduleString(entry, key, fallback)
  }

  function canonicalWidgetId(name) {
    return Util.canonicalWidgetId(name)
  }

  function expandPath(path) {
    return BarModel.expandPath(path, home)
  }

  function customModuleSafeName(name) {
    return BarModel.customModuleSafeName(name)
  }

  function customModuleType(entry) {
    return BarModel.customModuleType(entry)
  }

  function customModuleSource(entry) {
    var source = BarModel.customModulePath(entry, home, omarchyConfigDir)
    return source ? Util.fileUrl(source) : ""
  }

  Component.onCompleted: applyBarConfig()

  function run(command) {
    if (!command) return

    Util.execDetached(command)
  }

  // Steps the bar background from clear to glassy to opaque and around. Through
  // omarchy-bar, which keeps Hyprland's blur behind a glassy bar in step.
  function cycleBackground() {
    Util.execDetached("omarchy-bar background cycle")
  }

  function moduleDropAtScene(scenePoint, sourceSlot) {
    var sourceWindow = root.slotWindow(sourceSlot) || root.barDragWindow
    // A drop lands only over the bar strip.
    if (moduleRemoveDistance(windowScreenPoint(scenePoint, sourceWindow)) > 0) return null

    // The tray cannot go into its own drawer.
    var intoTraySection = !sourceSlot || !sourceSlot.hostsTraySection
    var traySlot = null
    // Each widget's own room; spacers are not widgets. The dragged widget
    // counts too: over its own room it would land back there, and folded
    // away, it still answers at the point it left, which the section's layout
    // keeps placing.
    var candidates = []
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.visible || slot.widgetWidth <= 0 || slot.widgetHeight <= 0) continue
      if (sourceWindow && !root.sameWindow(root.slotWindow(slot), sourceWindow)) continue
      if (slot.region === "tray" && !intoTraySection) continue
      if (intoTraySection && slot.hostsTraySection) traySlot = slot

      var slotPoint = { x: slot.x, y: slot.y }
      try {
        slotPoint = slot.mapToItem(null, 0, 0)
      } catch (e) {
      }

      candidates.push({
        slot: slot,
        region: slot.region,
        x: slotPoint.x,
        y: slotPoint.y,
        width: slot.width*(slot.window ? slot.window.islandZoom : 1),
        height: slot.height*(slot.window ? slot.window.islandZoom : 1)
      })
    }

    // The tray's drawer section works as the center box does: over it, a
    // drop lands among the widgets in it, or in it, and off it they are out
    // of reach.
    if(root.slimIsland) candidates=candidates.filter(r=>r.slot.moduleName!=="io.github.argo1619.pulse")
    var trayRect=root.traySectionDropRect(traySlot,sourceWindow)
    if (sourceSlot && sourceSlot.islandSlot && !root.slimIsland && !sourceSlot.window.centerBesideRight) {
      const split=sourceSlot.window.notchInset+(sourceSlot.window.autoIsland ? 32*sourceSlot.window.islandZoom : 36)
      return BarModel.islandDropTarget(candidates,root.centerBoxDropRect(root.centerBoxFor(sourceWindow)),trayRect,scenePoint,sourceSlot,split,root.barDragRegion)
    }
    var drawer = BarModel.traySectionDropTarget(candidates, trayRect, scenePoint, root.vertical, sourceSlot)
    if (drawer) return drawer
    var onBar = candidates.filter(function(row) { return row.region !== "tray" })
    var box = sourceWindow ? root.centerBoxFor(sourceWindow) : null
    return BarModel.centerDropTarget(onBar, root.centerBoxDropRect(box), scenePoint, root.vertical, sourceSlot)
  }

  // Where a drop lands in the tray's drawer section on a bar surface, in
  // scene coordinates: the section, any room a drag has opened there
  // included, reaching past it by half the bar's thickness either way, short
  // of the tray's own ends (BarModel.sectionDropZone).
  function traySectionDropRect(slot, window) {
    var shown = slot ? slot.traySectionNow() : null
    if (!shown || !window || !window.contentItem) return null
    try {
      var area = slot.widgetRoom
      const zoom=slot.window ? slot.window.islandZoom : 1
      var origin = area.mapToItem(null, shown.x, shown.y)
      var section = { x: origin.x, y: origin.y, width: shown.width*zoom, height: shown.height*zoom }
      var corner = area.mapToItem(null, 0, 0)
      var tray = { x: corner.x, y: corner.y, width: area.width*zoom, height: area.height*zoom }
      var reach = thicknessFor(window.screen)
      return BarModel.sectionDropZone(section, reach, vertical, tray)
    } catch (e) {
      return null
    }
  }

  // Lifts a widget off the bar by the point it was pressed at. Its room is the
  // length the section's layout gives it, which is whole pixels. Its panel
  // closes: placed when it opened, it wouldn't follow the widget anywhere.
  function beginBarDrag(sourceSlot, pressX, pressY) {
    // A widget still poofing away is written out first, so the drag starts
    // from the layout as it will be.
    commitBarRemoval()
    var item = sourceSlot.activeItem
    if (item && item.opened === true && typeof item.close === "function") item.close()
    barDragWindow = targetWindow(sourceSlot.activeItem) || targetWindow(sourceSlot)
    barDragScreen = barDragWindow ? barDragWindow.screen : null
    barDragOffsetX = pressX
    barDragOffsetY = pressY
    captureBarDragGhost(sourceSlot)
    barDragExtent = Math.ceil(vertical ? sourceSlot.widgetHeight : sourceSlot.widgetWidth)
    startDragRoom(sourceSlot)
    barDragSource = sourceSlot
  }

  // A dragged widget that changes size, as a clock ticking over or the
  // indicators revealing do, takes its room and its ghost with it. The ghost's
  // copy of it is taken again once the size settles, rather than on every
  // frame of a widget animating its size.
  function resizeBarDrag() {
    var slot = barDragSource
    if (!slot) return
    var extent = Math.ceil(vertical ? slot.widgetHeight : slot.widgetWidth)
    if (extent === barDragExtent) return
    barDragExtent = extent
    barDragRegrab.restart()
  }

  Timer {
    id: barDragRegrab
    interval: 120
    onTriggered: root.captureBarDragGhost(root.barDragSource)
  }

  Connections {
    target: root.barDragSource
    function onWidgetWidthChanged() { root.resizeBarDrag() }
    function onWidgetHeightChanged() { root.resizeBarDrag() }
  }

  // The room opens where the dragged widget is, which keeps all of it until
  // the room moves away.
  function startDragRoom(sourceSlot) {
    barDragKeys = JSON.stringify(layoutWidgets.sections)
    barDragRoom = BarModel.dropRoom(null, { key: sourceSlot.widgetKey, region: sourceSlot.region }, layoutWidgets.sections, drawnKeys(barDragWindow))
    barDragHome = dragShareKey(barDragRoom)
    var shares = {}
    shares[barDragHome] = 1
    barDragShares = shares
  }

  // Moves the room for the dragged widget to where a drop would land. The
  // place it leaves hands its room over to the new one (fadeDragRoom).
  function moveDragRoom(drop) {
    var source = barDragSource
    if (!source) return
    var next = BarModel.dropRoom(drop, { key: source.widgetKey, region: source.region }, layoutWidgets.sections, drawnKeys(barDragWindow))
    var last = barDragRoom
    barDragRoom = next
    // A widget showing itself just before the dragged one moves where home is.
    if (next.home) barDragHome = dragShareKey(next)
    if (!next || (last && dragShareKey(last) === dragShareKey(next))) return
    fadeDragRoom(0)
    roomFader.start()
  }

  // The keys of the widgets a bar surface draws, as they are now.
  function drawnKeys(window) {
    var drawn = {}
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (slot && slot.visible && slot.widgetWidth > 0 && slot.widgetHeight > 0 && sameWindow(slotWindow(slot), window)) drawn[slot.widgetKey] = true
    }
    return drawn
  }

  function dragShareKey(room) {
    return room ? room.region + ":" + room.index : ""
  }

  // A frame of the room moving, at an even pace: a place hands over the
  // whole room in 120ms.
  // Armed for removal, there is no target: every place gives its room up.
  function fadeDragRoom(seconds) {
    var duration = Style.duration(120)
    var step = duration > 0 ? seconds * 1000 / duration : 1
    var target = barDragRemoveArmed ? "" : dragShareKey(barDragRoom)
    barDragShares = BarModel.fadeShares(barDragShares, target, step)
    if (target ? barDragShares[target] >= 1 : Object.keys(barDragShares).length === 0) roomFader.stop()
  }

  FrameAnimation {
    id: roomFader
    onTriggered: root.fadeDragRoom(frameTime)
  }

  // Where a section's list on a bar surface opens room for the dragged
  // widget, while it is dragged on that surface: each place holding some of
  // the room but the dragged widget's own, which keeps its room in its slot.
  function sectionSpacers(region, window) {
    if (!barDragSource || !barDragPlaces || !window || !sameWindow(barDragWindow, window)) return []
    var places = []
    var held = barDragPlaces.split(",")
    for (var i = 0; i < held.length; i++) {
      var split = held[i].lastIndexOf(":")
      if (held[i] !== barDragHome && held[i].slice(0, split) === region) places.push(Number(held[i].slice(split + 1)))
    }
    return places
  }

  function registerDragSpacer(spacer) {
    dragSpacers = dragSpacers.concat([spacer])
  }

  function unregisterDragSpacer(spacer) {
    dragSpacers = dragSpacers.filter(function(item) { return item !== spacer })
  }

  // Where a released widget lands: the room its drop opened, or its own room
  // when it goes back where it was.
  function dropLandingItem(sourceSlot, room) {
    if (!sourceSlot) return null
    if (!room || room.home) return sourceSlot.widgetRoom
    var sourceWindow = slotWindow(sourceSlot) || barDragWindow
    for (var i = 0; i < dragSpacers.length; i++) {
      var spacer = dragSpacers[i]
      if (spacer && spacer.region === room.region && spacer.place === room.index && sameWindow(spacer.window, sourceWindow)) return spacer
    }
    return null
  }

  // Where letting go of the dragged widget now would move its entry
  // (BarModel.moveEntry): to before the widget the room is before, or the end
  // of the section. Null when it would go back where it was.
  function dragMove() {
    var room = barDragRoom
    var source = barDragSource
    if (!room || room.home || !source) return null
    var sections = layoutWidgets.sections
    var count = (sections[room.region] || []).length
    return {
      key: source.widgetKey,
      from: { region: source.region, index: (sections[source.region] || []).indexOf(source.widgetKey), id: entryId(source.entry) },
      to: { region: room.region, index: room.index < count - (room.region === "left" ? 1 : 0) ? room.index : -1 },
      keys: barDragKeys
    }
  }

  // Lets go of a dragged widget: its ghost glides from the pointer into where
  // it lands, and the move is written once it gets there, so the widget takes
  // its place from where it was let go rather than sliding in from the side.
  function settleBarDrag(sourceSlot) {
    var move = dragMove()
    if (Style.duration(180) === 0) {
      landBarDrag(move)
      return
    }
    barSettle = { source: sourceSlot, move: move, room: move ? barDragRoom : null, fromX: barDragScreenX, fromY: barDragScreenY }
    barSettleProgress = 0
    barSettleAnimation.restart()
  }

  // The ghost follows the landing as it moves, so it arrives where the room
  // ends up even while the room is still moving there. Until the room
  // reaches the landing place, which has no spacer yet, it holds still.
  onBarSettleProgressChanged: {
    var settle = barSettle
    if (!settle) return
    var landing = dropLandingItem(settle.source, settle.room)
    if (!landing) return
    var center = null
    try {
      center = barDragScreenPoint(landing.mapToItem(null, landing.width / 2, landing.height / 2))
    } catch (e) {
      return
    }
    var toX = center.x - barDragGhostWidth / 2 + barDragOffsetX
    var toY = center.y - barDragGhostHeight / 2 + barDragOffsetY
    barDragScreenX = settle.fromX + (toX - settle.fromX) * barSettleProgress
    barDragScreenY = settle.fromY + (toY - settle.fromY) * barSettleProgress
  }

  NumberAnimation {
    id: barSettleAnimation
    target: root
    property: "barSettleProgress"
    from: 0
    to: 1
    duration: Style.duration(180)
    easing.type: Easing.OutCubic
    onFinished: root.finishBarSettle()
  }

  // Lands a settling widget now: when its ghost arrives, or when a new press
  // can't wait for it.
  function finishBarSettle() {
    var settle = barSettle
    if (!settle) return
    barSettle = null
    barSettleAnimation.stop()
    landBarDrag(settle.move)
  }

  // Writes where a dragged widget landed, unless widgets have moved about
  // since the drag started: a write from elsewhere that the drag hasn't let
  // go for yet (onLayoutWidgetsChanged) would put it in the wrong place. Every
  // widget keeps its own instance through the move, the dragged one too,
  // whatever else shares its id (BarModel.layoutWidgets).
  function landBarDrag(move) {
    clearBarDrag()
    if (!move || JSON.stringify(layoutWidgets.sections) !== move.keys) return
    var expected = JSON.parse(move.keys)
    var into = expected[move.to.region]
    var before = move.to.index >= 0 ? into[move.to.index] : (move.to.region === "left" ? into[into.length - 1] : null)
    expected[move.from.region].splice(move.from.index, 1)
    into.splice(before ? into.indexOf(before) : into.length, 0, move.key)
    writeLayout(expected, function(config) {
      BarModel.moveEntry(config, move, function(entry) { return Util.normalizeLayoutEntry(entry) })
    })
  }

  // Writes a layout edit to shell.json. Widgets keep their instances through
  // the write as long as the sections come out as `expected`.
  function writeLayout(expected, edit) {
    if (!root.shell || typeof root.shell.mutateShellConfig !== "function") return
    widgetMemo.expected = expected
    try {
      root.shell.mutateShellConfig(edit)
    } finally {
      widgetMemo.expected = null
    }
  }

  // How far past the bar the drag point sits, in screen coordinates: past
  // the strip its screen's bar surface draws, thickness deep along its edge.
  function moduleRemoveDistance(screenPoint) {
    var screen = barDragScreen
    if (!screen) return 0
    var thickness = thicknessFor(screen)
    var x = screenPoint.x
    var y = screenPoint.y
    if (vertical) {
      if (position === "right") x -= Math.max(0, screen.width - thickness)
      return BarModel.dragDistanceOutside({ x: x, y: y }, thickness, screen.height)
    }
    if (position === "bottom") y -= Math.max(0, screen.height - thickness)
    return BarModel.dragDistanceOutside({ x: x, y: y }, screen.width, thickness)
  }

  // Arming closes the dragged widget's room, and disarming opens it again
  // where a drop would land, as a move of the room does (moveDragRoom).
  function setBarDragRemoveArmed(armed) {
    if (barDragRemoveArmed === armed) return
    barDragRemoveArmed = armed
    fadeDragRoom(0)
    roomFader.start()
  }

  // Lets go of a widget pulled off the bar. It vanishes in a poof where it
  // was let go, its slot closing at once (ModuleSlot.removalPending), and
  // its entry leaves the layout once the poof has played.
  function removeBarDrag(sourceSlot) {
    barRemoval = { key: sourceSlot.widgetKey, region: sourceSlot.region, id: entryId(sourceSlot.entry) }
    // Up before the drag clears, so the ghost's surface never unmaps
    // between the ghost and the poof.
    playPoof()
    clearBarDrag()
    if (!barPoof) commitBarRemoval()
  }

  // Writes a removed widget out of the layout. Every other widget keeps its
  // instance through the write (BarModel.layoutWidgets), as with a move.
  function commitBarRemoval() {
    var removal = barRemoval
    barRemoval = null
    if (!removal) return
    var expected = JSON.parse(JSON.stringify(layoutWidgets.sections))
    var list = expected[removal.region] || []
    var index = list.indexOf(removal.key)
    if (index < 0) return
    list.splice(index, 1)
    writeLayout(expected, function(config) {
      BarModel.removeEntry(config, { region: removal.region, index: index, id: removal.id }, function(entry) { return Util.normalizeLayoutEntry(entry) })
    })
  }

  // Bursts out of the ghost where it was let go, so it runs before
  // clearBarDrag wipes the drag. With motion reduced there is nothing to play.
  function playPoof() {
    if (Style.duration(620) === 0) return
    barPoof = {
      screen: barDragScreen,
      x: barDragScreenX - barDragOffsetX + barDragGhostWidth / 2,
      y: barDragScreenY - barDragOffsetY + barDragGhostHeight / 2,
      width: barDragGhostWidth,
      height: barDragGhostHeight,
      image: barDragImageUrl,
      seed: Math.random()
    }
    poofTimer.restart()
  }

  // Outlives the poof's animation a little so its last frames aren't cut
  // off by the ghost's surface unmapping, and only then writes the removal:
  // persisting shell.json stalls the render loop for long enough to swallow
  // a poof still playing.
  Timer {
    id: poofTimer
    interval: Style.duration(620)
    onTriggered: {
      root.barPoof = null
      root.commitBarRemoval()
    }
  }

  function isPendingRemoval(key) {
    return !!barRemoval && barRemoval.key === key
  }

  function moduleTargetClickable(target) {
    return target
      && target.visible !== false
      && target.opacity !== 0
      && target.interactive !== false
      && target.pressable !== false
      && target.concealed !== true
      && typeof target.triggerPress === "function"
  }

  function moduleClickTargetAt(slot, localX, localY) {
    for (var i = clickTargets.length - 1; i >= 0; i--) {
      var target = clickTargets[i]
      if (!moduleTargetClickable(target)) continue

      if (Util.itemContainsPoint(target, slot, localX, localY)) {
        return target
      }
    }

    if (moduleTargetClickable(slot.activeItem)) return slot.activeItem
    return null
  }

  function pressModuleClickTarget(slot, button, localX, localY) {
    var target = moduleClickTargetAt(slot, localX, localY)
    if (!target) return false

    target.triggerPress(button)
    return true
  }

  function colorHex(colorValue) {
    var c = colorValue
    if (typeof c === "string") c = Qt.color(c)
    function hexChannel(value) {
      var s = Math.round(Util.clamp(value, 0, 1) * 255).toString(16)
      return s.length < 2 ? "0" + s : s
    }
    return "#" + hexChannel(c.r) + hexChannel(c.g) + hexChannel(c.b)
  }

  function setRequestedTransparency(value) {
    var nextTransparent = value === true
    requestedTransparent = nextTransparent
    if (!nextTransparent) {
      foregroundAnimationWanted = false
      useTransparentForeground = false
      barMist = false
      transparent = false
      transparentForeground = themeForeground
      restoreForegroundAnimation()
      return
    }
    if (starting) transparent = true
    scheduleTransparentForegroundRefresh()
  }

  function restoreForegroundAnimation() {
    Qt.callLater(function() {
      Qt.callLater(function() { root.foregroundAnimationWanted = true })
    })
  }

  function scheduleTransparentForegroundRefresh() {
    if (!requestedTransparent) {
      transparentForeground = themeForeground
      return
    }
    transparentForegroundTimer.restart()
  }

  property bool transparentForegroundRefreshPending: false

  // A theme or background switch holds a still of the outgoing wallpaper over
  // the desktop while the new one loads underneath, then reveals it, on its
  // first intro frame where it has an intro. The bar's text color and mist
  // belong to what is on screen, so they keep to the old wallpaper until the
  // reveal and move to the new one's with it, in one motion. Two wallpapers
  // that both want the mist never see it leave.
  readonly property bool backgroundCovered: !!shell && !!shell.bootIntro && shell.bootIntro.themeToken !== ""
  onBackgroundCoveredChanged: settleTransparentForeground()

  // What an answer is for: the theme's colors, the bar's edge, and the
  // wallpaper, counted by its changes. An answer is used only while all of
  // it still stands (settleTransparentForeground). Widgets that shift while
  // it is worked out do not void it: it is used, and refined by asking again
  // (widgetSpansTimer), so a widget that never rests cannot hold the bar up.
  property int wallpaperSerial: 0
  function sampleKey() {
    return [colorHex(themeForeground), colorHex(themeContrastForeground), position, wallpaperSerial].join(" ")
  }
  // The key and widget stretches last asked with, and the answer once in.
  property string sampledKey: ""
  property string sampledSpans: ""
  property string sampledAnswer: ""

  // Uses the answer in hand once the wallpaper it is for is on screen, or
  // asks again where it has been overtaken. A background change keeps the
  // theme, so the answer worked out under the cover is ready the moment the
  // reveal starts. A theme change brings new colors at the reveal, and asks
  // then.
  function settleTransparentForeground() {
    if (backgroundCovered || !requestedTransparent) return
    if (sampledKey !== sampleKey()) refreshTransparentForeground()
    else if (sampledAnswer) applyTransparentForeground(sampledAnswer)
  }

  // The stretches of the bar that hold widgets, as "start-end" fractions of
  // its length, neighbours joined. omarchy-bar-text-color checks the wallpaper
  // behind each on its own, so a busy patch under the clock gets the mist
  // though the strip as a whole reads fine.
  function widgetSpans() {
    var spans = []
    // The wallpaper is sampled as one screen shows it, so the widgets are
    // read from one screen's bar: another's may be laid out differently.
    var screen = null
    for (var i = 0; i < moduleSlots.length; i++) {
      var slot = moduleSlots[i]
      if (!slot || !slot.visible || slot.widgetWidth <= 0 || slot.widgetHeight <= 0) continue
      // Widgets in the tray's drawer are covered by the tray's own slot
      // while it is open, and clipped away while it is shut.
      if (slot.region === "tray") continue
      var win = slotWindow(slot)
      // A bar turning between horizontal and vertical keeps its old surface
      // for a moment, and its length then is not the bar's.
      if (!win || win.surfaceVertical !== vertical) continue
      if (!screen) screen = win.screen
      else if (!sameScreen(win.screen, screen)) continue
      var length = vertical ? win.height : win.width
      if (length <= 0) continue
      var point = slot.mapToItem(null, 0, 0)
      var start = (vertical ? point.y : point.x) / length
      var end = start + (vertical ? slot.height : slot.width)*(slot.window ? slot.window.islandZoom : 1) / length
      if (end <= start || end <= 0 || start >= 1) continue
      spans.push([Math.max(0, start), Math.min(1, end)])
    }
    spans.sort(function(a, b) { return a[0] - b[0] })
    var joined = []
    for (var j = 0; j < spans.length; j++) {
      var last = joined[joined.length - 1]
      if (last && spans[j][0] - last[1] <= 0.02) last[1] = Math.max(last[1], spans[j][1])
      else joined.push(spans[j])
    }
    // To a hundredth of the bar: its windows are a tenth of it wide, and a
    // widget a few pixels wider is not worth asking again for. Rounded
    // outward, so a small widget on a wide bar keeps a stretch of its own.
    return joined.map(span => (Math.floor(span[0] * 100) / 100).toFixed(2) + "-" + (Math.ceil(span[1] * 100) / 100).toFixed(2)).join(",")
  }

  // Widgets load and settle after the color is first asked for, and come,
  // go and change size afterwards. Each such change (noteWidgetsMoved) waits
  // for the layout to come to rest, then asks anew if the stretches moved.
  function noteWidgetsMoved() {
    if (requestedTransparent) widgetSpansTimer.restart()
  }
  // A tray drawer slid open widens its section only until the pointer leaves,
  // and a mist that came and went with it would be a flicker. Shutting moves
  // the widgets again, back to where they were asked about.
  function trayDrawerOut() {
    return moduleSlots.some(slot => slot && slot.activeItem && slot.activeItem.revealExtent > 0)
  }
  onModuleSlotsChanged: noteWidgetsMoved()
  Timer {
    id: widgetSpansTimer
    interval: 300
    onTriggered: {
      if (root.requestedTransparent && !root.trayDrawerOut() && root.widgetSpans() !== root.sampledSpans) root.scheduleTransparentForegroundRefresh()
    }
  }

  function refreshTransparentForeground() {
    if (!requestedTransparent) return
    if (transparentForegroundProc.running) {
      transparentForegroundRefreshPending = true
      return
    }
    transparentForegroundRefreshPending = false
    transparentForegroundTimer.stop()

    sampledKey = sampleKey()
    sampledSpans = widgetSpans()
    sampledAnswer = ""
    transparentForegroundProc.command = [
      "omarchy-bar-text-color",
      root.position,
      String(root.barSize),
      colorHex(root.themeForeground),
      colorHex(root.themeContrastForeground),
      "--spans",
      sampledSpans
    ]
    transparentForegroundProc.running = true
  }

  onRequestedTransparentChanged: scheduleTransparentForegroundRefresh()
  onPositionChanged: scheduleTransparentForegroundRefresh()
  onThemeForegroundChanged: scheduleTransparentForegroundRefresh()
  onThemeContrastForegroundChanged: scheduleTransparentForegroundRefresh()

  // The saved config lands a moment after the built-in one, and the text
  // color a second later; past that, the bar is one the user has seen.
  Timer {
    interval: 3000
    running: true
    onTriggered: root.starting = false
  }

  Timer {
    id: transparentForegroundTimer
    interval: 50
    repeat: false
    onTriggered: root.refreshTransparentForeground()
  }

  Process {
    id: transparentForegroundProc
    stdout: SplitParser {
      onRead: function(line) {
        var value = String(line || "").trim()
        var useMist = value === "mist"
        if (!useMist && !/^#[0-9A-Fa-f]{6}$/.test(value)) return

        root.sampledAnswer = value
        root.settleTransparentForeground()
      }
    }
    onExited: {
      if (root.transparentForegroundRefreshPending) {
        root.transparentForegroundRefreshPending = false
        root.scheduleTransparentForegroundRefresh()
      }
    }
  }

  function applyTransparentForeground(value) {
    var useMist = value === "mist"
    // Jump when entering clear mode from opaque/glassy or at startup, but
    // cross-fade when switching wallpapers on an already-clear bar so the
    // text color glides with the mist fade.
    var animateForeground = root.transparent && !root.starting
    root.starting = false
    if (!animateForeground) root.foregroundAnimationWanted = false
    root.transparentForeground = useMist ? root.themeForeground : value
    if (root.requestedTransparent) {
      root.glassy = false
      root.barMist = useMist
      root.useTransparentForeground = !useMist
      root.transparent = true
    }
    if (!animateForeground) root.restoreForegroundAnimation()
  }

  // FileView also fires for any change in its path's parent directory, so watch
  // a path inside current/: every plugin writes to ~/.local/state/omarchy.
  FileView {
    path: root.stateHome + "/omarchy/current/theme"
    watchChanges: true
    printErrors: false
    onFileChanged: {
      root.wallpaperSerial += 1
      root.scheduleTransparentForegroundRefresh()
    }
  }

  function runProcess(process) {
    if (!process.running)
      process.running = true
  }

  function showTooltip(target, text) {
    // The delay only guards the first tooltip against a passing pointer. Once
    // one is up, or was a moment ago, the next icon's shows at once, so
    // sliding along the bar reads each label without waiting on every one.
    var warm = tooltipShown || tooltipWarmTimer.running
    clearTooltip()

    if (!targetTooltipHovered(target) || !text) {
      tooltipRequest += 1
      return
    }

    var request = tooltipRequest + 1
    tooltipRequest = request
    pendingTooltipTarget = target
    pendingTooltipText = text

    Qt.callLater(function() {
      if (request !== tooltipRequest) return
      if (!targetTooltipHovered(pendingTooltipTarget)) {
        clearTooltip()
        return
      }
      tooltipTarget = pendingTooltipTarget
      tooltipText = pendingTooltipText
      pendingTooltipTarget = null
      pendingTooltipText = ""
      if (warm) tooltipShown = true
      else tooltipTimer.restart()
    })
  }

  function hideTooltip(target) {
    if (tooltipTarget !== target && pendingTooltipTarget !== target) return

    tooltipRequest += 1
    clearTooltip()
  }

  Timer {
    id: tooltipTimer
    interval: 400
    onTriggered: {
      if (root.targetTooltipHovered(root.tooltipTarget)) root.tooltipShown = true
      else root.clearTooltip()
    }
  }

  // How long after a tooltip hides the next one still skips the delay. Long
  // enough to cross the gap between two icons, short enough that coming back
  // to the bar later waits again.
  Timer {
    id: tooltipWarmTimer
    interval: 400
  }

  Timer {
    interval: 100
    running: root.tooltipShown
    repeat: true
    onTriggered: if (!root.targetTooltipHovered(root.tooltipTarget)) root.hideTooltip(root.tooltipTarget)
  }

  // Presence of the `bar-off` flag = bar hidden. Watching the parent toggles
  // directory because FileView can't observe a file that doesn't exist yet,
  // and the flag is created/removed by `omarchy-toggle-bar`.
  Process {
    id: barHiddenProbe
    running: true
    command: ["bash", "-c", "[[ -f $HOME/.local/state/omarchy/toggles/bar-off ]] && echo yes || echo no"]
    stdout: SplitParser { onRead: function(line) { root.barHidden = String(line).trim() === "yes" } }
  }
  FileView {
    path: root.home + "/.local/state/omarchy/toggles"
    watchChanges: true
    printErrors: false
    onFileChanged: barHiddenProbe.running = true
  }

  // The directory watch can permanently stop delivering events after flag
  // changes land in quick succession, stranding the bar off screen until the
  // shell restarts. `omarchy-toggle-bar` nudges this after flipping the flag
  // so the probe re-reads it even when the watch has gone quiet.
  ShellIpc {
    target: "omarchy.bar"

    // Start rather than restart: a probe already in flight was launched by the
    // directory watch after the flag flipped, so its answer is current, and
    // killing it here can swallow the result entirely.
    function syncHidden(): void {
      barHiddenProbe.running = true
    }
  }

  // Refresh the snapshots that decide whether fullscreen covers each bar,
  // including focus-only scrolling changes and special-workspace toggles.
  Connections {
    target: Hyprland
    function onRawEvent(event) {
      var name = event ? String(event.name) : ""
      if (name === "fullscreen" || name === "activewindowv2" || name === "moveworkspacev2") {
        Hyprland.refreshToplevels()
        Hyprland.refreshWorkspaces()
      } else if (name === "activespecial") {
        var data = String(event.data || "")
        var comma = data.lastIndexOf(",")
        root.noteSpecial(data.slice(0, comma), data.slice(comma + 1))
        Hyprland.refreshMonitors()
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarMistPanel {
        required property var modelData

        screen: modelData
      }
    }
  }

  // Whether every screen's bar is on screen with widgets in it, where its
  // layout has any. A bar maps empty and fills as its widgets load, so a
  // restart's cover asks before it fades.
  function drawn() {
    return panels.instances.every(panel => panel.presented) &&
      (layoutWidgets.keys.length === 0 ||
        moduleSlots.some(slot => slot && slot.visible && slot.widgetWidth > 0 && slot.widgetHeight > 0))
  }

  Variants {
    id: panels
    model: Quickshell.screens

    delegate: Component {
      BarPanel {
        required property var modelData

        screen: modelData
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      DragGhostPanel {
        required property var modelData

        screen: modelData
        ghostScreen: modelData
      }
    }
  }

  Variants {
    model: Quickshell.screens

    delegate: Component {
      BarMoveGhostPanel {
        required property var modelData

        screen: modelData
        ghostScreen: modelData
      }
    }
  }

  // Soft background-tinted mist behind a clear bar when the wallpaper strip
  // cannot hold readable contrast on its own. Lives on the bottom layer so it
  // softens only the wallpaper and never clouds tiled or floating windows.
  // Stays mapped (empty) while in clear mode so fading in never loses its
  // opening frames to a ~150ms Wayland layer-surface remap.
  // How much of the mist is up, 0 to 1, moving with the text it sits behind
  // on the bar's one color fade. It is tinted with the bar's fill color. A
  // background switch's cover sits above the mist windows and draws the mist
  // itself from these (BackgroundIntro).
  property real mistLevel: barMist && !barHidden ? 1 : 0
  Behavior on mistLevel { NumberAnimation { duration: root.colorFadeDuration; easing.type: root.colorFadeEasing } }
  function mistDepthFor(screen) {
    return Math.round(thicknessFor(screen) * 1.5)
  }

  component BarMistPanel: PanelWindow {
    id: mistWindow

    readonly property int depth: root.mistDepthFor(screen)

    visible: root.requestedTransparent && !root.barHidden
    color: "transparent"
    surfaceFormat.opaque: false
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-bar-mist"
    WlrLayershell.layer: WlrLayer.Bottom
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    mask: Region {}

    anchors {
      top: root.position === "top" || root.vertical
      bottom: root.position === "bottom" || root.vertical
      left: root.position === "left" || !root.vertical
      right: root.position === "right" || !root.vertical
    }

    implicitWidth: root.vertical ? depth : 0
    implicitHeight: root.vertical ? 0 : depth

    EdgeMist {
      visible: root.mistLevel > 0
      anchors.fill: parent
      opacity: root.mistLevel
      tint: root.background
      edge: root.position
    }
  }

  // One analyzer and one settings object shared by all bar surfaces.
  Item {
    id: motion
    property int shade: 2
    property int animation: 2
    property int visual: 4
    property int design: 3
    property int pin: 0
    property int unfold: 0
    property int order: 0
    property int highlight: 0
    property int tempo: 1
    property int seam: 1
    readonly property real pace: [.68,1,1.42][tempo]
    function ms(t) { return Style.duration(Math.round(t*pace)) }
    property int aura: 1
    property int hue: 0
    property int extent: 1
    property int brightness: 1
    property int inertia: 1
    // Use the active theme's own tones, including for monochrome themes.
    function tone(index) {
      switch(index) {
        case 1: return Commons.Color.accent
        case 2: return Util.mix(accent,focused,.72)
        case 3: return Util.mix(accent,base,.38)
        case 4: return Util.mix(accent,ink,.42)
        case 5: return Util.mix(ink,base,.39)
        default: return accent
      }
    }
    readonly property color tint: tone(hue)
    readonly property real windowRadius: Math.max(6,Style.cornerRadius+rim)
    readonly property real lightRadius: Math.max(3,windowRadius-2)
    readonly property Component pointerArt: Component {
      ShaderEffect {
        id: field
        property real px: width/2
        property real py: height/2
        property bool engaged: false
        readonly property bool awake: engaged && motion.aura>0
        readonly property int delay: Style.duration([0,105,245][motion.inertia])
        readonly property real tx: Math.max(0,Math.min(width,px))
        readonly property real ty: Math.max(0,Math.min(height,py))
        property real cx: tx
        property real cy: ty
        readonly property bool trails: motif===2 || motif===5 || motif===8 || motif===14 || motif===15
        property real lagX: trails ? tx : cx
        property real lagY: trails ? ty : cy
        readonly property bool follow: awake && opacity>.08
        Behavior on cx { enabled: field.follow && field.delay>0; NumberAnimation { duration: field.delay; easing.type: Easing.OutCubic } }
        Behavior on cy { enabled: field.follow && field.delay>0; NumberAnimation { duration: field.delay; easing.type: Easing.OutCubic } }
        Behavior on lagX { enabled: field.follow && field.trails; NumberAnimation { duration: field.delay+Style.duration(245); easing.type: Easing.OutQuad } }
        Behavior on lagY { enabled: field.follow && field.trails; NumberAnimation { duration: field.delay+Style.duration(245); easing.type: Easing.OutQuad } }
        readonly property vector2d headPos: Qt.vector2d(cx,cy)
        readonly property vector2d tailPos: Qt.vector2d(lagX,lagY)
        readonly property vector2d surface: Qt.vector2d(width,height)
        readonly property real motif: motion.aura
        readonly property real gain: [.055,.10,.155][motion.brightness]
        readonly property real radiusPx: Math.max(14,Math.min(width*.51,[67,119,189][motion.extent]*(width<450 ? .65 : 1)))
        readonly property color toneA: motion.tint
        readonly property real cornerPx: motion.lightRadius
        visible: opacity>.001 && width>0 && height>0
        opacity: awake ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: Style.duration(field.awake ? 185 : 335); easing.type: Easing.OutCubic } }
        fragmentShader: Qt.resolvedUrl("Pointer.frag.qsb")
      }
    }
    // A monitor's size is hardware-specific, independent of style presets.
    // Live preferences deliberately stay independent of animation presets.
    property int liveMusic: 2
    property int liveFiles: 0
    property int liveAlerts: 1
    property int liveTime: 1
    readonly property var liveLimits: ({liveMusic:2,liveFiles:1,liveAlerts:1,liveTime:2,liveTimers:1,liveTasks:1,liveSystem:1,liveCycle:1})
    function setLive(k,v) {
      if(!Object.keys(liveLimits).includes(k) || !Number.isInteger(v) || v<0 || v>liveLimits[k]) return
      motion[k]=v
      persist()
    }
    readonly property var media: root.shell && root.shell.firstPartyServiceFor ? root.shell.firstPartyServiceFor("omarchy.media") : null
    readonly property var alerts: root.shell && root.shell.firstPartyServiceFor ? root.shell.firstPartyServiceFor("omarchy.notifications") : null
    readonly property bool quiet: root.sessionLocked || !!(alerts && alerts.doNotDisturb)
    readonly property var player: media ? media.activePlayer : null
    readonly property string track: liveMusic && player && player.isPlaying ? String(player.trackTitle || "").slice(0,240) : ""
    readonly property string artist: track ? String(player.trackArtist || player.identity || "").slice(0,160) : ""
    readonly property string songKey: track ? track+"\n"+artist : ""
    onSongKeyChanged: { songSettle.restart(); Qt.callLater(motion.tickLive) }
    onQuietChanged: if(quiet) { banner.stop(); songSettle.stop(); flash="" }
    property string flash: ""
    property string finishedFile: ""
    property real finishedSize: 0
    property var transfer: null
    function announce(kind) {
      if(quiet) return
      flash=kind
      banner.restart()
    }
    Timer { id: songSettle; interval: 260; onTriggered: if(motion.track && !motion.transfer) motion.announce("music") }
    Timer { id: banner; interval: [2300,4200,7000][motion.liveTime]; onTriggered: motion.flash="" }
    function bytes(n) {
      const i=Math.min(3,Math.floor(Math.log(Math.max(1,n))/Math.log(1024)))
      return (n/Math.pow(1024,i)).toFixed(i>1 ? 1 : 0)+" "+[pulseStrings.t("pulse.021"),pulseStrings.t("pulse.103"),pulseStrings.t("pulse.126"),pulseStrings.t("pulse.061")][i]
    }
    function updateFile(line) {
      if(!liveFiles || line.length>4096) return
      let v
      try { v=JSON.parse(line) } catch(e) { return }
      if(!v || !["down","done","idle"].includes(v.kind)) return
      if(v.kind==="idle") { transfer=null; return }
      if(typeof v.name!=="string" || !Number.isFinite(v.size) || !Number.isFinite(v.rate)) return
      v.name=v.name.replace(/[\x00-\x1f\u202a-\u202e\u2066-\u2069]/g," ").slice(0,160)
      if(v.kind==="done") {
        if(!v.count) transfer=null
        finishedFile=v.name
        finishedSize=v.size
        announce("done")
      } else transfer=v
    }
    onLiveFilesChanged: if(!liveFiles) { transfer=null; if(flash==="done") flash="" }
    Process {
      running: motion.liveFiles && motion.design===3 && motion.pin!==1 && motion.enabledHere
      command: ["/usr/bin/python","-u",Quickshell.env("HOME")+"/.config/omarchy/plugins/io.github.argo1619.pulse/downloads.py"]
      stdout: SplitParser { onRead: data=>motion.updateFile(data) }
      onExited: motion.transfer=null
    }
    property int liveTimers: 1
    property int liveTasks: 1
    property int liveSystem: 1
    property int liveCycle: 0
    property var inbox: null
    readonly property bool acceptNotices: liveAlerts && enabledHere && root.floatingTop && design===3 && pin!==1 && !root.barHidden && !root.sessionLocked
    readonly property var notice: inbox && acceptNotices ? inbox.notice : null
    Component.onDestruction: Bus.disconnectBar(motion)
    function widget(id) { return root.moduleWidgets(id)[0] || null }
    readonly property var signalsWidget: widget("omarchy.indicators")
    readonly property var todoWidget: widget("io.github.argo1619.todo")
    readonly property var gearWidget: widget("b5.gear")
    readonly property var podsWidget: widget("soup.airpods")
    readonly property var updateWidget: widget("omarchy.system-update")
    readonly property var weatherWidget: widget("b5.weather") || widget("omarchy.weather")
    readonly property var studioWidget: widget("b5.studio")
    readonly property var flags: signalsWidget?.indicatorActiveStates || ({})
    property var alarms: []
    property string picked: ""
    property double now: Math.floor(Date.now()/1000)
    property string voice: ""
    property double recordingSince: 0
    readonly property bool recording: !!flags.ScreenRecording
    onRecordingChanged: recordingSince=recording ? Date.now()/1000 : 0
    FileView {
      path: Quickshell.env("XDG_RUNTIME_DIR")+"/voxtype/state"
      watchChanges: true
      printErrors: false
      onLoaded: motion.voice=text().trim().slice(0,30)
      onFileChanged: reload()
      onLoadFailed: motion.voice=""
    }
    function refreshAlarms() {
      if(liveTimers && !alarmReader.running) alarmReader.running=true
    }
    onLiveTimersChanged: { if(liveTimers) refreshAlarms(); else alarms=[] }
    Connections {
      target: motion.signalsWidget
      ignoreUnknownSignals: true
      function onRefreshRequested() { refreshSoon.restart() }
    }
    Timer { id: refreshSoon; interval: 180; onTriggered: motion.refreshAlarms() }
    Process {
      id: alarmReader
      command: ["omarchy-reminder","show","--json"]
      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: {
          if(!motion.liveTimers || text.length>262144) return
          try {
            const rows=JSON.parse(text).reminders
            if(!Array.isArray(rows)) return
            if(rows.some(r=>r && r.unit && !motion.alarms.some(old=>old.unit===r.unit))) motion.picked=""
            motion.now=Math.floor(Date.now()/1000)
            motion.alarms=rows.filter(r=>r && Number.isFinite(r.at) && r.minutes>0 && typeof r.unit==="string").sort((a,b)=>a.at-b.at).slice(0,64)
          } catch(e) {}
        }
      }
    }
    function newTimer(minutes) {
      if(![0,5,15,25].includes(minutes)) return
      if(!liveTimers) setLive("liveTimers",1)
      picked=""
      Quickshell.execDetached(["omarchy-reminder",minutes ? String(minutes) : "-i"])
    }
    Timer { running: motion.liveTimers && motion.enabledHere; interval: 60000; repeat: true; onTriggered: motion.refreshAlarms() }
    Timer {
      running: motion.enabledHere && (motion.recording || motion.alarms.length>0)
      interval: 1000; repeat: true; triggeredOnStart: true
      onTriggered: motion.now=Math.floor(Date.now()/1000)
    }
    function timeLeft(v) {
      const t=Math.max(0,Math.floor(v))
      return t<3600 ? clockText(t) : Math.floor(t/3600)+":"+String(Math.floor(t/60)%60).padStart(2,"0")+":"+String(t%60).padStart(2,"0")
    }
    function entries() {
      const list=[]
      function add(id,name,detail,status,progress,extra) {
        list.push({id:id,name:String(name).replace(/[\r\n\t]/g," ").slice(0,200),detail:detail,status:status,
          pct:progress===undefined ? -1 : Math.max(0,Math.min(1,progress)),extra:!!extra})
      }
      if(flash==="demo") add("demo","PULSE · Live",pulseStrings.t("pulse.201"),"1:36 / 2:30",.64)
      if(liveSystem && ["recording","transcribing","processing"].includes(voice)) add("voice","VoxType",pulseStrings.t("pulse.067"),voice==="recording"?pulseStrings.t("pulse.088"):pulseStrings.t("pulse.161"))
      if(flash==="done" && liveFiles) add("done",finishedFile,pulseStrings.t("pulse.081"),bytes(finishedSize),1)
      if(liveTimers) for(const a of alarms) {
        const left=a.at-now
        if(left<=0) continue
        add(a.unit,a.message || pulseStrings.t("pulse.267")+a.minutes+pulseStrings.t("pulse.002"),"◷ "+a.atTime,timeLeft(left),1-left/(a.minutes*60))
      }
      if(transfer && liveFiles) add("down",transfer.count>1?pulseStrings.t("pulse.084")+transfer.count:transfer.name.replace(/\.(crdownload|part|download|opdownload)$/i,""),pulseStrings.t("pulse.082"),bytes(transfer.size)+" · "+bytes(transfer.rate)+pulseStrings.t("pulse.004"))
      if(liveSystem && recording) add("rec",pulseStrings.t("pulse.090"),"Omarchy","● "+timeLeft(now-recordingSince))
      if(track && (liveMusic===2 || flash==="music")) add("music",track,artist,"")
      if(liveTasks && todoWidget && Array.isArray(todoWidget.tasks)) {
        const all=todoWidget.tasks
        const tasks=all.filter(t=>!t.done).sort((a,b)=>b.priority-a.priority || a.createdAt-b.createdAt)
        for(const t of tasks.slice(0,30)) add("todo-"+t.id,t.text,t.priority>=2?pulseStrings.t("pulse.039"):"To Do",pulseStrings.t("pulse.169")+tasks.length,1-tasks.length/all.length,true)
      }
      if(liveSystem) {
        if(flags.RemoteSession) add("remote",pulseStrings.t("pulse.280"),"Omarchy",pulseStrings.t("pulse.195"),1,true)
        if(flags.StayAwake) add("awake",pulseStrings.t("pulse.025"),"Omarchy",pulseStrings.t("pulse.048"),1,true)
        if(updateWidget?.updateAvailable) add("update",pulseStrings.t("pulse.160"),"Omarchy",pulseStrings.t("pulse.073"),1,true)
        if(podsWidget?.connected && podsWidget.lowestBattery>=0) add("pods","AirPods",pulseStrings.t("pulse.091"),podsWidget.lowestBattery+"%",podsWidget.lowestBattery/100,true)
        if(gearWidget && gearWidget.battery>=0) add("mouse",pulseStrings.t("pulse.145"),pulseStrings.t("pulse.091"),gearWidget.battery+"%",gearWidget.battery/100,true)
        if(weatherWidget?.current) add("weather",pulseStrings.t("pulse.194"),String(weatherWidget.locationState?.name || ""),(weatherWidget.reportTempNum || "")+weatherWidget.tempUnit,1,true)
        if(studioWidget?.ready) add("audio","USB Audio",pulseStrings.t("pulse.032")+studioWidget.frames,studioWidget.hz+pulseStrings.t("pulse.001"),1,true)
      }
      return list
    }
    readonly property var feed: quiet ? [] : entries()
    readonly property int indexLive: {
      if(!feed.length) return -1
      if(flash==="demo" || (feed[0].id.startsWith("omarchy-reminder-") && alarms.some(r=>r.unit===feed[0].id && r.at-now<=10) && !manualPick.running)) return 0
      const i=feed.findIndex(v=>v.id===picked)
      return i<0 ? 0 : i
    }
    readonly property var entry: indexLive<0 ? null : feed[indexLive]
    readonly property string activity: entry ? entry.id : ""
    readonly property string headline: entry ? entry.name : ""
    readonly property string subtitle: entry ? entry.detail : ""
    function stepLive(delta) {
      if(feed.length<2) return
      picked=feed[(indexLive+delta+feed.length)%feed.length].id
      manualPick.restart()
    }
    Timer { id: manualPick; interval: 24000; onTriggered: motion.picked="" }
    Timer {
      running: motion.liveCycle===1 && motion.feed.length>1 && !manualPick.running && !motion.notice
      interval: 6500; repeat: true
      onTriggered: if(motion.feed.length>1) motion.picked=motion.feed[(motion.indexLive+1)%motion.feed.length].id
    }
    onLiveCycleChanged: picked=""
    property real elapsed: 0
    readonly property real lengthSec: activity==="music" && player && player.lengthSupported ? player.length : 0
    function tickLive() { elapsed=lengthSec>0 && player && player.positionSupported ? Math.max(0,player.position) : 0 }
    onActivityChanged: tickLive()
    onLengthSecChanged: tickLive()
    Timer { running: motion.activity==="music" && motion.lengthSec>0; interval: 650; repeat: true; onTriggered: motion.tickLive() }
    function clockText(s) { return Math.floor(s/60)+":"+String(Math.floor(s%60)).padStart(2,"0") }
    property var zooms: ({})
    function zoomLimit(screen) {
      return Math.max(100,Math.min(150,Math.floor((screen.width-16)/800*20)*5))
    }
    function zoomFor(screen) {
      const p=zooms[screen.name]
      return Number.isInteger(p) ? Math.min(zoomLimit(screen),p)/100 : 1
    }
    function setZoom(name,pct) {
      if(!name || !Number.isInteger(pct) || pct<85 || pct>150 || pct%5) return
      const next=Object.assign({},zooms)
      next[name]=pct
      zooms=next
      persist()
    }
    property int flare: 0
    property int exitFlare: 0
    property int lightTempo: 0
    property int lightPower: 1
    property int lightHue: 0
    property int mirror: 0
    property int closing: 0
    property int force: 1
    property int linger: 1
    readonly property real power: [.58,1,1.35][force]
    // Keep indexes of existing saved exit choices stable.
    readonly property var exits: [-1,1,6,9,7,3,0,2,4,5,8,10,11,12,13,14,15]
    readonly property int exitKind: closing===0 ? unfold : exits[closing]
    function spanTime(opening,kind) {
      const msBase=[800,720,960,0,800,800,920,840,820,740,880,800,860,950,840,910][kind]
      return ms(msBase*(opening ? 1 : .86))
    }
    function combo(i) {
      const choices=[
        [6,0,1,20,1,1],[12,6,7,21,1,1],
        [2,5,4,22,1,1],[9,3,2,23,1,0]
      ]
      if(!Number.isInteger(i) || i<0 || i>=choices.length) return
      previous=snapshot(motion)
      const row=choices[i]
      unfold=row[0];order=row[1];highlight=row[2];flare=row[3];tempo=row[4];force=row[5]
      closing=0
      exitFlare=0
      lightPower=i===3 ? 0 : 1
      lightHue=0
      lightTempo=0
      persist()
    }
    function smooth(t,a,b) {
      const q=Math.max(0,Math.min(1,(t-a)/(b-a)))
      return q*q*(3-2*q)
    }
    // All paths grow from one small top-centre tab. No lateral translation,
    // free-floating bottom edge or rotations around a distant corner.
    function pose(k,t) {
      const p={sx:1,sy:1,dx:0,dy:0,tilt:0,turn:0,alpha:1}
      if(k===3 && t<=0) p.alpha=0
      if(t>=1 || k===3) return p
      const u=Math.min(1,t/.84)
      const w=smooth(u,0,.92), h=smooth(u,.09,.96)
      const swell=Math.sin(Math.PI*w)*power
      let x=w, y=h
      p.alpha=smooth(u,0,.16)
      switch(k) {
        case 0: x=smooth(u,0,.81); y=smooth(u,.18,.96);break
        case 1: x=smooth(u,0,.59); y=w; p.dy=-.47*(1-h);break
        case 2: {
          const bounce=Math.sin(Math.PI*smooth(u,.48,.96))*power
          x=smooth(u,0,.64)-.037*bounce
          y=smooth(u,.06,.63)-.122*bounce
          break
        }
        case 4: x=w*w; y=smooth(u,0,.63);break
        case 5: x=w; y=h*h;break
        case 6: x=smooth(u,0,.56); y=smooth(u,.35,.97);break
        case 7: x=smooth(u,0,.82); y=w; p.turn=-64*(1-h);break
        case 8: x=smooth(u,.24,.93); y=smooth(u,0,.43);break
        case 9: x=w; y=w; p.alpha=smooth(u,0,.84);break
        case 10: x=smooth(u,.08,.92); y=w; p.dy=-.22*swell;break
        case 11: x=.62*smooth(u,0,.4)+.38*smooth(u,.34,.92); y=h;break
        case 12: x=smooth(u,0,.72); y=smooth(u,.12,.98); p.turn=-52*(1-w);break
        case 13: x=smooth(u,.18,.91); y=smooth(u,0,.55)*(1-.18*swell);break
        case 14: x=w*(2-w); y=h*(2-h);break
        case 15: x=.5*w+.5*h; y=.45*smooth(u,0,.47)+.55*smooth(u,.45,.97);break
      }
      p.sx=.095+.905*x
      p.sy=.046+.954*y
      return p
    }
    function iconDelay(u) {
      switch(order) {
        case 0: case 8: return Math.abs(2*u-1)
        case 1: return 1-Math.abs(2*u-1)
        case 2: case 6: return u
        case 4: case 9: return 1-u
        case 5: return Math.abs(Math.sin(u*48))
        case 10: return Math.abs(Math.cos(u*Math.PI*4))
        default: return 0
      }
    }
    function iconPhase(t,u,delay) {
      if(t<=0 || t>=1) return t
      const start=.43+.27*(delay===undefined ? iconDelay(u) : delay)
      return smooth(t,start,order===3 || order===7 || order===11 ? .96 : start+.30)
    }
    function iconY(v,u) {
      if(v===0 || v===1) return 0
      const arc=Math.sin(Math.PI*v)
      if(order===8) return power*arc*16*(u<.5 ? -1 : 1)
      if(order===9) return -power*17*Math.abs(Math.sin(2*Math.PI*v))*(1-v)
      if(order===10) return -power*18*arc*Math.sin(u*Math.PI*4)
      if(order===11) return -power*17*arc*Math.cos(v*2*Math.PI+u*5)
      if(order===5) return power*(-23*(1-v)+5*arc)
      if(order===6) return power*arc*13*Math.cos(Math.PI*u*3)
      if(order===0 || order===1) return power*(order===0 ? 1 : -1)*arc*5
      return 0
    }
    function iconX(v,u) {
      const dir=u<.5 ? -1 : 1
      if(order===11) return power*27*Math.sin(Math.PI*v)*Math.sin(v*2*Math.PI+u*5)
      let dx=0
      switch(order) {
        case 0: dx=-dir*30;break
        case 1: dx=dir*25;break
        case 2: dx=-18;break
        case 4: dx=18;break
        case 7: dx=-48;break
        case 8: dx=dir*19;break
        case 9: dx=14;break
        case 10: dx=-dir*28;break
      }
      return power*(1-v)*dx
    }
    // The light has its own clock. Closing always fits inside the visible part
    // of the exit and must never hold the panel open.
    function lightMs(opening,kind) {
      const travelMs=spanTime(opening,kind)
      if(!travelMs) return 0
      const length=lightTempo===0 ? travelMs : Style.duration([0,480,810,1260][lightTempo])
      return opening ? length : Math.min(travelMs,length)
    }
    readonly property int away: exitFlare===0 ? flare : exitFlare-1
    readonly property color beamA: lightHue===1 ? tint : tone(lightHue)
    readonly property color beamB: Util.mix(beamA,lightHue===0 ? focused : ink,.24)
    // A single antialiased silhouette contains both the fill and its moving accents.
    readonly property Component hoverArt: Component {
      ShaderEffect {
        property real amount: 0
        readonly property real motif: motion.highlight
        readonly property color tint: motion.accent
        readonly property vector2d surface: Qt.vector2d(width,height)
        readonly property real cornerPx: width<=1.65*height ? height/2 : motion.windowRadius
        fragmentShader: Qt.resolvedUrl("Hover.frag.qsb")
      }
    }
    readonly property Component lightShow: Component {
      ShaderEffect {
        id: show
        property real t: 1
        property bool outgoing: false
        readonly property real phase: t
        readonly property real pattern: outgoing ? motion.away : motion.flare
        readonly property real intensity: [.22,.36,.53][motion.lightPower]
        readonly property real cornerPx: motion.lightRadius
        readonly property real reverseX: motion.mirror
        readonly property vector2d surface: Qt.vector2d(width,height)
        readonly property color primary: motion.beamA
        readonly property color secondary: motion.beamB
        readonly property color glint: Util.mix(motion.beamA,motion.ink,.29)
        visible: pattern>0 && t>0 && t<1
        fragmentShader: Qt.resolvedUrl("Prism.frag.qsb")
      }
    }
    property int decay: 1
    property int markers: 1
    property int band: 0
    property int idle: 0
    property int span: 1
    property int glass: 0
    property int strength: 1
    property var profiles: [null,null,null]
    property var previous: null
    readonly property var presets: [
      {aura:1,hue:0,extent:1,brightness:1,inertia:1,flare:0,exitFlare:0,lightTempo:0,lightPower:1,lightHue:0,mirror:0,closing:0,force:1,linger:1,unfold:0,order:0,highlight:0,tempo:1,seam:1,pin:0,design:2,visual:4,frame:1,shade:0,animation:0,markers:3,decay:1,gain:1,band:0,idle:1,span:2,glass:0,strength:1},
      {aura:1,hue:0,extent:1,brightness:1,inertia:1,flare:0,exitFlare:0,lightTempo:0,lightPower:1,lightHue:0,mirror:0,closing:0,force:1,linger:1,unfold:0,order:0,highlight:0,tempo:1,seam:1,pin:0,design:0,visual:10,frame:2,shade:2,animation:2,markers:1,decay:0,gain:1,band:0,idle:2,span:1,glass:2,strength:1},
      {aura:1,hue:0,extent:1,brightness:1,inertia:1,flare:0,exitFlare:0,lightTempo:0,lightPower:1,lightHue:0,mirror:0,closing:0,force:1,linger:1,unfold:0,order:0,highlight:0,tempo:1,seam:1,pin:0,design:1,visual:8,frame:1,shade:1,animation:0,markers:0,decay:2,gain:0,band:0,idle:2,span:0,glass:1,strength:0},
      {aura:3,hue:0,extent:2,brightness:1,inertia:2,flare:6,exitFlare:24,lightTempo:3,lightPower:0,lightHue:0,mirror:0,closing:10,force:0,linger:2,unfold:14,order:6,highlight:7,tempo:2,seam:1,pin:0,design:3,visual:8,frame:1,shade:1,animation:1,markers:2,decay:2,gain:1,band:0,idle:1,span:2,glass:2,strength:1},
      {aura:10,hue:0,extent:1,brightness:1,inertia:1,flare:15,exitFlare:4,lightTempo:0,lightPower:1,lightHue:0,mirror:0,closing:0,force:2,linger:1,unfold:2,order:9,highlight:10,tempo:1,seam:2,pin:0,design:3,visual:4,frame:2,shade:2,animation:2,markers:1,decay:0,gain:2,band:1,idle:1,span:2,glass:1,strength:1},
      {aura:8,hue:0,extent:1,brightness:1,inertia:1,flare:21,exitFlare:13,lightTempo:2,lightPower:1,lightHue:0,mirror:0,closing:6,force:1,linger:2,unfold:7,order:11,highlight:8,tempo:1,seam:0,pin:0,design:3,visual:9,frame:1,shade:1,animation:3,markers:0,decay:1,gain:1,band:0,idle:1,span:1,glass:0,strength:1},
      {aura:9,hue:2,extent:0,brightness:1,inertia:0,flare:10,exitFlare:17,lightTempo:0,lightPower:0,lightHue:0,mirror:0,closing:16,force:1,linger:0,unfold:6,order:3,highlight:9,tempo:0,seam:0,pin:0,design:3,visual:10,frame:2,shade:2,animation:0,markers:0,decay:0,gain:1,band:0,idle:1,span:1,glass:1,strength:1},
      {aura:11,hue:0,extent:2,brightness:1,inertia:1,flare:22,exitFlare:24,lightTempo:0,lightPower:1,lightHue:0,mirror:0,closing:13,force:1,linger:1,unfold:12,order:5,highlight:11,tempo:2,seam:3,pin:0,design:3,visual:11,frame:1,shade:2,animation:2,markers:3,decay:1,gain:1,band:0,idle:1,span:2,glass:2,strength:0}
    ]
    onBandChanged: Meters.clear(motion)
    onMarkersChanged: { hold=[0,0]; peaks=[0,0] }
    property var lr: [0,0]
    property var peaks: [0,0]
    property var hold: [0,0]
    property var lowBands: []
    property real fluxFloor: 0
    property real floorBass: 0
    property real lastBass: 0
    property real lastHit: 0
    property real hit: 0
    readonly property bool cursorFx: animation===1 || animation===2
    readonly property bool beatFx: animation>=2
    readonly property var limits: ({shade:2,animation:3,visual:11,gain:2,frame:2,design:3,pin:2,decay:2,markers:3,band:3,idle:2,span:2,glass:3,strength:2,unfold:15,order:11,highlight:15,tempo:2,seam:3,flare:23,exitFlare:24,lightTempo:3,lightPower:2,lightHue:5,mirror:1,closing:16,force:2,linger:3,aura:15,hue:5,extent:2,brightness:2,inertia:2})
    property int frame: 2
    property int rim: 4
    property int edgeGap: 3
    property color focused: Commons.Color.accent
    property color unfocused: Util.alpha(Commons.Color.accent,0.42)
    readonly property int weight: frame===0 ? 0 : frame===1 ? Math.min(2,Math.ceil(rim/2)) : Math.min(4,rim)
    function parseRim(val) {
      const match = /^([0-9a-f]{8})\b/i.exec(String(val))
      if(!match) return Commons.Color.accent
      const h=match[1]
      return Qt.rgba(parseInt(h.slice(2,4),16)/255, parseInt(h.slice(4,6),16)/255, parseInt(h.slice(6,8),16)/255, parseInt(h.slice(0,2),16)/255)
    }
    Process {
      id: frameRead
      running: true
      command: ["/usr/bin/hyprctl","-j","--batch","getoption general:col.active_border ; getoption general:col.inactive_border ; getoption general:border_size ; getoption general:gaps_out"]
      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: {
          for (let line of text.split("\n")) {
            if(!line.trim()) continue
            try {
              let o=JSON.parse(line)
              if(o.option==="general:col.active_border") motion.focused=motion.parseRim(o.gradient)
              if(o.option==="general:col.inactive_border") motion.unfocused=motion.parseRim(o.gradient)
              if(o.option==="general:border_size") motion.rim=Math.max(0,Number(o.int)||0)
              if(o.option==="general:gaps_out") motion.edgeGap=Math.max(0,Math.min(16,parseInt(o.css,10)||0))
            } catch(e) {}
          }
        }
      }
    }
    Timer { id: refreshBorders; interval: 260; onTriggered: frameRead.running=true }
    Connections {
      target: Hyprland
      function onRawEvent(event) { if(event.name==="configreloaded") refreshBorders.restart() }
    }
    property var trace: []
    property int beatTick: 0

    property int gain: 1
    property var bins: []
    property real bass: 0
    property bool loud: false
    property string problem: ""
    property string fromFile: ""
    property string dark: ""
    property string deep: ""
    readonly property color paper: Commons.Color.background
    readonly property color ink: Commons.Color.bar.text
    readonly property bool light: Util.luminance(paper) > Util.luminance(ink)
    function contrast(a,b) {
      let x=Util.luminance(a), y=Util.luminance(b)
      return (Math.max(x,y)+0.05)/(Math.min(x,y)+0.05)
    }
    readonly property color base: {
      const match = fromFile && Qt.colorEqual(paper,fromFile)
      const tone = shade===1 ? dark : deep
      const fallback = Qt.darker(paper,light ? (shade===1 ? 1.035 : 1.075) : (shade===1 ? 1.32 : 1.75))
      let bg = shade===0 ? paper : (match && tone ? Qt.color(tone) : fallback)
      if (light && Util.luminance(bg)<0.48) bg=fallback
      if (!light && Util.luminance(bg)>Util.luminance(paper)) bg=fallback
      if (contrast(bg,ink)<4.5 && contrast(paper,ink)>contrast(bg,ink)) bg=paper
      const end=Qt.color(light ? "#ffffff" : "#000000")
      for(let i=0;i<10 && contrast(bg,ink)<4.5;i++) bg=Util.mix(bg,end,0.12)
      return bg
    }
    readonly property color accent: {
      let a=Commons.Color.accent
      for(let i=0;i<8 && contrast(base,a)<3;i++) a=Util.mix(a,ink,0.19)
      return a
    }
    readonly property bool playback: Pipewire.nodes.values.some(n => n && n.isStream && n.audio &&
        (n.isSink || String(n.type).includes("Output") || String(n.type).includes("AudioOutStream")))
    readonly property bool enabledHere: root.moduleSlots.some(s => s && s.moduleName === "io.github.argo1619.pulse")
    function valid(k,v) {
      return Object.keys(limits).includes(k) && Number.isInteger(v) && v>=0 && v<=limits[k]
    }
    function snapshot(source) {
      const result={}
      for(const k of Object.keys(limits)) {
        if(source && source[k]===undefined && ["aura","hue","extent","brightness","inertia"].includes(k)) {
          result[k]=k==="hue" ? 0 : 1
          continue
        }
        if(source && source[k]===undefined && ["lightPower","lightTempo","lightHue","mirror","exitFlare","pin","unfold","order","highlight","tempo","seam","flare","closing","force","linger"].includes(k)) {
          result[k]=(k==="lightPower" || k==="tempo" || k==="seam" || k==="force" || k==="linger") ? 1 : 0
          continue
        }
        if(!source || !valid(k,source[k])) return null
        result[k]=source[k]
      }
      return result
    }
    function persist() {
      const obj=snapshot(motion)
      if(!obj) return
      for(const k of Object.keys(motion.liveLimits || {})) obj[k]=motion[k]
      obj.zooms=motion.zooms
      obj.profiles=profiles
      obj.previous=previous
      prefs.setText(JSON.stringify(obj)+"\n")
    }
    function setOption(key,v) {
      if(!valid(key,v) || motion[key]===v) return
      motion[key]=v
      persist()
    }
    function saveSlot(i) {
      if(!Number.isInteger(i) || i<0 || i>2) return
      const copy=profiles.slice()
      copy[i]=snapshot(motion)
      profiles=copy
      persist()
    }
    function matches(input) {
      return !!input && Object.keys(limits).every(k=>motion[k]===input[k])
    }
    function applyProfile(input,keepPrevious) {
      const next=snapshot(input)
      if(!next) return
      const before=snapshot(motion)
      if(Object.keys(limits).every(k=>before[k]===next[k])) return
      if(!keepPrevious || !previous) previous=before
      for(const k of Object.keys(limits)) if(motion[k]!==next[k]) motion[k]=next[k]
      persist()
    }
    function restorePrefs(raw) {
      if (!raw || !limits) return
      try {
        const saved=JSON.parse(raw)
        for(const k of Object.keys(motion.liveLimits || {})) {
          if(Number.isInteger(saved[k]) && saved[k]>=0 && saved[k]<=motion.liveLimits[k]) motion[k]=saved[k]
        }
        const byName={}
        for(const name of Object.keys(saved.zooms || {})) {
          const value=saved.zooms[name]
          if(Number.isInteger(value) && value>=85 && value<=150 && value%5===0) byName[name]=value
        }
        if(JSON.stringify(motion.zooms)!==JSON.stringify(byName)) motion.zooms=byName
        for(const k of Object.keys(limits)) {
          const v=saved[k]
          if(valid(k,v) && motion[k]!==v) motion[k]=v
          else if(v===undefined && ["lightTempo","lightPower","lightHue","exitFlare","mirror"].includes(k)) motion[k]=presets[0][k]
        }
        profiles=[0,1,2].map(i=>snapshot(saved.profiles && saved.profiles[i]))
        previous=snapshot(saved.previous)
      } catch(e) { motion.problem=pulseStrings.t("pulse.183") }
    }
    Component.onCompleted: { Bus.connectBar(motion); Qt.callLater(function() { motion.restorePrefs(prefs.text()); motion.refreshAlarms() }) }
    FileView {
      id: prefs
      path: Quickshell.env("HOME")+"/.config/omarchy/pulse-omarchy-bar.json"
      watchChanges: true
      preload: true
      atomicWrites: true
      printErrors: false
      onLoaded: motion.restorePrefs(text())
      onFileChanged: reload()
      onSaveFailed: motion.problem=pulseStrings.t("pulse.152")
    }
    FileView {
      id: palette
      path: Quickshell.env("HOME")+"/.local/state/omarchy/current/theme/colors.toml"
      printErrors: false
      watchChanges: true
      onFileChanged: reload()
      onLoaded: {
        const a=text().match(/^dark_background\s*=\s*["'](#[0-9a-f]{6})["']/mi)
        const b=text().match(/^darker_background\s*=\s*["'](#[0-9a-f]{6})["']/mi)
        const bg=text().match(/^background\s*=\s*["'](#[0-9a-f]{6})["']/mi)
        motion.fromFile=bg?bg[1]:""
        motion.dark=a?a[1]:""
        motion.deep=b?b[1]:""
      }
    }
    FileView {
      path: Quickshell.env("HOME")+"/.local/state/omarchy/current/theme.generation"
      printErrors: false
      watchChanges: true
      onFileChanged: { palette.reload(); refreshBorders.restart() }
    }
    Connections {
      target: Commons.Color
      function onBackgroundChanged() { palette.reload() }
      function onAccentChanged() { palette.reload() }
    }
    Process {
      id: analysis
      command: ["/usr/bin/cava","-p",Quickshell.env("HOME")+"/.config/omarchy/plugins/io.github.argo1619.pulse/pulse.conf"]
      running: motion.enabledHere && motion.playback && !root.barHidden && (motion.visual!==0 || ((motion.beatFx && motion.design!==2 && motion.frame!==0) || (motion.design===3 && motion.seam===2)))
      stdout: SplitParser {
        onRead: function(line) {
          if(line.length<512) Meters.sample(motion,line.split(";"),Date.now())
        }
      }
      onRunningChanged: {
        if(!running) Meters.clear(motion)
        else motion.problem=""
      }
      onExited: function(code,status) { if(code>0 && code<128 && motion.playback && motion.visual) motion.problem=pulseStrings.t("pulse.210") }
    }
  }

  readonly property bool slimIsland: floatingTop && motion.design===3 && motion.pin===1
  readonly property bool floatingTop: position === "top" && motion.design!==2
  component Island: Rectangle {
    property bool middle: false
    property bool whole: false
    property bool capsule: false
    property bool barFallback: false
    visible: root.floatingTop && !root.transparent && width>16 && (capsule ? motion.design===3 : whole ? motion.design===1 || (motion.design===3 && barFallback) : motion.design===0)
    radius: Math.min(motion.windowRadius, Math.min(width,height)/2)
    antialiasing: true
    id: island
    color: Util.alpha(motion.base,capsule ? [.98,1,.97,.9][motion.glass] : [root.glassy ? 0.78 : 1,1,.88,.72][motion.glass])
    Behavior on color { ColorAnimation { duration: 230 } }
    HoverHandler { id: hover; blocking: false }
    readonly property bool lit: hover.hovered && motion.cursorFx
    property real focusLevel: lit ? 1 : 0
    Behavior on focusLevel { NumberAnimation { duration: island.lit ? 145 : 390; easing.type: Easing.OutCubic } }
    property real pulse: motion.beatFx && visible ? motion.bass : 0
    Behavior on pulse { NumberAnimation { duration: 58; easing.type: Easing.OutQuad } }
    readonly property color stroke: Util.mix(Util.mix(motion.unfocused,motion.focused,focusLevel*.9),
      Util.mix(motion.accent,motion.ink,.34),Math.min(1,pulse*[.43,.74,1][motion.strength]))
    Loader {
      id: otherWash
      active: island.visible && !island.capsule && motion.aura!==0
      anchors.fill: parent
      anchors.margins: 3
      sourceComponent: motion.pointerArt
      onLoaded: {
        item.px=Qt.binding(function(){return hover.point.position.x-3})
        item.py=Qt.binding(function(){return hover.point.position.y-3})
        item.engaged=Qt.binding(function(){return hover.hovered})
      }
    }
    // Separate nested lines fade inward without shifting the widgets.
    Repeater {
      model: 4
      Rectangle {
        required property int index
        anchors.fill: parent
        anchors.margins: index
        radius: Math.max(0,island.radius-index)
        color: "transparent"
        border.width: 1
        border.color: island.stroke
        opacity: index<motion.weight ? 1 : 0
        Behavior on opacity { NumberAnimation { duration: 190; easing.type: Easing.OutCubic } }
      }
    }
    Rectangle {
      visible: opacity>0 && motion.weight>0
      opacity: island.focusLevel*.38
      radius: height/2
      height: Math.max(1,motion.weight)
      width: Math.min(115,Math.max(0,island.width-2*island.radius))
      x: Math.max(island.radius,Math.min(island.width-island.radius-width,hover.point.position.x-width/2))
      y: island.height-height
      Behavior on x { SmoothedAnimation { duration: 125; velocity: -1 } }
      gradient: Gradient {
        orientation: Gradient.Horizontal
        GradientStop { position: 0; color: Util.alpha(motion.focused,0) }
        GradientStop { position: 0.5; color: Util.mix(motion.focused,Commons.Color.bar.text,0.42) }
        GradientStop { position: 1; color: Util.alpha(motion.focused,0) }
      }
    }
  }

  component BarPanel: PanelWindow {
    id: barWindow

    onWidthChanged: root.noteWidgetsMoved()
    onHeightChanged: root.noteWidgetsMoved()

    // Hiding parks the bar just past its screen edge instead of unmapping it.
    // Unmapping frees the layer surface and the whole scene graph, so every
    // reveal has to rebuild them — new surface, re-shaped glyphs, re-uploaded
    // textures — which measures ~150ms against ~20ms to tear down. Parking
    // keeps the surface alive, so showing is only a margin change.
    //
    // A top bar that can't tell its notch floor yet waits for Hyprland's mode
    // before it maps (see BarModel.cutoutPending), so it maps at its floor
    // instead of growing once the windows are laid out. The wait ends once, for
    // good: when the mode settles it, or after two seconds without one.
    visible: cutoutWaitOver || !cutoutPending
    // An explicit zone instead of Auto, so it moves with the surface's
    // thickness in the same commit (settle below).
    exclusionMode: root.barHidden ? ExclusionMode.Ignore : ExclusionMode.Normal
    readonly property int notchInset: root.islandInsetFor(screen)
    exclusiveZone: autoIsland ? notchInset : surfaceThickness
    readonly property bool autoIsland: root.floatingTop && motion.design===3 && !motion.pin && !centerBesideRight
    property bool entered: false
    property point pointerXY: Qt.point(0,0)
    property var hotSlot: null
    property Item mirroredMeter: null
    readonly property real islandZoom: autoIsland && screen ? motion.zoomFor(screen) : 1
    property real islandWidth: width
    property real entrance: 1
    function locate(pos) {
      if(pos) {
        const point=Qt.point(pos.x+edgeSensor.x,pos.y)
        if(point.x===pointerXY.x && point.y===pointerXY.y && hotSlot) return
        pointerXY=point
      }
      if(!tracking.hovered || !root.floatingTop || motion.design!==3 || entrance<.73) { hotSlot=null; return }
      if(!pos) pos=tracking.point.position
      // The mirrored meter is a hover target, never a second draggable widget.
      const meter=mirroredMeter
      if(meter && meter.visible && meter.enabled && meter.width>0) {
        const local=meter.mapFromItem(edgeSensor,pos.x,pos.y)
        if(local.x>=0 && local.x<meter.width && local.y>=-3 && local.y<meter.height+3) { hotSlot=meter; return }
      }
      for(const obj of root.moduleSlots) {
        if(!obj || obj.window!==barWindow || !obj.visible || obj.width<=0 || obj.height<=0) continue
        const local=obj.mapFromItem(edgeSensor,pos.x,pos.y)
        if(local.x>=0 && local.x<obj.width && local.y>=-3 && local.y<obj.height+3) { hotSlot=obj; return }
      }
      hotSlot=null
    }
    onEntranceChanged: if(entrance===1) Qt.callLater(locate)
    readonly property bool popupHere: root.targetBelongsToWindow(root.activePopout,barWindow)
    readonly property bool overStrip: tracking.hovered || stripMouse.containsMouse || !!hotSlot
    readonly property bool noticeHere: !!motion.notice && motion.notice.screen===screen?.name && !underFullscreen
    readonly property bool exposed: noticeHere || entered || dragActive || popupHere || closeGrace.running || overStrip
    // A popup can release its focus grab before Wayland restores pointer enter.
    // Keep the full input region alive for that handoff, independently per output.
    onPopupHereChanged: {
      if(!autoIsland) return
      if(popupHere) closeGrace.stop()
      else closeGrace.restart()
    }
    Timer { id: closeGrace; interval: 580 }
    function retainAtClick() {
      if(!autoIsland) return
      closeGrace.restart()
      if(overStrip) { entered=true; leaveDelay.stop() }
    }
    onOverStripChanged: {
      if(overStrip) leaveDelay.stop()
      else leaveDelay.restart()
    }
    onAutoIslandChanged: { entered=false; hotSlot=null }
    Timer { id: leaveDelay; interval: [125,315,600,1000][motion.linger]; onTriggered: barWindow.entered=false }
    Region { id: islandMask; item: islandBody
      Region { item: activationLine }
    }
    Item {
      id: islandBody
      anchors.horizontalCenter: parent.horizontalCenter
      width: barWindow.exposed ? Math.min(parent.width,barWindow.islandWidth+8) : 0
      height: barWindow.surfaceThickness
    }
    Item {
      id: activationLine
      anchors.horizontalCenter: parent.horizontalCenter
      width: 2*Math.round(Math.min(96,parent.width*.07))
      height: barWindow.notchInset+3
    }
    Item {
      id: edgeSensor
      anchors.horizontalCenter: parent.horizontalCenter
      width: !barWindow.autoIsland || barWindow.exposed ? parent.width : activationLine.width
      height: !barWindow.autoIsland || barWindow.exposed ? barWindow.surfaceThickness : activationLine.height
      z: 8
      MouseArea {
        id: stripMouse
        anchors.fill: parent
        acceptedButtons: Qt.NoButton
        hoverEnabled: true
        enabled: motion.design===3 && root.floatingTop
        onPositionChanged: event => barWindow.locate(Qt.point(event.x,event.y))
      }
      HoverHandler {
        id: tracking
        onPointChanged: barWindow.locate(point.position)
        enabled: motion.design===3 && root.floatingTop && !root.barHidden && !barWindow.underFullscreen
        blocking: false
        onHoveredChanged: {
          if(hovered) { leaveDelay.stop(); barWindow.entered=true }
          else { barWindow.hotSlot=null; leaveDelay.restart() }
        }
      }
    }

    // sameWindow, not identity: the drag records the QsWindow interface of
    // the slot's window, which is not this PanelWindow object itself.
    readonly property bool dragActive: (root.barDragSource !== null && root.sameWindow(root.barDragWindow, barWindow)) ||
      (root.barMoveActive && root.sameWindow(root.barMoveWindow, barWindow))

    // Parked by its whole thickness, so none of it stays on screen however
    // thick a notch floor makes it.
    // qmllint disable unresolved-type
    margins {
      top: root.barHidden && barWindow.surfaceEdge === "top" ? -barWindow.surfaceThickness : 0
      bottom: root.barHidden && barWindow.surfaceEdge === "bottom" ? -barWindow.surfaceThickness : 0
      left: root.barHidden && barWindow.surfaceEdge === "left" ? -barWindow.surfaceThickness : 0
      right: root.barHidden && barWindow.surfaceEdge === "right" ? -barWindow.surfaceThickness : 0
    }
    // qmllint enable unresolved-type

    anchors {
      top: barWindow.surfaceEdge === "top" || barWindow.surfaceVertical
      bottom: barWindow.surfaceEdge === "bottom" || barWindow.surfaceVertical
      left: barWindow.surfaceEdge === "left" || !barWindow.surfaceVertical
      right: barWindow.surfaceEdge === "right" || !barWindow.surfaceVertical
    }

    readonly property var panelMode: root.panelModeFor(screen)

    readonly property bool centerBesideRight: !(root.floatingTop && motion.design===3) && BarModel.centerBesideRight(root.displayCutouts, root.position, screen.name, screen.width, screen.height, screen.devicePixelRatio, panelMode)

    readonly property bool cutoutPending: BarModel.cutoutPending(root.displayCutouts, root.position, screen.name, screen.width, screen.height, screen.devicePixelRatio, panelMode)
    property bool cutoutWaitOver: false
    onCutoutPendingChanged: if (!cutoutPending) cutoutWaitOver = true

    Timer {
      interval: 2000
      running: barWindow.cutoutPending && !barWindow.cutoutWaitOver
      onTriggered: barWindow.cutoutWaitOver = true
    }

    // The same thickness the bar publishes for its screen (screenBarSizes).
    readonly property int thickness: root.thicknessFor(screen)

    // The surface is the strip and nothing more: a drag that strays off it
    // keeps the pointer because the compositor holds a pressed surface's
    // pointer focus until release. Omarchy's Hyprland carries that for an
    // empty workspace (held-pointer-without-keyboard-focus.patch); stock
    // Hyprland drops it there unless something holds keyboard focus.
    //
    // A resize, moving to a side edge or changing thickness, commits the new
    // size with the last buffer still attached, and Hyprland draws that
    // buffer across the new size until a frame at it lands: the strip laid
    // out for its new size, stretched or squeezed into the box. So a resize
    // settles: the strip turns clear, the surface resizes behind a clear
    // buffer, and the strip comes back once a frame at the new size is up.
    // Until its first frame is up the surface follows the bar directly, so a
    // bar that waits for its notch floor maps at it.
    property string surfaceEdge: root.position
    property int surfaceThickness: thickness
    readonly property bool surfaceVertical: surfaceEdge === "left" || surfaceEdge === "right"
    implicitWidth: surfaceVertical ? surfaceThickness : 0
    implicitHeight: surfaceVertical ? 0 : surfaceThickness

    property bool presented: false
    // clearing: waiting on a clear frame before resizing. revealing: waiting
    // on a frame at the new size before showing the strip again.
    property string settle: ""
    property int settleFrames: 0
    // A binding, so the strip is clear in the next frame whatever order the
    // position and thickness handlers run in.
    readonly property bool resizeDue: presented && (root.vertical !== surfaceVertical || thickness !== surfaceThickness)

    function holdSurface() {
      surfaceEdge = root.position
      surfaceThickness = thickness
    }

    function finishSettle() {
      settleWatchdog.stop()
      holdSurface()
      settle = ""
    }

    function requestFrame() {
      var window = barStrip.Window.window
      if (window) window.update()
    }

    // Runs once every binding on the position and thickness has caught up.
    // Mid-settle, the resize takes whatever is current when it lands. Moving
    // between opposite edges keeps the size, and with nothing on screen to
    // stretch, a resize needs no settle either.
    function follow() {
      if (!presented || settle !== "") return
      if (resizeDue && visible && !root.barHidden && !underFullscreen && surfaceThickness > 0 && thickness > 0) {
        settle = "clearing"
        settleFrames = 0
        settleWatchdog.restart()
        requestFrame()
      } else {
        holdSurface()
      }
    }

    Component.onCompleted: if (!cutoutPending) cutoutWaitOver = true
    onThicknessChanged: followLater.restart()
    Connections {
      target: root
      function onPositionChanged() { followLater.restart() }
      function onBarHiddenChanged() { if (root.barHidden && barWindow.settle !== "") barWindow.finishSettle() }
    }

    Timer {
      id: followLater
      interval: 0
      onTriggered: barWindow.follow()
    }

    // Frames stop for a surface Hyprland isn't showing, such as one on an
    // output that went to sleep mid-settle.
    Timer {
      id: settleWatchdog
      interval: 500
      onTriggered: if (barWindow.settle !== "") barWindow.finishSettle()
    }

    Connections {
      target: !barWindow.presented && barWindow.visible ? barStrip.Window.window : null
      function onFrameSwapped() {
        barWindow.holdSurface()
        barWindow.presented = true
      }
    }

    // Counts this window's own presented frames, asking for the next each
    // time. Two after the strip turns clear, the clear one is up even with
    // an opaque frame already in flight.
    Connections {
      target: barWindow.settle !== "" ? barStrip.Window.window : null
      function onFrameSwapped() {
        barWindow.settleFrames++
        if (barWindow.settle === "clearing") {
          if (barWindow.settleFrames >= 2) {
            barWindow.holdSurface()
            barWindow.settle = "revealing"
            barWindow.settleFrames = 0
          }
        } else if (barWindow.resizeDue) {
          barWindow.settle = "clearing"
          barWindow.settleFrames = 0
          settleWatchdog.restart()
        } else {
          var span = barWindow.surfaceVertical ? barWindow.width : barWindow.height
          if (span === barWindow.surfaceThickness && barWindow.settleFrames >= 1) {
            barWindow.finishSettle()
            return
          }
        }
        barWindow.requestFrame()
      }
    }

    color: "transparent"
    surfaceFormat.opaque: false
    WlrLayershell.namespace: "omarchy-bar"
    WlrLayershell.layer: WlrLayer.Top

    // Only drop input while fullscreen covers the screen. A special workspace
    // exposes the bar above the normal workspace beneath it.
    readonly property bool underFullscreen: {
      var monitor = Hyprland.monitorFor(screen)
      var workspace = monitor ? monitor.activeWorkspace : null
      var ipc = monitor ? monitor.lastIpcObject : null
      var special = ipc ? ipc.specialWorkspace : null
      return !!workspace && !!ipc && BarModel.fullscreenOn(Hyprland.toplevels.values,
        workspace.id, workspace.hasFullscreen, special ? special.name : null,
        { x: ipc.x, y: ipc.y, width: screen.width, height: screen.height })
    }

    Connections {
      target: barWindow.screen
      function onGeometryChanged() {
        Hyprland.refreshMonitors()
        Hyprland.refreshToplevels()
      }
    }

    // Under a fullscreen window the strip takes no input: Hyprland 0.56
    // passes the pointer through a faded top layer only while it holds the
    // layer below fullscreen, and it lifts every layer on the monitor back
    // above whenever a window on any other workspace leaves fullscreen, or
    // the layer remaps. The invisible strip would then take the clicks meant
    // for the top of the fullscreen window.
    mask: underFullscreen && !dragActive ? noInputRegion : autoIsland ? islandMask : null

    Region {
      id: noInputRegion
    }

    // The bar itself, along its screen edge.
    Item {
      id: barStrip
      opacity: barWindow.settle === "" && !barWindow.resizeDue ? 1 : 0

      x: root.position === "right" ? parent.width - barWindow.thickness : 0
      y: root.position === "bottom" ? parent.height - barWindow.thickness : 0
      width: root.vertical ? barWindow.thickness : parent.width
      height: root.vertical ? parent.height : barWindow.thickness

      Rectangle {
        anchors.fill: parent
        color: root.floatingTop || root.transparent ? "transparent" : (root.glassy ? root.glassBackground : root.background)
      }

      // Fills a clear or glassy bar with the theme background while the Quake
      // console is down, along the same blend as the text (consoleBlend), so
      // the bar settles as the panel lands and clears as it retracts.
      Rectangle {
        anchors.fill: parent
        color: root.background
        visible: opacity > 0 && (root.transparent || root.glassy)
        opacity: root.consoleBlend
      }

      Loader {
        anchors.horizontalCenter: parent.horizontalCenter
        y: barWindow.notchInset+(barWindow.autoIsland ? 0 : root.slimIsland ? 2 : root.floatingTop ? 4 : 0)
        clip: barWindow.notchInset>0
        transformOrigin: Item.Top
        scale: barWindow.islandZoom
        width: parent.width/scale
        height: (parent.height-y-(root.slimIsland ? 2 : root.floatingTop ? 1 : 0))/scale
        sourceComponent: root.vertical ? verticalBar : horizontalBar
      }
    }

    PopupWindow {
      id: tooltipWindow

      visible: root.tooltipShown && root.tooltipTarget !== null && root.tooltipText !== "" && root.targetBelongsToWindow(root.tooltipTarget, barWindow)
      color: "transparent"
      implicitWidth: Math.ceil(tooltipBubble.implicitWidth)
      implicitHeight: Math.ceil(tooltipBubble.implicitHeight)

      // Each show maps a fresh surface at a whole-number scale before Qt receives
      // the output's fractional one. Keep the bubble transparent until it matches the bar.
      readonly property bool scaleReady: visible && Math.round(devicePixelRatio * 120) === Math.round(barWindow.devicePixelRatio * 120)
      property bool revealed: false

      // Only hiding resets it: at a whole-number scale the ratio dips to 1 after the first frame.
      onVisibleChanged: if (!visible) revealed = false
      onScaleReadyChanged: if (scaleReady) Qt.callLater(function() {
        if (tooltipWindow.scaleReady) tooltipWindow.revealed = true
      })

      anchor {
        window: barWindow
        adjustment: PopupAdjustment.Slide
        edges: Edges.Top | Edges.Left
        gravity: Edges.Bottom | Edges.Right
        rect.width: 1
        rect.height: 1

        onAnchoring: {
          var target = root.tooltipTarget
          if (!root.targetBelongsToWindow(target, barWindow)) return

          var popupWidth = tooltipWindow.implicitWidth
          var popupHeight = tooltipWindow.implicitHeight
          var localX = target.width / 2 - popupWidth / 2
          var localY = target.height + 6

          if (root.position === "bottom") {
            localY = -popupHeight - 6
          } else if (root.position === "left") {
            localX = target.width + 6
            localY = target.height / 2 - popupHeight / 2
          } else if (root.position === "right") {
            localX = -popupWidth - 6
            localY = target.height / 2 - popupHeight / 2
          }

          var point = barWindow.contentItem.mapFromItem(target, localX, localY)
          // qmllint disable unresolved-type
          tooltipWindow.anchor.rect.x = Math.round(point.x)
          tooltipWindow.anchor.rect.y = Math.round(point.y)
          // qmllint enable unresolved-type
        }
      }

      BorderSurface {
        id: tooltipBubble
        opacity: tooltipWindow.revealed ? 1 : 0
        implicitWidth: tooltipLabel.implicitWidth + 20
        implicitHeight: tooltipLabel.implicitHeight + 14
        color: Commons.Color.tooltip.background
        borderSpec: Border.surfaceSpec("tooltip", "border", Commons.Color.tooltip.border, 1)
        radius: motion.windowRadius

        Text {
          id: tooltipLabel
          textFormat: Text.PlainText
          anchors.centerIn: parent
          text: root.tooltipText
          color: Commons.Color.tooltip.text
          font.family: root.fontFamily
          font.pixelSize: Style.font.body
          horizontalAlignment: Text.AlignHCenter
          verticalAlignment: Text.AlignVCenter
        }
      }
    }

    Component {
      id: horizontalBar

      Item {
        anchors.fill: parent

        WidgetPool { id: horizontalPool }
        id: deck
        readonly property bool isle: root.floatingTop && motion.design===3 && !barWindow.centerBesideRight
        readonly property real folded: Math.max(150,hub.clockWidth+86)
        readonly property bool slim: isle && root.slimIsland
        readonly property real mid: slim ? Math.round((width+leftModules.width-rightModules.width-hub.afterWidth+hub.beforeWidth)/2) : width/2
        readonly property int distributedGap: {
          if(!isle || motion.pin!==2) return 0
          let total=0,count=0
          for(const slot of root.moduleSlots) {
            if(!slot || slot.window!==barWindow || (slot.region!=="left" && slot.region!=="right") || slot.moduleName==="io.github.argo1619.pulse" || slot.widgetWidth<=0) continue
            total+=slot.widgetWidth
            count++
          }
          return Math.max(0,Math.min(31,Math.floor((full-total-76)/Math.max(1,count-2))))
        }
        readonly property real meterSpace: Math.floor((width-leftModules.width-rightModules.width-hub.clockWidth-hub.beforeWidth-hub.afterWidth-44)/2)
        readonly property real full: motion.pin ? width-8 : Math.min(width-8,Math.max(hub.clockWidth+hub.beforeWidth+hub.afterWidth+118,leftModules.width+rightModules.width+76))
        Binding { target: barWindow; property: "islandWidth"; value: deck.full*barWindow.islandZoom }
        Binding { target: barWindow; property: "entrance"; value: deck.phase }
        readonly property bool expanded: isle && (motion.pin || barWindow.exposed)
        property int kind: motion.unfold
        property real phase: 0
        property real lightPhase: 0
        property bool outgoingLight: false
        function animateIsland() {
          travel.stop()
          const dest=expanded ? 1 : 0
          if((isle && motion.pin) || phase===dest) { phase=dest;lightPhase=dest;return }
          if(phase<=0 || phase>=1) kind=expanded ? motion.unfold : motion.exitKind
          const duration=Math.round(motion.spanTime(expanded,kind)*Math.abs(dest-phase))
          if(!duration || !barStrip.Window.window) { phase=dest;lightPhase=dest;return }
          if(lightPhase<=0 || lightPhase>=1) outgoingLight=!expanded
          const length=(outgoingLight ? motion.away : motion.flare)
            ? Math.round(motion.lightMs(expanded,kind)*Math.abs(dest-lightPhase)) : 0
          travel.start(dest,duration,expanded ? length : Math.min(duration,length))
        }
        // Each output owns its animation clock. Queue a new frame only while
        // this window is moving. Cap long frames to avoid jumping across the
        // transition after e.g. shader warmup or a busy compositor.
        Connections {
          id: travel
          property bool playing: false
          target: playing ? barStrip.Window.window : null
          property real from: 0
          property real to: 0
          property real beamFrom: 0
          property int duration: 0
          property int beamDuration: 0
          property int elapsed: 0
          property double first: 0
          property double last: 0
          property int longest: 0
          property int count: 0
          function stop() {
            playing=false
            finishGuard.stop()
          }
          function start(dest,ms,lightMs) {
            from=deck.phase; beamFrom=deck.lightPhase; to=dest
            duration=ms; beamDuration=lightMs
            first=0; last=0; longest=0; count=0; elapsed=0
            playing=true
            finishGuard.interval=Math.max(ms,lightMs)+340
            finishGuard.restart()
            barWindow.requestFrame()
          }
          function finish() {
            stop()
            deck.phase=to
            deck.lightPhase=to
          }
          function onFrameSwapped() {
            if(!playing) return
            const now=Date.now()
            if(!first) first=now
            const delta=last ? Math.max(0,now-last) : 0
            last=now
            elapsed+=Math.min(delta,32)
            if(elapsed<=duration || deck.phase!==to) {
              longest=Math.max(longest,delta)
              count++
              deck.phase=elapsed>=duration ? to : from+(to-from)*elapsed/duration
              if(elapsed>=duration && to===1 && from===0) report()
            }
            deck.lightPhase=elapsed>=beamDuration ? to : beamFrom+(to-beamFrom)*elapsed/beamDuration
            if(elapsed>=Math.max(duration,beamDuration)) finish()
            else barWindow.requestFrame()
          }
          function report() {
            if(count<3 || last<=first || !partner.pulse || !("openingStats" in partner.pulse)) return
            const fps=Math.round(1000*(count-1)/(last-first))
            partner.pulse.openingStats=pulseStrings.t("pulse.179")+fps+pulseStrings.t("pulse.000")+longest+pulseStrings.t("pulse.003")
          }
        }
        // Occluded Wayland surfaces can stop receiving swap signals.
        Timer { id: finishGuard; onTriggered: travel.finish() }
        onExpandedChanged: { Qt.callLater(animateIsland); if(expanded) {motion.now=Math.floor(Date.now()/1000); refreshSoon.restart()} }
        Component.onCompleted: Qt.callLater(animateIsland)
        function ramp(a,b) {
          const t=Math.max(0,Math.min(1,(phase-a)/(b-a)))
          return t*t*(3-2*t)
        }
        readonly property var pose: motion.pose(kind,isle ? phase : 1)
        readonly property real progress: ramp(0,.88)
        readonly property real innerAlpha: ramp(.31,.67)
        readonly property real wingAlpha: ramp(.36,.64)
        transform: [
          Scale { origin.x: deck.width/2; xScale: deck.pose.sx; yScale: deck.pose.sy },
          Rotation { origin.x: deck.width/2; axis.x: 1; axis.y: 0; axis.z: 0; angle: deck.pose.turn },
          Translate { y: deck.pose.dy*deck.height }
        ]
        opacity: pose.alpha
        enabled: !barWindow.autoIsland || phase>.68
        Island {
          id: pill
          capsule: true
          anchors.horizontalCenter: parent.horizontalCenter
          y: barWindow.autoIsland ? -20 : 0
          height: (barWindow.autoIsland ? 20 : 0)+deck.height
          width: deck.full
          // Soft accent along the upper lip, travelling out with the two wings.
          Rectangle {
            anchors.horizontalCenter: parent.horizontalCenter
            y: 0
            width: parent.width*.74
            height: 1
            opacity: motion.frame ? .35+.35*deck.progress : 0
            gradient: Gradient {
              orientation: Gradient.Horizontal
              GradientStop { position: 0; color: Util.alpha(motion.accent,0) }
              GradientStop { position: .5; color: motion.accent }
              GradientStop { position: 1; color: Util.alpha(motion.accent,0) }
            }
          }
        }
        Loader {
          anchors.centerIn: parent
          width: deck.full-8
          height: parent.height-4
          active: deck.isle && !motion.pin && (motion.flare!==0 || motion.away!==0)
          sourceComponent: motion.lightShow
          onLoaded: {
            item.t=Qt.binding(function(){return deck.lightPhase})
            item.outgoing=Qt.binding(function(){return deck.outgoingLight})
          }
          z: 6
        }
        Loader {
          id: wash
          active: deck.isle && motion.aura!==0
          anchors.centerIn: parent
          width: deck.full-6
          height: parent.height-4
          sourceComponent: motion.pointerArt
          onLoaded: {
            item.px=Qt.binding(function(){ return (barWindow.pointerXY.x-barWindow.width/2)/barWindow.islandZoom+deck.width/2-wash.x })
            item.py=Qt.binding(function(){ return (barWindow.pointerXY.y-barWindow.notchInset)/barWindow.islandZoom-wash.y-(barWindow.autoIsland ? 0 : deck.slim ? 2 : 4) })
            item.engaged=Qt.binding(function(){ return deck.expanded && deck.phase>.73 && (tracking.hovered || stripMouse.containsMouse) && !barWindow.dragActive })
          }
        }
        readonly property string pulseKey: isle ? (root.layoutWidgets.sections.left.find(k=>root.entryId(root.layoutWidgets.entries[k])==="io.github.argo1619.pulse") || "") : ""
        readonly property real meterOffset: Math.ceil(hub.clockWidth/2+Math.max(hub.beforeWidth,hub.afterWidth)+25)
        // Live occupies the inner ends of the two meter lanes. The centre
        // controls keep their original width and their own input regions.
        readonly property real lane: Math.floor(full/2-meterOffset-15)
        readonly property bool showLive: !barWindow.noticeHere && isle && !slim && lane>=128 && !barWindow.dragActive && motion.activity!==""
        property real liveFraction: showLive ? 1 : 0
        Behavior on liveFraction { NumberAnimation { duration: Style.duration(190); easing.type: Easing.OutCubic } }
        readonly property real liveSpan: Math.round(Math.min(210,lane*.70)*liveFraction)
        readonly property real meterStart: meterOffset+liveSpan
        Item {
          id: liveRow
          anchors.fill: parent
          z: 4
          opacity: deck.opening*deck.liveFraction
          visible: opacity>0 && deck.showLive && deck.liveSpan>16
          readonly property bool music: motion.activity==="music"
          readonly property bool demo: motion.activity==="demo"
          readonly property bool done: motion.activity==="done"
          readonly property bool known: music && motion.lengthSec>0 && motion.player && motion.player.positionSupported
          readonly property real progress: known ? Math.min(1,motion.elapsed/motion.lengthSec) : (motion.entry?.pct ?? -1)
          Item {
            id: liveLabel
            Navigator { z: 2 }
            x: Math.round(deck.mid-deck.meterStart+4)
            width: Math.max(0,deck.liveSpan-6)
            height: 30
            clip: true
            Text {
              width: parent.width; y: 1
              text: motion.headline; textFormat: Text.PlainText
              elide: motion.activity==="down" || motion.activity==="done" ? Text.ElideMiddle : Text.ElideRight
              color: motion.ink; font.family: Style.font.family; font.pixelSize: 12; font.bold: true
            }
            Text {
              width: parent.width; y: 16
              text: (motion.feed.length>1 ? (motion.indexLive+1)+"/"+motion.feed.length+"  " : "")+motion.subtitle; textFormat: Text.PlainText; elide: Text.ElideRight
              color: Util.mix(motion.ink,motion.base,.24); font.family: Style.font.family; font.pixelSize: 10
            }
          }
          Item {
            x: Math.round(deck.mid+deck.meterOffset+2)
            width: liveLabel.width; height: 30
            Navigator { z: 2 }
            clip: true
            Text {
              width: parent.width; y: 3
              text: liveRow.known ? motion.clockText(motion.elapsed)+" / "+motion.clockText(motion.lengthSec) :
                liveRow.music ? pulseStrings.t("pulse.038") : (motion.entry?.status || "")
              textFormat: Text.PlainText; elide: Text.ElideRight
              horizontalAlignment: Text.AlignHCenter
              font.pixelSize: 11; font.family: Style.font.family; color: motion.ink
            }
            Rectangle {
              id: liveRail
              y: 21; height: 3; width: parent.width; radius: 1.5
              color: Util.alpha(motion.accent,.20)
              Rectangle {
                height: parent.height; radius: 1.5; color: motion.accent
                width: parent.width*(liveRow.progress<0 ? .28 : liveRow.progress)
                Behavior on width { enabled: deck.liveFraction===1; NumberAnimation { duration: Style.duration(220); easing.type: Easing.OutCubic } }
                property real phase: 0
                x: liveRow.progress<0 ? phase*(parent.width-width) : 0
                SequentialAnimation on phase {
                  loops: Animation.Infinite
                  running: liveRow.visible && liveRow.progress<0 && Style.duration(1)>0
                  NumberAnimation { to: 1; duration: Style.duration(900); easing.type: Easing.InOutSine }
                  NumberAnimation { to: 0; duration: Style.duration(900); easing.type: Easing.InOutSine }
                }
              }
            }
          }
        }
        Item {
          id: alertRow
          visible: deck.isle && !deck.slim && barWindow.noticeHere
          opacity: deck.ramp(.33,.69)
          z: 12
          height: 30
          width: deck.full-36
          anchors.horizontalCenter: parent.horizontalCenter
          readonly property var msg: motion.notice
          Text {
            id: badge
            x: 4; anchors.verticalCenter: parent.verticalCenter
            text: alertRow.msg?.count>1 ? "● "+alertRow.msg.count : "●"
            color: motion.accent; font.pixelSize: 12
          }
          Text {
            id: messageTitle
            x: badge.x+badge.width+11; y: 1
            width: parent.width-x-44
            text: alertRow.msg?.title || ""; textFormat: Text.PlainText
            font.family: Style.font.family; font.bold: true; font.pixelSize: 12
            color: motion.ink; elide: Text.ElideRight
          }
          Text {
            x: messageTitle.x; width: messageTitle.width; y: 15
            text: alertRow.msg?.detail || ""; textFormat: Text.PlainText
            font.family: Style.font.family; font.pixelSize: 11
            color: Util.mix(motion.ink,motion.base,.19); elide: Text.ElideRight
          }
          Rectangle {
            visible: (alertRow.msg?.progress ?? -1)>=0
            x: messageTitle.x; y: 29; height: 2; radius: 1
            width: messageTitle.width*Math.max(0,alertRow.msg?.progress || 0)
            color: motion.accent
          }
          MouseArea {
            anchors.fill: parent; anchors.rightMargin: 35
            cursorShape: Qt.PointingHandCursor
            acceptedButtons: Qt.LeftButton | Qt.RightButton
            onClicked: e=>{ if(e.button===Qt.RightButton) motion.inbox.dismissNewest(true); else motion.inbox.showDetails() }
          }
          Text {
            anchors.right: parent.right; height: 30; width: 34
            verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
            text: "×"; font.pixelSize: 21; color: motion.ink
            MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: motion.inbox.dismissNewest(true) }
          }
        }
        readonly property real opening: barWindow.noticeHere ? 0 : ramp(.33,.69)
        Binding {
          target: partner.pulse
          property: "islandScreen"
          when: !!partner.pulse && "islandScreen" in partner.pulse
          value: barWindow.screen
        }
        Binding {
          target: partner.pulse
          property: "meterLimit"
          when: !!partner.pulse && "meterLimit" in partner.pulse
          value: deck.slim ? Math.max(26,deck.meterSpace) : deck.isle ? Math.max(26,deck.lane-deck.liveSpan) : 1000
        }
        Repeater {
          id: meterSlots
          model: deck.pulseKey ? [deck.pulseKey] : []
          ModuleSlot {
            required property string modelData
            widgetKey: modelData
            z: 3
            window: barWindow
            pool: horizontalPool
            region: "left"
            x: Math.round(deck.mid-(deck.slim ? hub.clockWidth/2+hub.beforeWidth+4 : deck.meterStart)-width)
            y: Math.round(((deck.slim ? deck.height : 30)-height)/2)
            opacity: deck.opening
            enabled: deck.opening>.94
            transform: Translate { x: 34*(1-deck.opening) }
          }
        }
        Loader {
          id: partner
          Binding { target: barWindow; property: "mirroredMeter"; value: partner }
          SlotHover {
            z: -1
            lit: !!partner.pulse && (barWindow.hotSlot===partner || root.activePopout===partner.pulse)
          }
          z: 3
          readonly property var pulse: meterSlots.count && meterSlots.itemAt(0) ? meterSlots.itemAt(0).activeItem : null
          sourceComponent: pulse && pulse.partnerView ? pulse.partnerView : null
          width: pulse ? pulse.implicitWidth : 0
          height: 24
          x: Math.round(deck.mid+(deck.slim ? hub.clockWidth/2+hub.afterWidth+4 : deck.meterStart))
          y: deck.slim ? Math.round((deck.height-height)/2) : 3
          enabled: deck.opening>.94
          opacity: deck.opening
          transform: Translate { x: -34*(1-deck.opening) }
        }
        Rectangle {
          id: divider
          visible: deck.isle && !deck.slim && motion.seam!==3
          anchors.horizontalCenter: parent.horizontalCenter
          y: 31
          height: 1
          width: Math.max(0,(deck.full-48)*deck.ramp(.14,.72))
          property real energy: visible && (motion.seam===2 || (motion.beatFx && motion.frame>0)) ? motion.bass : 0
          Behavior on energy { NumberAnimation { duration: Style.duration(58) } }
          Repeater {
            model: motion.beatFx && motion.seam!==2 && motion.frame>0 ? 2 : 0
            Rectangle {
              required property int index
              visible: divider.energy>.01
              radius: 1
              width: divider.width*.29
              height: 2
              x: (divider.width-width)/2+(index ? 1 : -1)*(1-divider.energy)*divider.width*.35
              opacity: divider.energy*[.4,.7,1][motion.strength]
              gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: Util.alpha(motion.accent,0) }
                GradientStop { position: .5; color: motion.ink }
                GradientStop { position: 1; color: Util.alpha(motion.accent,0) }
              }
            }
          }
          Rectangle {
            visible: divider.visible && (motion.seam===1 || motion.seam===2)
            height: 2; y: -0.5; radius: 1
            width: Math.min(divider.width,motion.seam===2 ? 52+divider.energy*divider.width*.78 : 110)
            readonly property real spot: barWindow.hotSlot && motion.seam===1 ? barWindow.hotSlot.mapToItem(divider,barWindow.hotSlot.width/2,0).x : divider.width/2
            x: Math.max(0,Math.min(divider.width-width,spot-width/2))
            Behavior on x { enabled: motion.seam===1 && deck.phase===1; NumberAnimation { duration: motion.ms(230); easing.type: Easing.OutCubic } }
            opacity: motion.seam===2 ? .35+divider.energy*.65 : barWindow.hotSlot ? .95 : .35
            Behavior on opacity { NumberAnimation { duration: motion.ms(135) } }
            gradient: Gradient {
              orientation: Gradient.Horizontal
              GradientStop { position: 0; color: Util.alpha(motion.accent,0) }
              GradientStop { position: .5; color: motion.accent }
              GradientStop { position: 1; color: Util.alpha(motion.accent,0) }
            }
          }
          opacity: deck.innerAlpha
          gradient: Gradient {
            orientation: Gradient.Horizontal
            GradientStop { position: 0; color: "transparent" }
            GradientStop { position: .5; color: Util.alpha(motion.accent,.55) }
            GradientStop { position: 1; color: "transparent" }
          }
        }
        Rectangle {
          visible: deck.isle && !deck.slim && motion.seam!==3
          x: (deck.width+leftModules.width-rightModules.width)/2
          y: 42; height: 15; width: 1; radius: .5
          color: Util.alpha(motion.accent,.45)
          opacity: deck.wingAlpha
        }
        Island {
          whole: true
          barFallback: barWindow.centerBesideRight
          x: motion.edgeGap
          width: parent.width - 2*motion.edgeGap
          height: parent.height
        }
        Island {
          x: motion.edgeGap
          width: leftModules.width > 0 ? leftModules.width + 26 : 0
          height: parent.height
        }
        Island {
          anchors.right: parent.right
          anchors.rightMargin: motion.edgeGap
          width: rightModules.width > 0 ? rightModules.width + 26 : 0
          height: parent.height
        }

        CenterModules {
          id: hub
          opacity: barWindow.noticeHere ? 0 : 1
          enabled: !barWindow.noticeHere
          reveal: deck.isle ? deck.innerAlpha : 1
          width: parent.width
          x: deck.mid-width/2
          height: deck.isle && !deck.slim ? 30 : parent.height
          window: barWindow
          pool: horizontalPool
          drawn: !barWindow.centerBesideRight
        }

        LeftModules {
          id: leftModules
          columnSpacing: deck.distributedGap
          keys: deck.pulseKey ? root.layoutWidgets.sections.left.filter(k=>k!==deck.pulseKey) : root.layoutWidgets.sections.left
          window: barWindow
          pool: horizontalPool
          anchors.left: parent.left
          opacity: deck.isle ? deck.wingAlpha : 1
          enabled: !deck.isle || deck.wingAlpha>.95
          anchors.leftMargin: deck.slim ? 12 : deck.isle ? Math.round((deck.width-deck.full)/2+24) : root.floatingTop ? motion.edgeGap + 13 : Style.space(8)
          anchors.verticalCenterOffset: deck.isle && !deck.slim ? 15 : 0
          anchors.verticalCenter: parent.verticalCenter
        }

        RightModules {
          window: barWindow
          pool: horizontalPool
          id: rightModules
          columnSpacing: deck.distributedGap
          anchors.right: parent.right
          opacity: deck.isle ? deck.wingAlpha : 1
          enabled: !deck.isle || deck.wingAlpha>.95
          anchors.rightMargin: deck.slim ? 12 : deck.isle ? Math.round((deck.width-deck.full)/2+24) : root.floatingTop ? motion.edgeGap + 13 : Style.space(8)
          anchors.verticalCenterOffset: deck.isle && !deck.slim ? 15 : 0
          anchors.verticalCenter: parent.verticalCenter
        }

        // Where a display notch covers the middle of the bar, the center
        // sections run on just left of the right one. They keep their regions,
        // so settings pushes, drag and drop, and panel routing still address
        // them. The gap lets a drop at the seam land in the section the pointer
        // is nearer to.
        CenterSections {
          window: barWindow
          pool: horizontalPool
          active: barWindow.centerBesideRight
          besideRight: true
          anchors.right: rightModules.left
          anchors.rightMargin: Style.space(4)
          anchors.top: parent.top
          anchors.bottom: parent.bottom
        }
      }
    }

    Component {
      id: verticalBar

      Item {
        anchors.fill: parent

        WidgetPool { id: verticalPool }

        CenterModules {
          anchors.fill: parent
          window: barWindow
          pool: verticalPool
        }

        LeftModules {
          window: barWindow
          pool: verticalPool
          anchors.top: parent.top
          anchors.topMargin: Style.space(8)
          anchors.horizontalCenter: parent.horizontalCenter
        }

        RightModules {
          window: barWindow
          pool: verticalPool
          anchors.bottom: parent.bottom
          anchors.bottomMargin: Style.space(8)
          anchors.horizontalCenter: parent.horizontalCenter
        }
      }
    }
  }

  Component { id: emptyModuleComponent; Item { implicitWidth: 0; implicitHeight: 0; visible: false } }

  component DragGhostPanel: PanelWindow {
    id: ghostWindow

    required property var ghostScreen
    readonly property bool active: !!root.barDragSource && root.sameScreen(root.barDragScreen, ghostScreen)
    readonly property var sourceItem: root.barDragSource ? root.barDragSource.activeItem : null
    readonly property bool poofShown: !!root.barPoof && root.sameScreen(root.barPoof.screen, ghostScreen)

    visible: (active && sourceItem !== null) || poofShown
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-bar-drag-ghost"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    // Visual-only drag feedback. Keep the input region empty so the ghost can
    // sit under the cursor without stealing the MouseArea's active pointer grab.
    mask: Region {}

    // The widget at its size in the bar, outlined like the room it leaves
    // and the room it would land in (DragSpacer).
    Item {
      visible: ghostWindow.active && ghostWindow.sourceItem !== null
      x: Math.round(root.barDragScreenX - root.barDragOffsetX)
      y: Math.round(root.barDragScreenY - root.barDragOffsetY)
      width: root.barDragGhostWidth
      height: root.barDragGhostHeight
      // Pulled past the removal threshold, the ghost shrinks and dims: let
      // go now and the widget poofs away instead of moving.
      scale: root.barDragRemoveArmed ? 0.82 : 1
      opacity: root.barDragRemoveArmed ? 0.55 : 1

      Behavior on scale { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
      Behavior on opacity { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }

      RoomOutline { opacity: root.transparent ? 0.45 : 0.94 }

      Image {
        anchors.fill: parent
        source: root.barDragImageUrl
        fillMode: Image.Stretch
        smooth: true
        opacity: 0.84
      }
    }

    // The puff of smoke a widget pulled off the bar vanishes in. Its ghost
    // pops, swelling as it fades, while a cloud billows out of the space it
    // filled and thins away, throwing off a few specks. The cloud takes the
    // widget's own footprint, so a wide widget leaves a wide cloud, and is
    // laid out afresh for each poof so no two look alike.
    Item {
      id: poof

      // 0 to 1 through the poof. Each part runs on its own stretch of it.
      property real progress: 1
      // The poof playing here, kept through its last frames.
      property var spec: ({ x: 0, y: 0, width: 0, height: 0, image: "", seed: 0 })

      readonly property real spanX: Math.max(Style.spaceReal(16), poof.spec.width / 2)
      readonly property real spanY: Math.max(Style.spaceReal(16), poof.spec.height / 2)
      readonly property real puffSize: Util.clamp(Math.min(poof.spec.width, poof.spec.height) * 1.1, Style.spaceReal(16), Style.spaceReal(34))
      // Room around the puffs at their furthest, so the blur isn't clipped.
      readonly property real margin: puffSize * 1.4 + Style.spaceReal(16)

      // A steady pseudo-random 0 to 1 for part n of this poof.
      function noise(n) {
        var v = Math.sin(n * 12.9898 + poof.spec.seed * 78.233) * 43758.5453
        return v - Math.floor(v)
      }
      // How far along a part starting `from` and ending `to` is.
      function phase(from, to) {
        return Util.clamp((progress - from) / (to - from), 0, 1)
      }
      function outCubic(t) { return 1 - Math.pow(1 - t, 3) }
      function outBack(t) { return 1 + 2.4 * Math.pow(t - 1, 3) + 1.4 * Math.pow(t - 1, 2) }

      visible: ghostWindow.poofShown
      x: Math.round(poof.spec.x)
      y: Math.round(poof.spec.y)

      Connections {
        target: root
        function onBarPoofChanged() {
          if (!root.barPoof || !root.sameScreen(root.barPoof.screen, ghostWindow.ghostScreen)) return
          poof.spec = root.barPoof
          poofAnimation.restart()
        }
      }

      NumberAnimation {
        id: poofAnimation
        target: poof
        property: "progress"
        from: 0
        to: 1
        duration: Style.duration(560)
      }

      // The ghost, picking up as the drag left it.
      Image {
        readonly property real t: poof.outCubic(poof.phase(0, 0.3))

        width: poof.spec.width
        height: poof.spec.height
        x: -width / 2
        y: -height / 2
        source: poof.spec.image
        fillMode: Image.Stretch
        smooth: true
        scale: 0.82 + 0.45 * t
        opacity: 0.84 * 0.55 * (1 - t)
      }

      // Overlapping puffs blurred into one soft cloud, ringed faintly in the
      // bar's background so it reads over light windows and dark alike.
      Item {
        id: cloud

        width: (poof.spanX + poof.margin) * 2
        height: (poof.spanY + poof.margin) * 2
        x: -width / 2
        y: -height / 2
        // Built with the ghost's surface rather than at the release, which
        // would cost the poof its first frames while the effect sets up.
        // Until the poof plays the cloud holds nothing to draw.
        layer.enabled: ghostWindow.visible
        layer.effect: MultiEffect {
          blurEnabled: true
          blur: 0.6
          blurMax: 20
          shadowEnabled: true
          shadowColor: root.background
          shadowBlur: 0.9
          shadowOpacity: 0.7
          shadowHorizontalOffset: 0
          shadowVerticalOffset: 0
        }

        Repeater {
          model: 14

          Rectangle {
            required property int index
            // The first sits in the middle; the rest ring it unevenly.
            readonly property real angle: Math.PI * 2 * (index + poof.noise(index) * 0.7) / 13
            readonly property real reach: index === 0 ? 0 : 0.3 + 0.7 * poof.noise(index + 20)
            readonly property real begin: index === 0 ? 0 : 0.1 * poof.noise(index + 40)
            readonly property real end: 0.82 + 0.18 * poof.noise(index + 60)
            readonly property real t: poof.phase(begin, end)
            // Billows out fast, overshooting a touch, then drifts, rises and
            // swells as it thins, the way smoke spreads.
            readonly property real grow: poof.outBack(Math.min(1, t / 0.4))
            readonly property real size: poof.puffSize * (index === 0 ? 1.25 : 0.6 + 0.55 * poof.noise(index + 80)) * (0.3 + 0.8 * grow + 0.4 * t)
            readonly property real drift: 0.55 + 0.55 * poof.outCubic(t)

            width: size
            height: size
            radius: size / 2
            x: cloud.width / 2 + Math.cos(angle) * poof.spanX * reach * drift - size / 2
            y: cloud.height / 2 + Math.sin(angle) * poof.spanY * reach * drift - Style.spaceReal(10) * poof.outCubic(t) - size / 2
            color: root.barForeground
            // In at once, holding while it billows, thinning away after.
            opacity: Math.min(1, t / 0.08) * (1 - Math.pow(Math.max(0, t - 0.3) / 0.7, 1.4)) * 0.9
          }
        }
      }

      Repeater {
        model: 7

        Rectangle {
          required property int index
          readonly property real angle: Math.PI * 2 * (index + 0.5 + poof.noise(index + 100) * 0.6) / 7
          readonly property real reach: 1.15 + 0.6 * poof.noise(index + 120)
          readonly property real t: poof.phase(0.04, 0.7 + 0.2 * poof.noise(index + 140))
          readonly property real fly: poof.outCubic(t)
          readonly property real size: Style.spaceReal(2) + Style.spaceReal(1.5) * poof.noise(index + 160)

          width: size
          height: size
          radius: size / 2
          x: Math.cos(angle) * (poof.spanX + poof.puffSize * 0.6) * reach * fly - size / 2
          y: Math.sin(angle) * (poof.spanY + poof.puffSize * 0.6) * reach * fly - size / 2
          color: root.barForeground
          opacity: (t > 0 ? 1 : 0) * (1 - t) * 0.9
        }
      }
    }
  }

  component BarMoveGhostPanel: PanelWindow {
    id: moveGhostWindow

    required property var ghostScreen
    visible: root.barMoveActive && root.sameScreen(root.barMoveScreen, ghostScreen)
    color: "transparent"
    exclusionMode: ExclusionMode.Ignore
    WlrLayershell.namespace: "omarchy-bar-move-ghost"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None

    anchors {
      top: true
      bottom: true
      left: true
      right: true
    }

    // Visual-only preview of the candidate edge. Keep the input region empty
    // so the overlay never steals the gesture area's active pointer grab.
    mask: Region {}

    // One fixed-geometry slab per edge, crossfaded on candidate changes.
    // Resizing a single slab between edges repaints mid-transition and
    // flickers; fading between static ones does not.
    Repeater {
      model: ["top", "bottom", "left", "right"]

      BorderSurface {
        id: edgeSlab

        required property string modelData
        readonly property bool edgeVertical: modelData === "left" || modelData === "right"
        readonly property int edgeSize: edgeVertical ? Style.bar.sizeVertical : Style.bar.sizeHorizontal

        x: modelData === "right" ? parent.width - edgeSize : 0
        y: modelData === "bottom" ? parent.height - edgeSize : 0
        width: edgeVertical ? edgeSize : parent.width
        height: edgeVertical ? parent.height : edgeSize
        color: root.transparent ? "transparent" : root.background
        borderSpec: Border.flat(root.barForeground, 1)
        visible: opacity > 0
        opacity: root.barMoveCandidate === modelData ? (root.transparent ? 0.45 : 0.7) : 0

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic }
        }
      }
    }
  }

  component LeftModules: ModuleList {
    keys: root.layoutWidgets.sections.left
    region: "left"
    fixedEdge: "start"
  }

  component RightModules: ModuleList {
    keys: root.layoutWidgets.sections.right
    region: "right"
    fixedEdge: "end"
  }

  // The gesture area under the whole bar, with the center sections drawn over
  // it in the middle of it.
  component CenterModules: Item {
    id: centerRoot

    property var window: null
    property var pool: null
    // False where a display notch has moved the center sections beside the
    // right one.
    property bool drawn: true
    property real reveal: 1
    readonly property real clockWidth: centerGroup.middleWidth
    readonly property real beforeWidth: centerGroup.beforeWidth
    readonly property real afterWidth: centerGroup.afterWidth

    CenterGestureArea { anchors.fill: parent }

    CenterSections {
      anchors.fill: parent
      id: centerGroup
      reveal: centerRoot.reveal
      window: centerRoot.window
      pool: centerRoot.pool
      active: centerRoot.drawn
    }
  }

  // The center box and the two sections hanging off its edges. In the middle
  // of the bar the box is centered, and centerBegin and centerEnd grow away
  // from it. Beside the right section the three run on as one, growing toward
  // the start of the bar. Placed by hand rather than by a Row or Column, which
  // cannot center one child and hang the others off it.
  component CenterSections: Item {
    id: sections
    property real reveal: 1
    readonly property real middleWidth: centerBox.width
    readonly property real beforeWidth: beginList.width
    readonly property real afterWidth: endList.width

    property var window: null
    property var pool: null
    // Only one set of center sections per bar surface is active; the other
    // shows nothing.
    property bool active: true
    property bool besideRight: false

    implicitWidth: root.vertical ? root.barSize : beginList.width + centerBox.width + endList.width
    implicitHeight: root.vertical ? beginList.height + centerBox.height + endList.height : root.barSize

    Island {
      middle: true
      x: beginList.x - 13
      width: sections.active && sections.implicitWidth > 0 ? sections.implicitWidth + 26 : 0
      height: parent.height
    }

    ModuleList {
      id: beginList
      opacity: sections.reveal
      enabled: sections.reveal > .95
      keys: sections.active ? root.layoutWidgets.sections.centerBegin : []
      window: sections.active ? sections.window : null
      pool: sections.pool
      region: "centerBegin"
      fixedEdge: "end"
      x: root.vertical ? Math.round((sections.width - width) / 2) : centerBox.x - width
      y: root.vertical ? centerBox.y - height : Math.round((sections.height - height) / 2)
    }

    ModuleList {
      id: endList
      opacity: sections.reveal
      enabled: sections.reveal > .95
      keys: sections.active ? root.layoutWidgets.sections.centerEnd : []
      window: sections.active ? sections.window : null
      pool: sections.pool
      region: "centerEnd"
      fixedEdge: sections.besideRight ? "end" : "start"
      x: root.vertical ? Math.round((sections.width - width) / 2) : centerBox.x + centerBox.width
      y: root.vertical ? centerBox.y + centerBox.height : Math.round((sections.height - height) / 2)
    }

    CenterBox {
      id: centerBox
      window: sections.window
      pool: sections.pool
      active: sections.active
      fixedEdge: sections.besideRight ? "end" : "center"
      crossSize: root.vertical ? sections.width : sections.height
      x: root.vertical ? 0 : (sections.besideRight ? beginList.width : Math.round((sections.width - width) / 2))
      y: root.vertical ? Math.round((sections.height - height) / 2) : 0
    }
  }

  // The middle of the bar: the center section's widgets, centered as one
  // group. Empty, it takes no room and the sections beside it meet in the
  // middle of the bar. During a drag on its bar it is outlined like the
  // widgets, around what it holds, a spacer for the dragged widget included,
  // and empty it shows as a line across the bar. A drop lands in it anywhere
  // within the bar's thickness of its middle (BarModel.centerDropZone).
  component CenterBox: Item {
    id: box

    property var window: null
    property var pool: null
    property bool active: true
    property string fixedEdge: "center"
    // The bar's thickness: the least length along the bar a drop into the
    // box reaches.
    property real crossSize: 0
    readonly property bool dragHere: active && !!root.barDragSource && root.sameWindow(root.barDragWindow, window)
    readonly property bool dropInto: dragHere && root.barDragRegion === "center"
    readonly property real extent: root.vertical ? boxList.height : boxList.width

    width: root.vertical ? crossSize : extent
    height: root.vertical ? extent : crossSize

    Component.onCompleted: root.registerCenterBox(box)
    Component.onDestruction: root.unregisterCenterBox(box)

    ModuleList {
      id: boxList
      keys: box.active ? root.layoutWidgets.sections.center : []
      window: box.active ? box.window : null
      pool: box.pool
      region: "center"
      fixedEdge: box.fixedEdge
      firstEdge: box.fixedEdge === "center" ? "end" : ""
      lastEdge: box.fixedEdge === "center" ? "start" : ""
      x: Math.round((box.width - width) / 2)
      y: Math.round((box.height - height) / 2)
    }

    DropOutline {
      visible: box.dragHere
      length: box.extent
      dropInto: box.dropInto
      x: root.vertical ? Math.round((box.width - across) / 2) : 0
      y: root.vertical ? 0 : Math.round((box.height - across) / 2)
    }
  }

  // The outline of a dragged widget's room, inset from its edges: on the
  // ghost, on the room it leaves, and on the room it would land in.
  component RoomOutline: BorderSurface {
    anchors.fill: parent
    anchors.margins: Style.space(1)
    color: root.transparent ? "transparent" : root.background
    borderSpec: Border.flat(root.barForeground, 1)
    radius: Math.min(motion.windowRadius, Math.min(width, height) / 2)
    opacity: root.transparent ? 0.22 : 0.32
  }

  // The outline of a section a drop can go into, the center box or the tray
  // section, during a drag: as wide across the bar as the dragged widget's
  // outline, and `length` along it, or a line where that is nothing.
  component DropOutline: BorderSurface {
    property real length: 0
    property bool dropInto: false
    readonly property real across: Math.max(1, (root.vertical ? root.barDragGhostWidth : root.barDragGhostHeight) - Style.space(1) * 2)

    width: root.vertical ? across : Math.max(1, length)
    height: root.vertical ? Math.max(1, length) : across
    color: "transparent"
    borderSpec: Border.flat(dropInto ? Commons.Color.accent : root.barForeground, 1)
    radius: Math.min(motion.windowRadius, Math.min(width, height) / 2)
    opacity: dropInto ? 1 : 0.5
  }

  // A section's share of the room a drag has opened at one place, with a
  // faint copy of the dragged widget in it. It lives in the section's model
  // only while the room covers its place, and its length follows the room.
  component DragSpacer: Item {
    id: spacer

    required property var modelData
    property string region: ""
    property var window: null
    readonly property int place: modelData.place
    readonly property var dragged: root.barDragSource
    // How much of the room is open here, along the bar.
    readonly property real length: dragged ? (root.barDragLengths[region + ":" + place] || 0) : 0

    clip: true
    implicitWidth: root.vertical ? (dragged ? dragged.widgetWidth : 0) : length
    implicitHeight: root.vertical ? length : (dragged ? dragged.widgetHeight : 0)
    Layout.preferredWidth: implicitWidth
    Layout.preferredHeight: implicitHeight
    Layout.alignment: Qt.AlignLeft | Qt.AlignTop

    Component.onCompleted: root.registerDragSpacer(spacer)
    Component.onDestruction: root.unregisterDragSpacer(spacer)

    RoomOutline {}
    Rectangle {
      visible: motion.design===3 && root.barDragRoom && root.barDragRoom.region===spacer.region && root.barDragRoom.index===spacer.place
      anchors.fill: parent
      anchors.margins: 1
      radius: motion.windowRadius
      color: Util.alpha(motion.accent,.23)
      border.width: 1
      border.color: motion.accent
    }

    Image {
      anchors.centerIn: parent
      width: spacer.dragged ? spacer.dragged.widgetWidth : 0
      height: spacer.dragged ? spacer.dragged.widgetHeight : 0
      source: root.barDragImageUrl
      fillMode: Image.Stretch
      smooth: true
      opacity: 0.22
    }
  }

  component CenterGestureArea: MouseArea {
    id: gestureArea

    property bool dragging: false
    property bool suppressClick: false
    property real pressedX: 0
    property real pressedY: 0
    readonly property real dragThreshold: Style.space(4)

    acceptedButtons: Qt.LeftButton
    cursorShape: dragging ? Qt.ClosedHandCursor : Qt.ArrowCursor
    pressAndHoldInterval: 200

    function startDrag(x, y) {
      if (dragging) return
      dragging = true
      root.beginBarMove(root.targetWindow(gestureArea))
      var scenePoint = gestureArea.mapToItem(null, x, y)
      root.updateBarMove(root.windowScreenPoint(scenePoint, root.barMoveWindow))
    }

    onPressed: function(mouse) {
      dragging = false
      suppressClick = false
      pressedX = mouse.x
      pressedY = mouse.y
    }

    onPressAndHold: function(mouse) {
      // A widget above us propagates its composed press-and-hold down here without
      // ever handing over the grab, so we'd get no release or cancel to end the move.
      if (!gestureArea.pressed) return
      startDrag(mouse.x, mouse.y)
    }

    onPositionChanged: function(mouse) {
      if (!(mouse.buttons & Qt.LeftButton)) return

      if (!dragging) {
        var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
        if (distance < dragThreshold) return
        startDrag(mouse.x, mouse.y)
        return
      }

      var scenePoint = gestureArea.mapToItem(null, mouse.x, mouse.y)
      root.updateBarMove(root.windowScreenPoint(scenePoint, root.barMoveWindow))
    }

    onReleased: function(mouse) {
      if (!dragging) return
      dragging = false
      suppressClick = true
      root.finishBarMove()
      mouse.accepted = true
    }

    onCanceled: {
      dragging = false
      suppressClick = false
      root.clearBarMove()
    }

    onClicked: function(mouse) {
      if (suppressClick) {
        suppressClick = false
        mouse.accepted = true
      }
    }

    onDoubleClicked: function(mouse) {
      if (suppressClick) {
        suppressClick = false
        return
      }
      if (mouse.button === Qt.LeftButton) {
        root.cycleBackground()
        mouse.accepted = true
      }
    }
  }

  // A layout rather than a Row or Column: sizes drive it, so spacers and a
  // folding dragged widget move their neighbours as they grow and shrink,
  // and it keeps placing a widget folded to nothing where it left.
  component ModuleList: GridLayout {
    id: moduleListRoot

    // The widgets the list shows, by their keys (root.layoutWidgets).
    property var keys: []
    property string region: ""
    // The edge of each module that stays put when the module grows: the side
    // this list is anchored by. The centered box grows both ways.
    property string fixedEdge: "center"
    // The edges the first and last of several modules grow from instead, if
    // not the list's own: the centered box's outer modules grow away from the
    // middle of the bar, as centerBegin's and centerEnd's do
    // (BarModel.slotEdge).
    property string firstEdge: ""
    property string lastEdge: ""
    // The bar surface the list is drawn on, where a drag opens room in it.
    // Null for a list that isn't drawn.
    property var window: null
    // The bar surface's widgets, which the list's slots show (WidgetPool).
    property var pool: null
    // Kept between updates, so a row stays the same object for as long as it
    // is shown (BarModel.sectionRows).
    property var rowMemo: ({})
    readonly property var listRows: BarModel.sectionRows(keys, root.sectionSpacers(region, window), rowMemo)

    visible: listRows.length > 0
    flow: root.vertical ? GridLayout.TopToBottom : GridLayout.LeftToRight
    rowSpacing: 0
    columnSpacing: 0

    Repeater {
      // Keyed rows, so a config change or a drag only adds, moves and removes
      // the slots and spacers that changed. A list makes no slots while it is
      // hidden, where they would hold their widgets out of sight, or before it
      // has the pool its slots take their widgets from, as the tray's drawer
      // section until its slot hands it one.
      model: ScriptModel {
        objectProp: "key"
        values: moduleListRoot.visible && moduleListRoot.pool ? moduleListRoot.listRows : []
      }

      delegate: DelegateChooser {
        role: "kind"

        DelegateChoice {
          roleValue: "spacer"

          DragSpacer {
            region: moduleListRoot.region
            window: moduleListRoot.window
          }
        }

        DelegateChoice {
          ModuleSlot {
            required property var modelData
            widgetKey: modelData.key
            region: moduleListRoot.region
            fixedEdge: BarModel.slotEdge(moduleListRoot.keys.length, moduleListRoot.keys.indexOf(modelData.key), moduleListRoot.fixedEdge, moduleListRoot.firstEdge, moduleListRoot.lastEdge)
            pool: moduleListRoot.pool
            window: moduleListRoot.window
          }
        }
      }
    }
  }

  // The tray section's list, which the tray's slot draws inside the tray's
  // drawer and hands its bar surface's pool and window.
  Component {
    id: traySectionComponent

    ModuleList {
      keys: root.layoutWidgets.sections.tray
      region: "tray"
    }
  }

  // A bar surface's widgets: one for each entry in the layout, under the key
  // it keeps wherever it moves (root.layoutWidgets), and lent to the slot
  // that shows it in whichever section that is. A widget moved to another
  // section goes from the slot it leaves to the one made for it there,
  // rather than being built again. Between the two, as one section's list
  // lets go of it and the other's takes it up, it waits here, out of sight
  // and out of the pointer's way. It goes when its entry leaves the layout,
  // and with its bar surface.
  component WidgetPool: Item {
    id: widgetPool

    // Key -> its WidgetHost, and the ModuleSlot showing it.
    property var hosts: ({})
    property var slots: ({})

    width: 0
    height: 0
    clip: true

    // A slot for a key takes its widget, from the pool or from the slot that
    // had it, whichever of the two lists changes first.
    function claim(slot) {
      var key = slot.widgetKey
      var last = slots[key]
      if (last && last !== slot) last.host = null
      slots[key] = slot
      var host = hosts[key] || null
      slot.host = host
      if (host) host.owner = slot
    }

    function release(slot) {
      var key = slot.widgetKey
      if (slots[key] !== slot) return
      delete slots[key]
      slot.host = null
      if (hosts[key]) hosts[key].owner = null
    }

    function addHost(host) {
      hosts[host.key] = host
      var slot = slots[host.key] || null
      host.owner = slot
      if (slot) slot.host = host
    }

    function removeHost(host) {
      if (hosts[host.key] !== host) return
      delete hosts[host.key]
      var slot = slots[host.key]
      if (slot) slot.host = null
    }

    // Keys alone, in a fixed order: a widget's row never moves or changes,
    // and is added and removed with its entry.
    Instantiator {
      model: ScriptModel { values: root.layoutWidgets.keys }
      delegate: WidgetHost { pool: widgetPool }
    }
  }

  // One widget on a bar surface, loaded from its entry, and drawn in the slot
  // that holds it (WidgetPool). It hands the widget its settings, the bar,
  // and the edge its slot's section grows from.
  Component { id: pulseControl; BarWidget {} }

  component WidgetHost: Item {
    id: host

    required property string modelData
    property var pool: null
    readonly property string key: modelData
    readonly property var entry: root.layoutWidgets.entries[key] || null
    // The slot showing it, set by the pool; null while it waits there.
    property var owner: null
    // Whether a slot has held it yet. The widget is loaded only then, so it
    // knows the edge its section grows from before it has a bar.
    property bool placed: false
    readonly property bool dragSource: !!owner && owner.dragSource
    // The edge it grows from, as the slot that last held it says.
    property string fixedEdge: "center"
    // Whether that slot is in the tray's drawer.
    property bool inTraySection: false
    // Whether a fullscreen window covers this widget's bar surface.
    readonly property bool underFullscreen: !!owner && !!owner.window && !!owner.window.underFullscreen
    readonly property string moduleName: root.entryId(entry)
    readonly property var moduleSettings: root.entrySettings(entry)
    readonly property string customType: root.customModuleType(entry)
    readonly property var registryMetadata: root.barWidgetRegistry.metadataFor(root.canonicalWidgetId(moduleName))
    readonly property bool firstParty: registryMetadata && registryMetadata.firstParty === true
    readonly property string pluginApiId: registered ? root.canonicalWidgetId(moduleName) : "bar-entry:" + moduleName
    // Re-evaluate when the registry mutates (Component reference changes,
    // plugin enabled/disabled, etc.). Reading the `widgets` property creates
    // the binding dependency — the wrapped function call alone wouldn't.
    readonly property var registryComponent: {
      if (moduleName === "io.github.argo1619.pulse") return pulseControl
      var w = root.barWidgetRegistry.widgets
      if (customType) return null
      var registryName = root.canonicalWidgetId(moduleName)
      return w[registryName] ? w[registryName].component : null
    }
    readonly property bool qmlCustom: customType === "qml"
    readonly property bool commandCustom: customType === "command"
    readonly property bool registered: registryComponent !== null
    readonly property var activeItem: {
      if (registered) return registryLoader.item
      if (qmlCustom) return qmlLoader.item
      return componentLoader.item
    }
    readonly property real widgetWidth: activeItem && activeItem.visible ? (root.vertical ? root.barSize : activeItem.implicitWidth) : 0
    readonly property real widgetHeight: activeItem && activeItem.visible ? activeItem.implicitHeight : 0

    parent: owner ? owner.widgetHolder : pool
    width: widgetWidth
    height: widgetHeight
    onWidgetWidthChanged: root.noteWidgetsMoved()
    onWidgetHeightChanged: root.noteWidgetsMoved()

    Component.onCompleted: {
      if (pool) pool.addHost(host)
      root.registerWidgetHost(host)
    }
    Component.onDestruction: {
      if (pool) pool.removeHost(host)
      root.unregisterWidgetHost(host)
    }

    // Waiting in the pool, it keeps the edge it had, so a widget handed from
    // one section to another hears only of the edge it lands with.
    onOwnerChanged: {
      root.noteWidgetsMoved()
      if (!owner) {
        unplaced.restart()
        return
      }
      fixedEdge = owner.fixedEdge
      inTraySection = owner.region === "tray"
      placed = true
    }
    // One no slot takes up again by the time the update is over, as one in
    // the tray's drawer while the tray is off the bar, is unloaded rather
    // than left running where nothing shows it, and loaded again when a slot
    // holds it.
    Timer {
      id: unplaced
      interval: 0
      onTriggered: if (!host.owner) host.placed = false
    }
    Connections {
      target: host.owner
      function onFixedEdgeChanged() { host.fixedEdge = host.owner.fixedEdge }
    }

    Loader {
      id: componentLoader
      active: host.placed && !host.qmlCustom && !host.registered
      sourceComponent: host.commandCustom ? customCommandModuleComponent : emptyModuleComponent
      width: host.widgetWidth
      height: host.widgetHeight
      opacity: host.dragSource ? 0.22 : 1.0
      onLoaded: {
        host.injectProps()
        Qt.callLater(host.injectProps)
      }
    }

    Loader {
      id: registryLoader
      active: host.placed && host.registered
      sourceComponent: host.registered ? host.registryComponent : null
      width: host.widgetWidth
      height: host.widgetHeight
      opacity: host.dragSource ? 0.22 : 1.0
      onLoaded: {
        host.injectProps()
        Qt.callLater(host.injectProps)
      }
    }

    Loader {
      id: qmlLoader
      active: host.placed && host.qmlCustom
      source: host.qmlCustom ? root.customModuleSource(host.entry) : ""
      width: host.widgetWidth
      height: host.widgetHeight
      opacity: host.dragSource ? 0.22 : 1.0
      onLoaded: {
        host.injectProps()
        Qt.callLater(host.injectProps)
      }
    }

    onActiveItemChanged: Qt.callLater(injectProps)
    onModuleSettingsChanged: injectProps()
    onFixedEdgeChanged: injectProps()
    onInTraySectionChanged: injectProps()
    onUnderFullscreenChanged: injectProps()

    // PopupCard normally anchors to its button. On the island use the full strip,
    // leaving KeyboardPanel to keep its own horizontal alignment.
    property var anchoredCards: []
    function findCards(item,depth,out) {
      if(!item || !item.data || depth>3) return
      for(const obj of item.data) {
        if(!obj) continue
        if("centerOnBar" in obj && "anchorItem" in obj && "triggerMode" in obj) out.push(obj)
        else if(obj instanceof Item && !("text" in obj)) findCards(obj,depth+1,out)
      }
    }
    Instantiator {
      model: host.anchoredCards
      delegate: Binding {
        required property var modelData
        target: modelData
        property: "centerOnBar"
        when: root.floatingTop && motion.design===3 && !!modelData
        value: true
        restoreMode: Binding.RestoreBindingOrValue
      }
    }
    function injectProps() {
      var target = activeItem
      if (!target) return
      const cards=[]
      findCards(target,0,cards)
      if(cards.length!==anchoredCards.length || cards.some((v,i)=>v!==anchoredCards[i])) anchoredCards=cards
      // Ahead of bar: a widget can start laying itself out the moment it has
      // a bar, as the indicators do by reporting which are already active.
      if (moduleName==="io.github.argo1619.pulse" && "effects" in target) target.effects=motion
      if ("fixedEdge" in target) target.fixedEdge = fixedEdge
      if ("inTraySection" in target) target.inTraySection = inTraySection
      if ("bar" in target) target.bar = firstParty
        ? root : root.pluginBarApiFor(pluginApiId, moduleName, registered)
      if ("moduleName" in target) target.moduleName = moduleName
      if ("settings" in target) target.settings = moduleSettings
      if ("underFullscreen" in target && ((registered && firstParty) || target.acceptsUnderFullscreen === true))
        target.underFullscreen = underFullscreen
    }

    Component {
      id: customCommandModuleComponent
      CustomCommandModule { entry: host.entry }
    }
  }

  component Navigator: MouseArea {
    anchors.fill: parent
    cursorShape: Qt.PointingHandCursor
    acceptedButtons: Qt.LeftButton | Qt.RightButton
    onClicked: e=>motion.stepLive(e.button===Qt.LeftButton ? 1 : -1)
    onWheel: e=>{ if(e.angleDelta.y) motion.stepLive(e.angleDelta.y>0 ? -1 : 1) }
  }
  component SlotHover: Loader {
    id: over
    required property bool lit
    property real amount: lit && motion.highlight!==3 ? 1 : 0
    Behavior on amount {
      NumberAnimation {
        duration: motion.ms(over.lit ? (motion.highlight>=8 ? 285 : 195) : 240)
        easing.type: motion.highlight>=8 ? Easing.InOutSine : Easing.OutCubic
      }
    }
    active: amount>0 && width>2 && height>2
    anchors.centerIn: parent
    width: Math.max(0,parent.width-2)
    height: Math.min(24,parent.height)
    sourceComponent: motion.hoverArt
    onLoaded: item.amount=Qt.binding(function(){return over.amount})
  }

  // A widget's place in its section. It shows the widget its bar surface
  // keeps under its key, lent by the pool (WidgetPool), is sized by it, and
  // takes the pointer: clicks, the open-panel mark, and drags.
  component ModuleSlot: Item {
    id: slot

    property string widgetKey: ""
    property string region: ""
    property string fixedEdge: "center"
    property var pool: null
    // The bar surface its section is drawn on.
    property var window: null
    // The widget, while the slot holds it (WidgetPool.claim).
    property var host: null
    readonly property var entry: host ? host.entry : null
    readonly property string moduleName: host ? host.moduleName : ""
    readonly property var activeItem: host ? host.activeItem : null
    readonly property bool hovered: moduleHover.hovered
    readonly property bool dragSource: root.barDragSource === slot
    // A widget let go of past the removal threshold leaves the bar the
    // moment its poof starts, though its entry stays in the layout until
    // the poof has played.
    readonly property bool removalPending: root.isPendingRemoval(widgetKey)
    readonly property bool panelOpen: root.activePopout === slot.activeItem
    // Modules bigger than the mark they want (a text label in a padded slot,
    // a multi-line stack on a vertical bar) can say how long the open-panel
    // dot should be along the bar, so it tracks what the module paints
    // instead of a fraction of whatever slot it happens to fill.
    readonly property real panelIndicatorExtent: {
      var mark = panelIndicatorItem
      if (mark) return Math.max(Style.space(10), Math.round((root.vertical ? mark.height : mark.width) * 0.55))
      var key = root.vertical ? "openPanelIndicatorHeight" : "openPanelIndicatorWidth"
      var hint = activeItem && key in activeItem ? activeItem[key] : undefined
      if (hint !== undefined && hint !== null && hint > 0) return Math.round(hint)
      return Math.max(Style.space(10), Math.round((root.vertical ? slot.widgetHeight : slot.widgetWidth) * 0.55))
    }
    // A module holding several things a panel can open from (the tray's
    // icons) names the one whose panel is open, and the mark sits under it
    // rather than under the middle of the module.
    readonly property Item panelIndicatorItem: activeItem && "openPanelIndicatorItem" in activeItem ? activeItem.openPanelIndicatorItem : null
    readonly property real panelIndicatorCenter: {
      var mark = panelIndicatorItem
      if (!mark) return (root.vertical ? widgetArea.height : widgetArea.width) / 2
      // A menu opened while the drawer is still sliding open moves with it;
      // mapToItem alone would not re-run as the item moves.
      var reveal = "revealProgress" in activeItem ? activeItem.revealProgress : 0
      var point = mark.mapToItem(widgetArea, mark.width / 2, mark.height / 2)
      return root.vertical ? point.y : point.x
    }
    // The tray, or a clone of it, hosts the tray section in its drawer; one
    // inside the drawer does not, so the section never holds itself.
    readonly property bool hostsTraySection: region !== "tray" && !!activeItem && "sectionHost" in activeItem
    // Its drawer section is outlined while a widget that could go in it is
    // dragged on this bar, as the center box is.
    readonly property bool traySectionShown: hostsTraySection && root.traySectionDragActive && root.sameWindow(root.barDragWindow, window)
    // A drop now would land in its drawer section, so the whole tray lights up.
    readonly property bool trayDropInto: traySectionShown && root.barDragRegion === "tray"
    // The part of the section the drawer shows, in the slot's widget area,
    // or null while the drawer hides all of it (the tray's sectionShown).
    readonly property var traySectionGeometry: {
      var shown = hostsTraySection ? activeItem.sectionShown : null
      if (!shown) return null
      return { x: holder.x + shown.x, y: holder.y + shown.y, width: shown.width, height: shown.height }
    }
    // Where the section is now, for a drop: as traySectionGeometry, or for a
    // tray cloned before trays said how much of it shows, the whole section.
    function traySectionNow() {
      if (!hostsTraySection) return null
      if ("sectionShown" in activeItem) return traySectionGeometry
      var area = activeItem.sectionHost
      if (!area) return null
      var point = area.mapToItem(widgetArea, 0, 0)
      return { x: point.x, y: point.y, width: area.width, height: area.height }
    }

    function traySectionContains(x, y) {
      var area = hostsTraySection ? activeItem.sectionHost : null
      if (!area || !area.visible || area.width <= 0 || area.height <= 0) return false
      var point = slot.mapToItem(area, x, y)
      return point.x >= 0 && point.y >= 0 && point.x <= area.width && point.y <= area.height
    }
    readonly property real widgetWidth: host ? host.widgetWidth : 0
    readonly property real widgetHeight: host ? host.widgetHeight : 0
    // Its length along the bar. The dragged widget keeps its place's share
    // of the room: all of it until the room moves away.
    readonly property real alongLength: removalPending ? 0 : dragSource
      ? (root.barDragLengths[root.barDragHome] || 0)
      : (root.vertical ? widgetHeight : widgetWidth)

    // Where the dragged widget lands when it goes back where it was.
    readonly property Item widgetRoom: widgetArea
    // Where the pool puts the widget.
    readonly property Item widgetHolder: holder
    // The section's layout sizes the slot by these, and lines slots up at
    // their start across the bar rather than centering them.
    // Handed to it as preferred sizes, since a layout left to read a size
    // that drops from a fraction of a pixel to nothing keeps the old size,
    // leaving a hole where a widget hid itself.
    implicitWidth: root.vertical ? widgetWidth : alongLength
    implicitHeight: root.vertical ? alongLength : widgetHeight
    Layout.preferredWidth: implicitWidth
    Layout.preferredHeight: implicitHeight
    Layout.alignment: Qt.AlignLeft | Qt.AlignTop
    z: modulePointer.dragging ? 100 : 0

    Component.onCompleted: {
      if (pool) pool.claim(slot)
      root.registerModuleSlot(slot)
    }
    Component.onDestruction: {
      // Later, since a slot goes while its section's model is being changed,
      // which the drag's room feeds.
      if (root.barDragSource === slot) Qt.callLater(root.clearBarDrag)
      if (pool) pool.release(slot)
      root.unregisterModuleSlot(slot)
    }

    HoverHandler {
      id: moduleHover
      blocking: false
      onHoveredChanged: {
        if(!slot.islandSlot) return
        if(hovered) slot.window.hotSlot=slot
        else if(slot.window.hotSlot===slot) slot.window.hotSlot=null
      }
    }
    readonly property bool islandSlot: !!slot.window && root.floatingTop && motion.design===3
    readonly property bool selectedIcon: islandSlot && slot.window.hotSlot===slot
    readonly property real unitX: !islandSlot || !parent ? .5 : Math.max(0,Math.min(1,.5+(parent.x+x+width/2-slot.window.width/(2*slot.window.islandZoom))/Math.max(1,slot.window.islandWidth/slot.window.islandZoom)))
    readonly property real motionDelay: islandSlot ? motion.iconDelay(unitX) : 0
    readonly property real wave: {
      if(!islandSlot || moduleName==="io.github.argo1619.pulse" || (region!=="left" && region!=="right")) return 1
      const t=slot.window.entrance
      if(t===1 || t===0) return t
      return motion.iconPhase(t,unitX,motionDelay)
    }
    opacity: wave
    transform: Translate {
      y: Math.min(7,motion.iconY(slot.wave,slot.unitX))
      x: {
        if(!slot.islandSlot || slot.wave>=1) return 0
        const delta=motion.iconX(slot.wave,slot.unitX)
        const remaining=(delta<0 ? slot.unitX : 1-slot.unitX)*slot.window.islandWidth/slot.window.islandZoom-slot.width/2-5
        // Ease the whole stream near each edge, leaving space between neighbours.
        return delta*(1-Math.exp(-Math.max(0,remaining)/Math.max(1,Math.abs(delta)*1.6)))
      }
    }

    // The widget at its own size. Lifted out by a drag, it folds away with
    // its room.
    Item {
      id: widgetArea

      width: root.vertical ? slot.widgetWidth : slot.alongLength
      height: root.vertical ? slot.alongLength : slot.widgetHeight
      clip: slot.dragSource || slot.removalPending

      RoomOutline { visible: slot.dragSource }
      SlotHover {
        lit: slot.islandSlot && !slot.dragSource && (slot.selectedIcon || (slot.activeItem && slot.panelOpen))
      }

      // The whole tray, lit while a drop would land in its drawer section and
      // dark again the moment the pointer takes the widget out, so in and out
      // of the tray read at a glance. Under the icons, so they stay crisp.
      DropOutline {
        visible: slot.trayDropInto
        length: root.vertical ? parent.height : parent.width
        dropInto: true
        color: Util.alpha(Commons.Color.accent, 0.15)
        x: root.vertical ? Math.round((parent.width - across) / 2) : 0
        y: root.vertical ? 0 : Math.round((parent.height - across) / 2)
      }

      // Folding away under a drag, the slot keeps the widget centred, like
      // the copy in the room it opens (DragSpacer).
      Item {
        id: holder
        anchors.centerIn: parent
        anchors.verticalCenterOffset: lift
        property real lift: motion.design!==3 && motion.cursorFx && moduleHover.hovered && !slot.dragSource && root.floatingTop ? -1 : 0
        Behavior on lift { NumberAnimation { duration: Style.duration(140); easing.type: Easing.OutCubic } }
        width: slot.widgetWidth
        height: slot.widgetHeight
      }

      // The tray section's outline, as the center box's: around what it
      // holds, the room for the dragged widget included, or a line where it
      // holds nothing. Drawn over the tray rather than in its drawer, whose
      // clip would hide an empty section's line. Faint until a drop would
      // land in it; then the whole tray's highlight takes over.
      DropOutline {
        readonly property var section: slot.traySectionGeometry || { x: 0, y: 0, width: 0, height: 0 }

        visible: slot.traySectionShown && !slot.trayDropInto && !!slot.traySectionGeometry
        length: root.vertical ? section.height : section.width
        x: root.vertical ? Math.round((parent.width - across) / 2) : section.x
        y: root.vertical ? section.y : Math.round((parent.height - across) / 2)
        z: 40
      }

      Rectangle {
        id: openPanelIndicator

        readonly property int inset: Style.space(2)

        visible: opacity > 0
        opacity: slot.panelOpen && !slot.dragSource ? 0.9 : 0
        color: Commons.Color.accent
        radius: Math.min(width, height) / 2
        width: root.vertical ? Style.space(2) : slot.panelIndicatorExtent
        height: root.vertical ? slot.panelIndicatorExtent : Style.space(2)
        // The mark sits on the module's inner edge — the one facing the
        // desktop — so it underlines a top bar, overlines a bottom one, and
        // points inward from a left or right one. It reads as pointing at the
        // panel that opens on that side.
        // Snap toward the start of the slot, matching native glyph rendering.
        x: root.vertical
          ? (root.position === "left" ? parent.width - width - inset : inset)
          : Math.floor(slot.panelIndicatorCenter - width / 2)
        y: root.vertical
          ? Math.floor(slot.panelIndicatorCenter - height / 2)
          : (root.position === "top" ? parent.height - height - inset : inset)
        z: 50

        Behavior on opacity {
          NumberAnimation { duration: Style.duration(120); easing.type: Easing.OutCubic }
        }
      }
    }

    // The tray section's widgets, drawn inside the tray's drawer. They are
    // ordinary module slots of their own region, so they open panels, drag
    // and keep settings the way widgets on the bar do.
    // Built through a Component outside ModuleSlot: a module list holds
    // module slots, so one declared in here would make the types a cycle.
    Loader {
      id: traySectionLoader
      readonly property Item host: slot.hostsTraySection ? slot.activeItem.sectionHost : null
      parent: host || slot
      active: !!host
      sourceComponent: traySectionComponent
    }
    Binding { target: traySectionLoader.item; property: "window"; value: slot.window }
    Binding { target: traySectionLoader.item; property: "pool"; value: slot.pool }
    // Its widgets grow from the edge the tray anchors the section by.
    Binding { target: traySectionLoader.item; property: "fixedEdge"; value: slot.hostsTraySection && slot.activeItem.sectionEdge || "center" }

    MouseArea {
      id: modulePointer

      property bool dragging: false
      property bool suppressClick: false
      // This area sits over the slot's widget and takes its press, so the
      // widget never sees itself held; it's told, for its press feedback.
      property var heldTarget: null
      property real pressedX: 0
      property real pressedY: 0
      readonly property bool canReorder: slot.moduleName!=="io.github.argo1619.pulse" && root.shell && typeof root.shell.mutateShellConfig === "function"
      readonly property real dragThreshold: Style.space(4)

      anchors.fill: parent
      acceptedButtons: Qt.LeftButton
      // Sized by the widget, not the slot, which a drag can shrink to nothing
      // under the pointer that holds it.
      enabled: slot.visible && slot.widgetWidth > 0 && slot.widgetHeight > 0
      propagateComposedEvents: true
      // Only the hovered slot needs the hit test; without the guard every
      // slot on every monitor re-ran it on each click target change.
      cursorShape: moduleHover.hovered && root.moduleClickTargetAt(slot, moduleHover.point.position.x, moduleHover.point.position.y) ? Qt.PointingHandCursor : Qt.ArrowCursor
      // Do not assign drag.target here: the section's layout places
      // ModuleSlot, and moving slot.x/slot.y by hand fights it. The ghost
      // follows the pointer instead.

      onPressed: function(mouse) {
        // A press on a widget in the tray's drawer belongs to that widget's
        // own slot, underneath this one, so it drags that widget, not the tray.
        if(slot.islandSlot) slot.window.retainAtClick()
        if (slot.traySectionContains(mouse.x, mouse.y)) {
          mouse.accepted = false
          return
        }
        dragging = false
        suppressClick = false
        pressedX = mouse.x
        pressedY = mouse.y
        hold(root.moduleClickTargetAt(slot, mouse.x, mouse.y), mouse.button)
        root.finishBarSettle()
        root.clearBarDrag()
      }

      function hold(target, button) {
        if (heldTarget && heldTarget !== target && "heldButtons" in heldTarget) heldTarget.heldButtons = Qt.NoButton
        heldTarget = target && "heldButtons" in target ? target : null
        if (heldTarget) heldTarget.heldButtons = button
      }

      onPositionChanged: function(mouse) {
        if (!canReorder || !(mouse.buttons & Qt.LeftButton)) return

        var distance = Math.abs(mouse.x - pressedX) + Math.abs(mouse.y - pressedY)
        if (distance >= dragThreshold) {
          if (!dragging) root.beginBarDrag(slot, pressedX, pressedY)
          dragging = true
          hold(null)
          root.hideTooltip(slot.activeItem)
        }

        // A drag let go of from elsewhere (onLayoutWidgetsChanged) stays let
        // go of until the button comes up.
        if (dragging && root.barDragSource === slot) {
          var scenePoint = slot.mapToItem(null, mouse.x, mouse.y)
          var screenPoint = root.barDragScreenPoint(scenePoint)
          root.barDragSceneX = scenePoint.x
          root.barDragSceneY = scenePoint.y
          root.barDragScreenX = screenPoint.x
          root.barDragScreenY = screenPoint.y

          var drop = root.moduleDropAtScene(scenePoint, slot)
          root.barDragTarget = drop
          root.moveDragRoom(drop)
          root.setBarDragRemoveArmed(!drop && root.moduleRemoveDistance(screenPoint) >= root.barDragRemoveDistance)
        }
      }

      onReleased: function(mouse) {
        var wasDragging = dragging
        hold(null)

        dragging = false

        if (wasDragging) {
          suppressClick = true
          if (root.barDragSource === slot && root.barDragRemoveArmed) root.removeBarDrag(slot)
          else if (root.barDragSource === slot) root.settleBarDrag(slot)
          mouse.accepted = true
        } else {
          root.clearBarDrag()
          mouse.accepted = false
        }
      }

      onCanceled: {
        dragging = false
        suppressClick = false
        hold(null)
        root.clearBarDrag()
      }

      onClicked: function(mouse) {
        if (suppressClick) {
          suppressClick = false
          mouse.accepted = true
          return
        }

        if (!root.pressModuleClickTarget(slot, mouse.button, mouse.x, mouse.y)) mouse.accepted = false
      }
    }
  }

  component CustomCommandModule: WidgetButton {
    id: customRoot

    required property var entry
    // Writable, as on any widget: its host hands it the same values.
    property string moduleName: root.entryId(entry)
    property var settings: root.entrySettings(entry)
    property string outputText: ""
    property string outputTooltip: ""
    property bool outputActive: false

    function setting(name, fallback) {
      var value = settings ? settings[name] : undefined
      return value === undefined || value === null ? fallback : value
    }

    function update(raw) {
      var data = Util.parseModuleJson(raw)
      var klass = data.class || data.alt || ""

      outputText = data.text || String(raw || "").trim()
      outputTooltip = data.tooltip || String(setting("tooltip", ""))
      outputActive = klass === "active" || (Array.isArray(klass) && klass.indexOf("active") !== -1)
    }

    bar: root
    text: outputText || String(setting("text", ""))
    tooltipText: outputTooltip || String(setting("tooltip", ""))
    active: outputActive
    keepSpace: setting("keepSpace", false) === true
    horizontalMargin: Number(setting("horizontalMargin", 7.5))
    verticalPadding: Number(setting("verticalPadding", 6))
    fontSize: Number(setting("fontSize", 12))

    onPressed: function(button) {
      var command = ""
      if (button === Qt.RightButton)
        command = String(setting("onRightClick", ""))
      else if (button === Qt.MiddleButton)
        command = String(setting("onMiddleClick", ""))
      else
        command = String(setting("onClick", ""))

      if (command) root.run(command)
    }

    Process {
      id: customProc
      command: ["bash", "-lc", String(customRoot.setting("exec", ""))]
      stdout: StdioCollector {
        waitForEnd: true
        onStreamFinished: customRoot.update(text)
      }
    }

    Timer {
      interval: Math.max(1, Number(customRoot.setting("interval", 5))) * 1000
      running: String(customRoot.setting("exec", "")) !== ""
      repeat: true
      triggeredOnStart: true
      onTriggered: root.runProcess(customProc)
    }
  }
}
