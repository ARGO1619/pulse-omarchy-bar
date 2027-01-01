import QtQuick
import QtQuick.Shapes
import qs.Commons
import qs.Commons as Commons
import qs.Ui
import "Mix.js" as Mix

Panel {
  id: root
  Commons.Translations { id: pulseStrings; directory: Qt.resolvedUrl("i18n") }
  moduleName: "io.github.argo1619.pulse"
  ipcTarget: "io.github.argo1619.pulse"
  property var effects: null
  property var islandScreen: null
  property string openingStats: ""
  property int page: 0
  property int profileTab: 0
  property bool auditioning: false
  readonly property bool inGallery: page===2 && (profileTab===0 || (profileTab===3 && canMix))
  readonly property bool mouseDemo: page===4 && effectTab===4
  readonly property bool inMix: page===2 && profileTab===3
  readonly property bool canMix: !!effects && stereo && !effects.pin
  property int mixMood: 0
  property int mixMask: 7
  property var versions: []
  property int versionIndex: -1
  property int compareIndex: -1
  function clearVersions() {
    versions=[]
    versionIndex=-1
    compareIndex=-1
  }
  function showVersion(i) {
    if(!canMix || i<0 || i>=versions.length) return
    versionIndex=i
    chooseProfile(versions[i])
  }
  function makeMix() {
    if(!canMix || !mixMask) return
    const base=effects.snapshot(effects)
    if(!base) return
    const next=Mix.roll(base,mixMood,mixMask)
    const current=versions[versionIndex]
    let history=current && effects.matches(current) ? versions.slice(0,versionIndex+1) : [base]
    if(history.length>=13) history.splice(1,1)
    history.push(next)
    versions=history
    compareIndex=-1
    showVersion(history.length-1)
  }
  function compareMix() {
    if(versionIndex>0) {
      compareIndex=versionIndex
      showVersion(0)
    } else if(compareIndex>0) {
      showVersion(compareIndex)
      compareIndex=-1
    }
  }
  function meterClick(button) {
    if(button===Qt.RightButton && effects) {
      if(opened && inMix) { close();return }
      page=2
      profileTab=3
      if(!opened) open()
    } else toggle()
  }
  readonly property var cursorNames: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.168"),pulseStrings.t("pulse.297"),pulseStrings.t("pulse.299"),pulseStrings.t("pulse.026"),pulseStrings.t("pulse.125"),pulseStrings.t("pulse.094"),pulseStrings.t("pulse.217"),pulseStrings.t("pulse.114"),pulseStrings.t("pulse.131"),pulseStrings.t("pulse.120"),pulseStrings.t("pulse.121"),pulseStrings.t("pulse.078"),pulseStrings.t("pulse.093"),pulseStrings.t("pulse.181"),pulseStrings.t("pulse.055")]
  function chooseProfile(profile) {
    if(!effects || !profile) return
    if(!inMix) clearVersions()
    confirmSlot=-1
    if(!effects.matches(profile)) {
      effects.applyProfile(profile,auditioning)
      auditioning=true
    }
    if(inGallery) Qt.callLater(demo.replay)
  }
  property real meterLimit: 1000
  property int effectTab: 0
  property int directionTab: 0
  property int lightTab: 0
  readonly property var lightNames: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.027"),pulseStrings.t("pulse.064"),pulseStrings.t("pulse.300"),pulseStrings.t("pulse.100"),pulseStrings.t("pulse.239"),pulseStrings.t("pulse.238"),pulseStrings.t("pulse.249"),pulseStrings.t("pulse.136"),pulseStrings.t("pulse.192"),pulseStrings.t("pulse.140"),pulseStrings.t("pulse.206"),pulseStrings.t("pulse.092"),pulseStrings.t("pulse.029"),pulseStrings.t("pulse.046"),pulseStrings.t("pulse.097"),pulseStrings.t("pulse.188"),pulseStrings.t("pulse.132"),pulseStrings.t("pulse.198"),pulseStrings.t("pulse.272"),pulseStrings.t("pulse.116"),pulseStrings.t("pulse.222"),pulseStrings.t("pulse.099"),pulseStrings.t("pulse.180")]
  property bool slowPreview: false
  readonly property bool custom: !effects || effects.design!==2
  readonly property int mode: effects ? effects.visual : 4
  readonly property bool live: !!effects && effects.loud
  readonly property int gap: Style.space(5)
  readonly property bool compact: !mode || (!live && effects && effects.idle===2)
  readonly property var names: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.052"),pulseStrings.t("pulse.253"),pulseStrings.t("pulse.277"),pulseStrings.t("pulse.283"),pulseStrings.t("pulse.189"),pulseStrings.t("pulse.074"),pulseStrings.t("pulse.120"),pulseStrings.t("pulse.296"),pulseStrings.t("pulse.022"),pulseStrings.t("pulse.132"),pulseStrings.t("pulse.122")]
  property int confirmSlot: -1
  onPageChanged: { clearVersions(); confirmSlot=-1; auditioning=false; viewport.contentY=0 }
  onOpenedChanged: { clearVersions(); confirmSlot=-1; auditioning=false }
  Timer { id: confirmTimer; interval: 3000; onTriggered: root.confirmSlot=-1 }
  readonly property bool stereo: !!effects && effects.design===3 && bar && bar.position==="top"
  readonly property Component partnerView: Component {
    Item {
      Spectrum {
        channel: 1
        visible: !root.compact
        opacity: !root.live && root.effects && root.effects.idle===1 ? .28 : 1
        anchors.centerIn: parent
        width: Math.max(1,parent.width-Style.space(12))
        height: Style.space(16)
      }
      Text { visible: root.compact; anchors.centerIn: parent; text: "󰕧"; color: root.barForeground; font.family: Style.font.family }
      MouseArea {
        id: hit
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: event=>root.meterClick(event.button)
      }
    }
  }
  implicitWidth: stereo && !compact ? Math.min(meterLimit,Style.space([136,190,224][effects.span])) : Style.space(compact ? 27 : ([0.8,1,1.3][effects ? effects.span : 1])*([27,85,85,85,76,58,54,76,76,84,76,86][mode] || 43))
  implicitHeight: bar ? bar.barSize : Style.bar.sizeHorizontal
  Behavior on implicitWidth { enabled: root.meterLimit>=1000; NumberAnimation { duration: Style.duration(180); easing.type: Easing.OutCubic } }
  component Spectrum: Item {
    id: graph
    property int channel: -1
    readonly property bool paired: channel>=0
    transform: Scale { origin.x: graph.width/2; xScale: graph.channel===0 ? -1 : 1 }
    clip: true
    readonly property color ink: root.barForeground
    function band(start,count,rest) {
      if (!root.live) return rest
      let peak=0,sum=0
      for(let j=start;j<start+count;j++) {
        const a=root.effects.bins[j] || 0
        peak=Math.max(peak,a)
        sum+=a
      }
      return Math.min(1,0.5*peak+0.5*sum/count)
    }
    function level(c) {
      return root.live && root.effects.lr ? root.effects.lr[c] : (c===0 ? .63 : .39)
    }
    function peak(c) {
      return root.live && root.effects.peaks ? root.effects.peaks[c] : (c===0 ? .79 : .56)
    }
    readonly property bool marks: !!root.effects && root.effects.markers>0 && root.live
    Repeater {
      model: [4,8,9,11].includes(root.mode) ? (graph.paired || root.mode===11?1:2) : 0
      Item {
        id: meter
        required property int index
        readonly property bool split: !graph.paired && root.mode===9
        readonly property int count: graph.paired ? Math.round(graph.width/5) : root.mode===11 ? 18 : (split ? 9 : 14)
        readonly property real level: graph.paired ? graph.level(graph.channel) : root.mode===11 ? Math.max(graph.level(0),graph.level(1)) : graph.level(index)
        readonly property real peak: graph.paired ? graph.peak(graph.channel) : root.mode===11 ? Math.max(graph.peak(0),graph.peak(1)) : graph.peak(index)
        width: split ? (graph.width-4)/2 : graph.width
        height: graph.paired || split || root.mode===11 ? 10 : 4
        x: split && index ? width+4 : 0
        y: graph.height/2 + (graph.paired || split || root.mode===11 ? -5 : (index===0 ? -5 : 1))
        transform: Scale { origin.x: meter.width/2; xScale: meter.split && meter.index===0 ? -1 : 1 }
        Repeater {
          model: root.mode===8 ? 0 : meter.count
          Rectangle {
            required property int index
            x: index*meter.width/meter.count
            width: meter.width/meter.count-1.25
            radius: .55
            height: root.mode===11 && index%3!==0 ? meter.height*.6 : meter.height
            anchors.verticalCenter: parent.verticalCenter
            color: graph.ink
            opacity: index<Math.round(meter.count*meter.level) || (graph.marks && meter.peak>0.015 && index===Math.min(meter.count-1,Math.floor(meter.count*meter.peak))) ? 1 : .18
            Behavior on opacity { NumberAnimation { duration: 54 } }
          }
        }
        Rectangle {
          visible: root.mode===8
          anchors.fill: parent
          radius: 1
          color: Util.alpha(graph.ink,.17)
          Rectangle {
            height: parent.height
            width: parent.width*meter.level
            radius: 1
            color: graph.ink
            Behavior on width { NumberAnimation { duration: 52 } }
          }
          Rectangle {
            visible: graph.marks && meter.peak>0.015
            width: 1.6
            height: parent.height+2
            y: -1
            x: (parent.width-width)*meter.peak
            color: graph.ink
          }
        }
      }
    }
    Repeater {
      model: root.mode===10 ? 12 : 0
      Item {
        id: tower
        required property int index
        readonly property real value: graph.band(index*2,2,.34+.21*Math.sin(index*1.35))
        x: index*graph.width/12
        width: graph.width/12-1.45
        height: graph.height
        Repeater {
          model: 4
          Rectangle {
            required property int index
            y: (3-index)*tower.height/4+.55
            width: tower.width
            height: tower.height/4-1.1
            radius: .45
            color: graph.ink
            opacity: index<Math.round(tower.value*4) ? 1 : .16
            Behavior on opacity { NumberAnimation { duration: 75 } }
          }
        }
      }
    }
    // A symmetrical envelope, bass in the centre and treble at the ends.
    Repeater {
      model: root.mode===5 ? 13 : 0
      Rectangle {
        required property int index
        readonly property int n: Math.abs(6-index)
        readonly property real level: graph.band(n*3,4,.65*Math.exp(-n*.45))
        width: graph.width/13*.57
        x: (index+.5)*graph.width/13-width/2
        height: Math.max(1.7,graph.height*(.1+.88*level)*(1-n*.082))
        anchors.verticalCenter: parent.verticalCenter
        radius: width/2
        color: graph.ink
        Behavior on height { NumberAnimation { duration: 85; easing.type: Easing.OutQuad } }
      }
    }
    // Three small arcs.
    Item {
      visible: root.mode===6
      anchors.centerIn: parent
      height: parent.height
      width: height*2.35
      Repeater {
        model: root.mode===6 ? 3 : 0
        Shape {
          id: arc
          required property int index
          anchors.fill: parent
          property real level: graph.band(index*8,8,[.8,.42,.6][index])
          Behavior on level { NumberAnimation { duration: 100 } }
          ShapePath {
            strokeWidth: 1.65
            strokeColor: graph.ink
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            PathAngleArc {
              centerX: arc.width*(arc.index+.5)/3; centerY: arc.height/2
              radiusX: arc.height*.32; radiusY: radiusX
              startAngle: 130
              sweepAngle: 60+240*arc.level
            }
          }
        }
      }
    }
    // Time-domain level history. Only the envelope is retained.
    Repeater {
      model: root.mode===7 ? 17 : 0
      Rectangle {
        required property int index
        readonly property real level: root.live && root.effects.trace && root.effects.trace.length
          ? (root.effects.trace[index+root.effects.trace.length-17] || 0)
          : [.06,.15,.4,.7,.39,.2,.08,.28,.84,.59,.22,.11,.24,.52,.32,.11,.06][index]
        x: (index+.5)*graph.width/17-width/2
        width: graph.width/17*.56
        radius: .7
        height: Math.max(2,graph.height*level)
        anchors.verticalCenter: parent.verticalCenter
        color: graph.ink
        Behavior on height { NumberAnimation { duration: 57 } }
      }
    }
    Repeater {
      model: root.mode>0 && root.mode<4 ? 24 : 0
      Rectangle {
        required property int index
        readonly property real u: index/23
        readonly property real energy: root.live ? (root.effects.bins[index] || 0) : 0
        readonly property real rest: 0.06+0.38*Math.pow(Math.sin(u*3.14159),2)*Math.pow(Math.cos(u*9.4+1.6),2)
        readonly property real v: root.live ? energy : rest
        x: (index+0.5)*graph.width/24-width/2
        width: Math.max(1,graph.width/24*0.64)
        radius: width/2
        height: root.mode===3 ? width : Math.max(width,graph.height*v)
        y: root.mode===2 ? graph.height-height : root.mode===3 ? (graph.height-height)*(0.5-0.48*v*(index%2===0?1:-1)) : (graph.height-height)/2
        color: graph.ink
        Behavior on height { NumberAnimation { duration: 48 } }
        Behavior on y { NumberAnimation { duration: 48 } }
      }
    }
  }
  WidgetButton {
    anchors.fill: parent
    bar: root.bar
    text: !root.compact ? "⠀" : "󰕧"
    tooltipText: pulseStrings.t("pulse.017")
    onPressed: button=>root.meterClick(button)
    Spectrum {
      channel: root.stereo ? 0 : -1
      visible: !root.compact
      opacity: !root.live && root.effects && root.effects.idle===1 ? .28 : 1
      Behavior on opacity { NumberAnimation { duration: Style.duration(220) } }
      anchors.centerIn: parent
      width: Math.max(1,root.width-Style.space(12))
      height: Style.space(16)
    }
  }
  component Choices: Column {
    id: row
    required property string title
    required property string option
    required property var labels
    property var values: []
    width: parent.width
    spacing: root.page===1 ? Style.space(3) : root.gap
    Text {
      visible: row.title.length>0
      text: row.title
      color: Commons.Color.popups.text
      opacity: .75
      font.family: Style.font.family
      font.pixelSize: Style.font.body
    }
    Grid {
      columns: row.option==="tab" || row.option==="effectTab" ? row.labels.length : row.labels.length===6 ? 3 : Math.min(4,row.labels.length)
      width: parent.width
      spacing: root.gap
      Repeater {
        model: row.labels
        Button {
          required property string modelData
          required property int index
          width: (row.width-(parent.columns-1)*root.gap)*(row.option==="tab" ? [42,65,66,74,76,45,46][index]/414 : 1/parent.columns)
          height: Style.space(["flare","exitFlare","aura","highlight","order"].includes(row.option) ? 25 : root.page===1 && row.option!=="tab" ? 26 : 30)
          horizontalPadding: Style.space(2)
          verticalPadding: Style.space(2)
          text: modelData
          bordered: true
          readonly property int choice: row.values.length ? row.values[index] : index
          selected: row.option==="mixMood" ? root.mixMood===choice : row.option==="profileTab" ? root.profileTab===choice : row.option==="closing" && root.effects && root.effects.closing===0 ? root.effects.exits[choice]===root.effects.unfold : row.option==="combo" ? false : row.option==="lightTab" ? root.lightTab===choice : row.option==="directionTab" ? root.directionTab===choice : row.option==="effectTab" ? root.effectTab===choice : row.option==="tab" ? root.page===choice : !!root.effects && root.effects[row.option]===choice
          foreground: Commons.Color.popups.text
          onClicked: { if(row.option==="directionTab") { root.directionTab=choice; if(choice===0 && root.effects) root.effects.setOption("closing",0); demo.replay() }
            else if(row.option==="mixMood") root.mixMood=choice
            else if(row.option==="profileTab") {root.confirmSlot=-1;root.profileTab=choice;viewport.contentY=0}
            else if(row.option==="lightTab") {root.lightTab=choice;demo.replay()}
            else if(row.option==="combo" && root.effects) { root.directionTab=0;root.effects.combo(choice);demo.replay() }
            else if(row.option==="effectTab") {root.effectTab=choice;demo.replay()} else if(row.option==="tab") root.page=choice; else if(root.effects) {
            if(row.option.startsWith("live")) {root.effects.setLive(row.option,choice);return}
            if(row.option==="unfold" && root.directionTab===0 && root.effects.closing!==0) root.effects.setOption("closing",0)
            root.effects.setOption(row.option,choice)
            if(root.page===4) demo.replay()
          } }
        }
      }
    }
  }
  PopupCard {
    id: card
    centerOnBar: root.stereo
    anchorItem: root
    owner: root
    bar: root.bar
    open: root.opened
    contentWidth: card.fittedContentWidth(Style.space(416))
    contentHeight: card.fittedContentHeight(stack.implicitHeight)
    Flickable {
      id: viewport
      anchors.fill: parent
      clip: true
      contentWidth: width
      contentHeight: stack.implicitHeight
      interactive: contentHeight>height+1
      boundsBehavior: Flickable.StopAtBounds
      flickableDirection: Flickable.VerticalFlick
      onContentHeightChanged: if(contentY>Math.max(0,contentHeight-height)) contentY=Math.max(0,contentHeight-height)
      Column {
      id: stack
      width: viewport.width
      spacing: Style.space(root.page===1 ? 6 : 9)
      Row {
        width: parent.width
        Text {
          width: parent.width-Style.space(122)
          text: "PULSE OMARCHY BAR"
          fontSizeMode: Text.HorizontalFit
          minimumPixelSize: 10
          font.family: Style.font.family
          font.bold: true
          font.pixelSize: Style.font.subtitle
          color: Commons.Color.popups.text
        }
        Spectrum { width: Style.space(122); height: Style.space(19); visible: root.mode!==0 && root.opened }
      }
      Choices { title: ""; option: "tab"; labels: [pulseStrings.t("pulse.042"),pulseStrings.t("pulse.176"),pulseStrings.t("pulse.185"),pulseStrings.t("pulse.301"),pulseStrings.t("pulse.211"),"Live",pulseStrings.t("dock.tab")]; values: [0,3,1,4,2,5,6] }
      Loader {
        width:parent.width
        visible:active
        active:root.opened && root.page===6
        source:Qt.resolvedUrl("dock/PulseDockPanel.qml")
      }
      Column {
        visible: root.page===5 && !!root.effects
        width: parent.width
        spacing: Style.space(10)
        Choices { title: pulseStrings.t("pulse.144"); option: "liveMusic"; labels: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.204"),pulseStrings.t("pulse.196")] }
        Choices { title: pulseStrings.t("pulse.083"); option: "liveFiles"; labels: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.162")] }
        Choices { title: pulseStrings.t("pulse.279"); option: "liveAlerts"; labels: [pulseStrings.t("pulse.256"),pulseStrings.t("pulse.035")] }
        Choices { title: pulseStrings.t("pulse.268"); option: "liveTimers"; labels: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.047")] }
        Row {
          width: parent.width; spacing: root.gap
          Repeater {
            model: [5,15,25,0]
            Button {
              required property int modelData
              width: (parent.width-3*root.gap)/4; height: Style.space(29)
              text: modelData ? modelData+pulseStrings.t("pulse.002") : pulseStrings.t("pulse.231")
              bordered: true
              onClicked: { root.effects.newTimer(modelData); if(!modelData) root.close() }
            }
          }
        }
        Choices { title: pulseStrings.t("pulse.254"); option: "liveTasks"; labels: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.047")] }
        Choices { title: pulseStrings.t("pulse.089"); option: "liveSystem"; labels: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.047")] }
        Choices { title: pulseStrings.t("pulse.245"); option: "liveCycle"; labels: [pulseStrings.t("pulse.113"),pulseStrings.t("pulse.104")] }
        Row {
          width: parent.width; spacing: root.gap
          Button { width: Style.space(38); height: Style.space(30); text: "‹"; bordered: true; onClicked: root.effects.stepLive(-1) }
          Text {
            width: parent.width-2*root.gap-Style.space(76); height: Style.space(30)
            color: Commons.Color.popups.text; font.family: Style.font.family; font.pixelSize: Style.font.bodySmall
            textFormat: Text.PlainText; verticalAlignment: Text.AlignVCenter; horizontalAlignment: Text.AlignHCenter
            elide: Text.ElideRight
            text: root.effects?.entry ? (root.effects.indexLive+1)+"/"+root.effects.feed.length+"  "+root.effects.headline : pulseStrings.t("pulse.154")
          }
          Button { width: Style.space(38); height: Style.space(30); text: "›"; bordered: true; onClicked: root.effects.stepLive(1) }
        }
        Choices { title: pulseStrings.t("pulse.053"); option: "liveTime"; labels: [pulseStrings.t("pulse.010"),pulseStrings.t("pulse.013"),pulseStrings.t("pulse.016")] }
        Button {
          width: parent.width; height: Style.space(32); bordered: true
          text: pulseStrings.t("pulse.197")
          enabled: root.stereo && root.effects.pin!==1
          onClicked: root.effects.announce("demo")
        }
      }
      Choices { visible: root.page===2; title: ""; option: "profileTab"; labels: [pulseStrings.t("pulse.172"),pulseStrings.t("pulse.137"),pulseStrings.t("pulse.111"),pulseStrings.t("pulse.141")]; values: [0,3,1,2] }
      Column {
        visible: (root.page===4 || root.inGallery) && !!root.effects
        width: parent.width
        spacing: Style.space(8)
        Rectangle {
          id: demo
          width: parent.width
          height: Style.space(root.mouseDemo ? 68 : 103)
          radius: Style.cornerRadius
          clip: true
          color: Util.alpha(Commons.Color.popups.text,.065)
          readonly property var fx: root.effects
          readonly property color ink: Commons.Color.popups.text
          property real progress: 1
          property real pointer: 0
          property bool outgoing: false
          readonly property int kind: !fx ? 3 : outgoing ? fx.exitKind : fx.unfold
          readonly property var pose: fx ? fx.pose(kind,progress) : ({sx:1,sy:1,dx:0,dy:0,alpha:1,turn:0,tilt:0})
          readonly property bool active: visible && root.opened && (root.page===4 || root.inGallery)
          property real time: 1
          readonly property real mainMs: fx ? fx.spanTime(true,fx.unfold) : 0
          readonly property real beamMs: fx && fx.flare ? fx.lightMs(true,fx.unfold) : 0
          readonly property real enterMs: Math.max(mainMs,beamMs)
          readonly property real beamExitMs: fx ? fx.lightMs(false,fx.exitKind) : 0
          property real lightPhase: 1
          readonly property real leaveMs: fx ? fx.spanTime(false,fx.exitKind) : 0
          readonly property real pauseMs: fx ? fx.ms(780)+[125,315,600,1000][fx.linger] : 0
          readonly property real total: Math.max(1,enterMs+pauseMs+leaveMs+160+enterMs)
          function seek() {
            const t=time*total
            outgoing=t>=enterMs+pauseMs && t<enterMs+pauseMs+leaveMs+160
            pointer=Math.min(1,Math.max(0,(t-enterMs)/Math.max(1,pauseMs*.79)))
            const after=t-enterMs-pauseMs
            const entryTime=t<enterMs ? t : t-(total-enterMs)
            if(t<enterMs || after>=leaveMs+160) lightPhase=beamMs ? Math.max(0,Math.min(1,entryTime/beamMs)) : 1
            else lightPhase=outgoing ? Math.max(0,1-after/Math.max(1,beamExitMs)) : 1
            if(t<enterMs) progress=Math.min(1,t/Math.max(1,mainMs))
            else if(t<enterMs+pauseMs) progress=1
            else if(outgoing) progress=Math.max(0,1-(t-enterMs-pauseMs)/Math.max(1,leaveMs))
            else progress=mainMs ? Math.min(1,Math.max(0,entryTime/mainMs)) : 1
          }
          onTimeChanged: seek()
          function replay() {
            if(!active) return
            play.stop()
            tour.stop()
            if(root.mouseDemo) {
              time=.55
              pointer=.5
              if(fx && fx.aura && Style.duration(100)>0 && !previewMouse.containsMouse) tour.restart()
              progress=1
              lightPhase=1
              outgoing=false
              return
            }
            time=root.page===4 && ((root.effectTab===0 && root.directionTab===2) || (root.effectTab===2 && root.lightTab===1)) ? (enterMs+pauseMs*.88)/total : 0
            seek()
            play.from=time
            play.duration=Style.duration(Math.round(total*(1-time)*(root.slowPreview ? 2 : 1)))
            play.start()
          }
          onActiveChanged: {
            if(active) {
              root.directionTab=fx && fx.closing!==0 ? 1 : 0
              Qt.callLater(replay)
            } else { play.stop();tour.stop() }
          }
          // One pass only. The real pointer takes over immediately on hover.
          SequentialAnimation {
            id: tour
            NumberAnimation { target: demo; property: "pointer"; from: .12; to: .88; duration: Style.duration(950); easing.type: Easing.InOutSine }
            NumberAnimation { target: demo; property: "pointer"; to: .5; duration: Style.duration(590); easing.type: Easing.InOutSine }
          }
          readonly property real focusX: previewMouse.containsMouse ? Math.max(0,Math.min(1,(previewMouse.mouseX-mini.x)/mini.width)) : pointer
          NumberAnimation { id: play; target: demo; property: "time"; to: 1; easing.type: Easing.Linear }
          Rectangle {
            id: mini
            anchors.horizontalCenter: parent.horizontalCenter
            width: parent.width*.93
            height: 63
            y: 0
            opacity: demo.pose.alpha
            transform: [
              Scale { origin.x: mini.width/2; xScale: demo.pose.sx; yScale: demo.pose.sy },
              Rotation { origin.x: mini.width/2; axis.x: 1; axis.y: 0; axis.z: 0; angle: demo.pose.turn },
              Translate { y: demo.pose.dy*mini.height }
            ]
            radius: Style.cornerRadius
            color: demo.fx ? demo.fx.base : "transparent"
            border.width: 1
            border.color: Util.alpha(demo.ink,.3)
            clip: true
            Loader {
              id: auraPreview
              anchors.fill: parent
              anchors.margins: 2
              active: !!demo.fx && demo.fx.aura>0
              sourceComponent: demo.fx ? demo.fx.pointerArt : null
              onLoaded: {
                item.engaged=Qt.binding(function(){return demo.active && (root.mouseDemo || previewMouse.containsMouse || (play.running && demo.progress===1))})
                item.px=Qt.binding(function(){return demo.focusX*auraPreview.width})
                item.py=Qt.binding(function(){return previewMouse.containsMouse ? previewMouse.mouseY-mini.y-2 : auraPreview.height*(.5+.24*Math.sin(demo.pointer*7.2))})
              }
            }
            Text {
              id: demoClock
              opacity: demo.fx ? demo.fx.smooth(demo.progress,.31,.67) : 1
              property date now: new Date()
              text: Qt.formatDateTime(now, "ddd dd MMM  HH:mm")
              Timer {
                interval: 1000
                running: demo.active
                repeat: true
                triggeredOnStart: true
                onTriggered: demoClock.now=new Date()
              }
              anchors.horizontalCenter: parent.horizontalCenter
              y: 5
              color: demo.fx ? demo.fx.ink : demo.ink
              font.family: Style.font.family
              font.pixelSize: Style.font.body
            }
            Repeater {
              model: 2
              Spectrum {
                required property int index
                channel: index
                width: mini.width*.23
                height: 15
                x: index ? mini.width-width-15 : 15
                y: 6
                opacity: demo.fx ? demo.fx.smooth(demo.progress,.33,.69) : 1
                visible: root.mode!==0
              }
            }
            Rectangle {
              visible: !!demo.fx && demo.fx.seam!==3
              x: 10; y: 26; height: 1; width: parent.width-20; radius: .5
              color: Util.alpha(demo.ink,.20)
              Rectangle {
                visible: !!demo.fx && demo.fx.seam!==0
                height: 2
                radius: 1
                width: demo.fx && demo.fx.seam===2 ? parent.width*(.1+.65*Math.pow(Math.sin(demo.pointer*9),4)) : 32
                x: (parent.width-width)*(demo.fx && demo.fx.seam===1 ? demo.focusX : .5)
                color: Commons.Color.accent
              }
            }
            Repeater {
              model: 10
              Rectangle {
                id: tile
                required property int index
                readonly property real u: index/9
                readonly property real d: Math.abs(2*u-1)
                readonly property real phase: demo.fx ? demo.fx.iconPhase(demo.progress,u) : 1
                readonly property real glow: demo.fx && demo.fx.highlight!==3 ? Math.max(0,1-Math.abs(demo.focusX-u)*7) : 0
                width: 23; height: 21
                x: 15+u*(mini.width-53)+(demo.fx ? demo.fx.iconX(phase,u)*.64 : 0)
                y: 32+(demo.fx ? demo.fx.iconY(phase,u)*.86 : 0)
                opacity: phase
                radius: Style.cornerRadius
                color: "transparent"
                Loader {
                  anchors.fill: parent
                  active: !!demo.fx && tile.glow>0
                  sourceComponent: demo.fx ? demo.fx.hoverArt : null
                  onLoaded: item.amount=Qt.binding(function(){return tile.glow})
                }
                Text {
                  anchors.centerIn: parent
                  text: ["󰣇","󰖟","󰍛","󰚗","󰒓","󰂯","󰋋","󰤨","󰍬","󰐥"][tile.index]
                  font.family: root.bar ? root.bar.fontFamily : Style.font.family
                  font.pixelSize: Style.space(14)
                  color: demo.fx ? demo.fx.ink : demo.ink
                }
              }
            }
            Loader {
              anchors.fill: parent
              sourceComponent: demo.fx ? demo.fx.lightShow : null
              onLoaded: {
                item.t=Qt.binding(function(){return demo.lightPhase})
                item.outgoing=Qt.binding(function(){return demo.outgoing})
              }
            }
          }
          MouseArea {
            id: previewMouse
            onEntered: tour.stop()
            hoverEnabled: true
            anchors.fill: parent; anchors.bottomMargin: root.mouseDemo ? 0 : 26
            cursorShape: Qt.PointingHandCursor
            onClicked: demo.replay()
          }
          Text {
            visible: !root.mouseDemo
            x: 10; anchors.bottom: parent.bottom; anchors.bottomMargin: 6
            text: play.running ? "Ⅱ" : "▶"; color: demo.ink
            font.pixelSize: 13
            MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor
              onClicked: {
                if(play.running) play.stop()
                else if(demo.time>=.999) demo.replay()
                else { play.from=demo.time; play.duration=Style.duration(Math.round(demo.total*(1-demo.time)*(root.slowPreview?2:1)));play.start() }
              }
            }
          }
          Item {
            visible: !root.mouseDemo
            x: 36; width: parent.width-100; height: 25; anchors.bottom: parent.bottom
            Rectangle { width: parent.width; height: 3; anchors.verticalCenter: parent.verticalCenter; radius: 2; color: Util.alpha(demo.ink,.22) }
            Rectangle { width: parent.width*demo.time; height: 3; anchors.verticalCenter: parent.verticalCenter; radius: 2; color: Commons.Color.accent }
            Rectangle { width: 7; height: 7; radius: 4; x: (parent.width-width)*demo.time; anchors.verticalCenter: parent.verticalCenter; color: demo.ink }
            MouseArea {
              anchors.fill: parent; cursorShape: Qt.PointingHandCursor
              function scrub(x) { play.stop();demo.time=Math.max(0,Math.min(1,x/width)) }
              onPressed: e=>scrub(e.x)
              onPositionChanged: e=>{if(pressed) scrub(e.x)}
            }
          }
          Text {
            anchors.right: parent.right; anchors.rightMargin: 11; anchors.bottom: parent.bottom; anchors.bottomMargin: 5
            visible: !root.mouseDemo
            text: root.slowPreview ? "0,5×" : "1×"
            font.family: Style.font.family; font.pixelSize: 12; color: demo.ink
            MouseArea { anchors.fill: parent; anchors.margins: -5; cursorShape: Qt.PointingHandCursor; onClicked: {root.slowPreview=!root.slowPreview;demo.replay()} }
          }
        }
        Column {
          visible: root.page===4
          width: parent.width
          spacing: Style.space(8)
        Choices { title: ""; option: "effectTab"; labels: [pulseStrings.t("pulse.170"),pulseStrings.t("pulse.112"),pulseStrings.t("pulse.145"),pulseStrings.t("pulse.227"),pulseStrings.t("pulse.271")]; values: [0,1,4,2,3] }
        Choices { visible: root.effectTab===0; title: ""; option: "directionTab"; labels: [pulseStrings.t("pulse.187"),pulseStrings.t("pulse.178"),pulseStrings.t("pulse.085")] }
        Choices { visible: root.effectTab===0; title: ""; option: root.directionTab===2 ? "closing" : "unfold"
          labels: [pulseStrings.t("pulse.108"),pulseStrings.t("pulse.240"),pulseStrings.t("pulse.212"),pulseStrings.t("pulse.232"),pulseStrings.t("pulse.031"),pulseStrings.t("pulse.149"),pulseStrings.t("pulse.264"),pulseStrings.t("pulse.262"),pulseStrings.t("pulse.075"),pulseStrings.t("pulse.207"),pulseStrings.t("pulse.109"),pulseStrings.t("pulse.134"),pulseStrings.t("pulse.221"),pulseStrings.t("pulse.120"),pulseStrings.t("pulse.299"),pulseStrings.t("pulse.266")]
          values: root.directionTab===2 ? [6,1,7,4,8,9,2,10,3,11,12,5,13,14,15,16] : [0,1,2,7,4,5,6,8,9,10,11,3,12,13,14,15] }
        Choices { visible: root.effectTab===0; title: pulseStrings.t("pulse.063"); option: "combo"; labels: [pulseStrings.t("pulse.115"),pulseStrings.t("pulse.052"),pulseStrings.t("pulse.099"),pulseStrings.t("pulse.274")] }
        Choices { visible: root.effectTab===1; title: pulseStrings.t("pulse.200"); option: "order"; labels: [pulseStrings.t("pulse.174"),pulseStrings.t("pulse.173"),pulseStrings.t("pulse.243"),pulseStrings.t("pulse.051"),pulseStrings.t("pulse.256"),pulseStrings.t("pulse.220"),pulseStrings.t("pulse.052"),pulseStrings.t("pulse.199"),pulseStrings.t("pulse.117"),pulseStrings.t("pulse.182"),pulseStrings.t("pulse.095"),pulseStrings.t("pulse.167")] }
        Choices { visible: root.effectTab===1; title: pulseStrings.t("pulse.203"); option: "highlight"; labels: [pulseStrings.t("pulse.086"),pulseStrings.t("pulse.123"),pulseStrings.t("pulse.115"),pulseStrings.t("pulse.058"),pulseStrings.t("pulse.276"),pulseStrings.t("pulse.074"),pulseStrings.t("pulse.233"),pulseStrings.t("pulse.229"),pulseStrings.t("pulse.290"),pulseStrings.t("pulse.028"),pulseStrings.t("pulse.030"),pulseStrings.t("pulse.175"),pulseStrings.t("pulse.168"),pulseStrings.t("pulse.225"),pulseStrings.t("pulse.246"),pulseStrings.t("pulse.263")] }
        Choices { visible: root.effectTab===4; title: pulseStrings.t("pulse.228"); option: "aura"; labels: root.cursorNames }
        Choices { visible: root.effectTab===4 && !!root.effects && !!root.effects.aura; title: pulseStrings.t("pulse.287"); option: "hue"; labels: [pulseStrings.t("pulse.270"),pulseStrings.t("pulse.020"),pulseStrings.t("pulse.216"),pulseStrings.t("pulse.075"),pulseStrings.t("pulse.269"),pulseStrings.t("pulse.143")] }
        Row {
          width: parent.width
          spacing: root.gap*2
          visible: root.effectTab===4 && !!root.effects && !!root.effects.aura
          Choices { width: (parent.width-parent.spacing)/2; title: pulseStrings.t("pulse.215"); option: "extent"; labels: ["S","M","L"] }
          Choices { width: (parent.width-parent.spacing)/2; title: pulseStrings.t("pulse.304"); option: "brightness"; labels: [pulseStrings.t("pulse.139"),pulseStrings.t("pulse.258"),pulseStrings.t("pulse.127")] }
        }
        Choices { visible: root.effectTab===4 && !!root.effects && !!root.effects.aura; title: pulseStrings.t("pulse.066"); option: "inertia"; labels: [pulseStrings.t("pulse.079"),pulseStrings.t("pulse.190"),pulseStrings.t("pulse.223")] }
        Choices { visible: root.effectTab===2; title: ""; option: "lightTab"; labels: [pulseStrings.t("pulse.178"),pulseStrings.t("pulse.085"),pulseStrings.t("pulse.151")] }
        Choices { visible: root.effectTab===2 && root.lightTab===1; title: ""; option: "exitFlare"; labels: [pulseStrings.t("pulse.106")] }
        Choices {
          visible: root.effectTab===2 && root.lightTab!==2
          title: ""
          option: root.lightTab===1 ? "exitFlare" : "flare"
          labels: root.lightNames
          values: root.lightTab===1 ? root.lightNames.map((name,i)=>i+1) : []
        }
        Choices { visible: root.effectTab===2 && root.lightTab===2; title: pulseStrings.t("pulse.068"); option: "lightTempo"; labels: [pulseStrings.t("pulse.036"),pulseStrings.t("pulse.005"),pulseStrings.t("pulse.006"),pulseStrings.t("pulse.008")] }
        Choices { visible: root.effectTab===2 && root.lightTab===2; title: pulseStrings.t("pulse.184"); option: "lightHue"; labels: [pulseStrings.t("pulse.270"),pulseStrings.t("pulse.105"),pulseStrings.t("pulse.216"),pulseStrings.t("pulse.075"),pulseStrings.t("pulse.269"),pulseStrings.t("pulse.143")] }
        Row {
          width: parent.width
          visible: root.effectTab===2 && root.lightTab===2
          spacing: root.gap
          Choices { width: (parent.width-root.gap)*.57; title: pulseStrings.t("pulse.304"); option: "lightPower"; labels: [pulseStrings.t("pulse.076"),pulseStrings.t("pulse.147"),pulseStrings.t("pulse.305")] }
          Choices { width: (parent.width-root.gap)*.43; title: pulseStrings.t("pulse.193"); option: "mirror"; labels: [pulseStrings.t("pulse.213"),pulseStrings.t("pulse.094")] }
        }
        Choices { visible: root.effectTab===2 && root.lightTab===2; title: pulseStrings.t("pulse.214"); option: "seam"; labels: [pulseStrings.t("pulse.261"),pulseStrings.t("pulse.080"),pulseStrings.t("pulse.023"),pulseStrings.t("pulse.058")] }
        Text {
          visible: root.effectTab===3 && root.openingStats.length>0 && root.stereo && !root.effects.pin
          text: root.openingStats
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
        }
        Choices { visible: root.effectTab===3; title: pulseStrings.t("pulse.241"); option: "tempo"; labels: [pulseStrings.t("pulse.033"),pulseStrings.t("pulse.164"),pulseStrings.t("pulse.190")] }
        Choices { visible: root.effectTab===3; title: pulseStrings.t("pulse.236"); option: "force"; labels: [pulseStrings.t("pulse.147"),pulseStrings.t("pulse.164"),pulseStrings.t("pulse.303")] }
        Choices { visible: root.effectTab===3; title: pulseStrings.t("pulse.242"); option: "linger"; labels: [pulseStrings.t("pulse.009"),pulseStrings.t("pulse.012"),pulseStrings.t("pulse.015"),pulseStrings.t("pulse.007")] }
        }
      }
      Choices {
        visible: root.page===0
        title: pulseStrings.t("pulse.044")
        option: "visual"
        labels: [pulseStrings.t("pulse.283"),pulseStrings.t("pulse.296"),pulseStrings.t("pulse.022"),pulseStrings.t("pulse.122"),pulseStrings.t("pulse.132"),pulseStrings.t("pulse.052"),pulseStrings.t("pulse.253"),pulseStrings.t("pulse.277"),pulseStrings.t("pulse.189"),pulseStrings.t("pulse.074"),pulseStrings.t("pulse.120"),pulseStrings.t("pulse.058")]
        values: [4,8,9,11,10,1,2,3,5,6,7,0]
      }
      Choices { visible: root.page===3 && root.mode!==0; title: pulseStrings.t("pulse.292"); option: "gain"; labels: [pulseStrings.t("pulse.156"),pulseStrings.t("pulse.260"),pulseStrings.t("pulse.059")] }
      Choices { visible: root.page===3 && root.mode!==0; title: pulseStrings.t("pulse.252"); option: "decay"; labels: [pulseStrings.t("pulse.034"),pulseStrings.t("pulse.191"),pulseStrings.t("pulse.135")] }
      Choices { visible: root.page===3 && [4,8,9,11].includes(root.mode); title: pulseStrings.t("pulse.281"); option: "markers"; labels: [pulseStrings.t("pulse.058"),pulseStrings.t("pulse.011"),pulseStrings.t("pulse.014"),pulseStrings.t("pulse.007")]; values: [0,2,1,3] }
      Choices { visible: root.page===3 && root.mode!==0; title: pulseStrings.t("pulse.289"); option: "band"; labels: [pulseStrings.t("pulse.054"),pulseStrings.t("pulse.157"),pulseStrings.t("pulse.259"),pulseStrings.t("pulse.060")] }
      Choices { visible: root.page===0 && root.mode!==0; title: pulseStrings.t("pulse.293"); option: "span"; labels: [pulseStrings.t("pulse.282"),pulseStrings.t("pulse.163"),pulseStrings.t("pulse.294")] }
      Choices { visible: root.page===0 && root.mode!==0; title: pulseStrings.t("pulse.037"); option: "idle"; labels: [pulseStrings.t("pulse.208"),pulseStrings.t("pulse.205"),pulseStrings.t("pulse.096")] }
      Choices { visible: root.page===1; title: pulseStrings.t("pulse.043"); option: "design"; labels: [pulseStrings.t("pulse.235"),pulseStrings.t("pulse.288"),"Omarchy",pulseStrings.t("pulse.170")] }
      Choices { visible: root.page===1 && root.effects && root.effects.design===3; title: pulseStrings.t("pulse.171"); option: "pin"; labels: [pulseStrings.t("pulse.019"),pulseStrings.t("pulse.166"),pulseStrings.t("pulse.065")] }
      Row {
        id: sizing
        visible: root.page===1 && root.stereo && !root.effects.pin && !!root.islandScreen
        spacing: root.gap
        width: parent.width
        readonly property int percent: visible ? Math.round(root.effects.zoomFor(root.islandScreen)*100) : 100
        readonly property int cap: visible ? root.effects.zoomLimit(root.islandScreen) : 100
        function apply(p) {
          if(visible && p>=85 && p<=cap)
            root.effects.setZoom(root.islandScreen.name,p)
        }
        Text {
          width: parent.width-Style.space(164)-3*root.gap
          anchors.verticalCenter: parent.verticalCenter
          color: Commons.Color.popups.text
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          elide: Text.ElideRight
          text: pulseStrings.t("pulse.129")+(root.islandScreen ? root.islandScreen.name : "")
        }
        Repeater {
          model: ["−","%","+"]
          Button {
            required property int index
            required property string modelData
            width: Style.space(index===1 ? 76 : 44)
            height: Style.space(29)
            text: index===1 ? sizing.percent+" %" : modelData
            bordered: true
            horizontalPadding: Style.space(2)
            verticalPadding: Style.space(1)
            foreground: Commons.Color.popups.text
            enabled: index===0 ? sizing.percent>85 : index===2 ? sizing.percent<sizing.cap : true
            onClicked: sizing.apply(index===1 ? 100 : sizing.percent+(index===0 ? -5 : 5))
          }
        }
      }
      Choices { visible: root.page===1 && root.custom; title: pulseStrings.t("pulse.158"); option: "frame"; labels: [pulseStrings.t("pulse.024"),pulseStrings.t("pulse.275"),pulseStrings.t("pulse.107")] }
      Choices { visible: root.page===1 && root.custom && root.effects && root.effects.frame!==0; title: pulseStrings.t("pulse.218"); option: "animation"; labels: [pulseStrings.t("pulse.261"),pulseStrings.t("pulse.118"),pulseStrings.t("pulse.023"),pulseStrings.t("pulse.051")]; values: [0,1,3,2] }
      Choices { visible: root.page===1 && root.custom; title: pulseStrings.t("pulse.285"); option: "shade"; labels: [pulseStrings.t("pulse.165"),pulseStrings.t("pulse.278"),pulseStrings.t("pulse.062")] }
      Choices { visible: root.page===1 && root.custom; title: pulseStrings.t("pulse.153"); option: "glass"; labels: root.effects && root.effects.design===3 ? [pulseStrings.t("pulse.018"),"100%","97%","90%"] : [pulseStrings.t("pulse.018"),"100%","88%","72%"] }
      Choices { visible: root.page===1 && root.custom && root.effects && root.effects.frame!==0 && root.effects.beatFx; title: pulseStrings.t("pulse.177"); option: "strength"; labels: [pulseStrings.t("pulse.146"),pulseStrings.t("pulse.165"),pulseStrings.t("pulse.302")] }
      Column {
        visible: root.page===2 && !!root.effects
        width: parent.width
        spacing: Style.space(8)
        component Caption: Text {
          font.family: Style.font.family
          font.pixelSize: Style.font.body
          color: Commons.Color.popups.text
          opacity: .8
          textFormat: Text.PlainText
        }
        component ActionKey: Button {
          height: Style.space(32)
          horizontalPadding: Style.space(2)
          verticalPadding: Style.space(2)
          bordered: true
          foreground: Commons.Color.popups.text
        }
        Repeater {
          model: root.profileTab===0 ? [pulseStrings.t("pulse.299"),pulseStrings.t("pulse.097"),pulseStrings.t("pulse.167"),pulseStrings.t("pulse.224"),pulseStrings.t("pulse.248")] : root.profileTab===1 ? [pulseStrings.t("pulse.265"),pulseStrings.t("pulse.144"),pulseStrings.t("pulse.284")] : []
          ActionKey {
            id: preset
            required property int index
            required property string modelData
            width: parent.width
            height: Style.space(35)
            readonly property int pid: root.profileTab===0 ? index+3 : index
            readonly property var config: root.effects ? root.effects.presets[pid] : null
            selected: !!config && root.effects.matches(config)
            text: modelData
            leftAlign: true
            horizontalPadding: Style.space(12)
            Caption {
              anchors.right: parent.right
              anchors.rightMargin: Style.space(12)
              anchors.verticalCenter: parent.verticalCenter
              text: preset.config ? (preset.pid<3 ? [pulseStrings.t("pulse.295"),pulseStrings.t("pulse.133"),pulseStrings.t("pulse.273")][preset.pid] :
                root.names[preset.config.visual]+"  ·  "+root.lightNames[preset.config.flare]+"  ·  "+root.cursorNames[preset.config.aura]) : ""
              opacity: preset.selected ? 1 : .73
              color: preset.foreground
            }
            onClicked: root.chooseProfile(config)
          }
        }
        Column {
          visible: root.inMix
          width: parent.width
          spacing: Style.space(8)
          Caption {
            visible: !root.canMix
            width: parent.width
            wrapMode: Text.Wrap
            text: pulseStrings.t("pulse.071")
          }
          Column {
            visible: root.canMix
            width: parent.width
            spacing: Style.space(8)
            Choices { option: "mixMood"; title: pulseStrings.t("pulse.286"); labels: [pulseStrings.t("pulse.255"),pulseStrings.t("pulse.219"),pulseStrings.t("pulse.110")] }
            Caption { text: pulseStrings.t("pulse.291") }
            Row {
              width: parent.width
              spacing: root.gap
              Repeater {
                model: [pulseStrings.t("pulse.066"),pulseStrings.t("pulse.227"),pulseStrings.t("pulse.118"),pulseStrings.t("pulse.098")]
                ActionKey {
                  required property int index
                  required property string modelData
                  width: (parent.width-3*root.gap)/4
                  height: Style.space(28)
                  selected: !!(root.mixMask & (1<<index))
                  text: modelData
                  onClicked: root.mixMask=root.mixMask ^ (1<<index)
                }
              }
            }
            Row {
              width: parent.width
              spacing: root.gap
              ActionKey {
                width: Style.space(48)
                text: "←"
                enabled: root.versionIndex>0
                opacity: enabled ? 1 : .4
                onClicked: { root.compareIndex=-1; root.showVersion(root.versionIndex-1) }
              }
              ActionKey {
                width: parent.width-2*root.gap-Style.space(96)
                text: root.mixMask ? (root.versions.length ? pulseStrings.t("pulse.077") : pulseStrings.t("pulse.247")) : pulseStrings.t("pulse.057")
                enabled: root.mixMask!==0
                opacity: enabled ? 1 : .6
                onClicked: root.makeMix()
              }
              ActionKey {
                width: Style.space(48)
                text: "→"
                enabled: root.versionIndex>=0 && root.versionIndex<root.versions.length-1
                opacity: enabled ? 1 : .4
                onClicked: { root.compareIndex=-1; root.showVersion(root.versionIndex+1) }
              }
            }
            Caption {
              width: parent.width
              elide: Text.ElideRight
              text: (root.versionIndex>0 ? "№ "+root.versionIndex+" / "+(root.versions.length-1) : pulseStrings.t("pulse.101"))+"   ·   "+root.lightNames[root.effects ? root.effects.flare : 0]+"   ·   "+root.cursorNames[root.effects ? root.effects.aura : 0]+"   ·   "+root.names[root.mode]
            }
            Row {
              visible: root.versions.length>1
              width: parent.width
              spacing: root.gap
              ActionKey {
                width: (parent.width-root.gap)/2
                text: root.versionIndex===0 && root.compareIndex>0 ? pulseStrings.t("pulse.102")+root.compareIndex : pulseStrings.t("pulse.257")
                enabled: root.versionIndex>0 || root.compareIndex>0
                opacity: enabled ? 1 : .4
                onClicked: root.compareMix()
              }
              ActionKey {
                width: (parent.width-root.gap)/2
                text: pulseStrings.t("pulse.251")
                onClicked: { root.profileTab=2; viewport.contentY=0; root.confirmSlot=-1 }
              }
            }
          }
        }
        Caption { visible: root.profileTab===2; text: pulseStrings.t("pulse.142") }
        Repeater {
          model: 3
          Row {
            id: slotRow
            visible: root.profileTab===2
            required property int index
            readonly property var saved: root.effects && root.effects.profiles ? root.effects.profiles[index] : null
            width: parent.width
            spacing: root.gap
            ActionKey {
              width: parent.width-root.gap-Style.space(114)
              text: (slotRow.index+1)+"  ·  "+(slotRow.saved ? root.names[slotRow.saved.visual]+" / "+[pulseStrings.t("pulse.235"),pulseStrings.t("pulse.288"),"Omarchy",pulseStrings.t("pulse.170")][slotRow.saved.design] : pulseStrings.t("pulse.230"))
              enabled: !!slotRow.saved
              opacity: enabled ? 1 : .5
              onClicked: root.chooseProfile(slotRow.saved)
            }
            ActionKey {
              width: Style.space(114)
              selected: root.confirmSlot===slotRow.index
              text: selected ? pulseStrings.t("pulse.087") : pulseStrings.t("pulse.250")
              onClicked: {
                if(slotRow.saved && !selected) { root.confirmSlot=slotRow.index; confirmTimer.restart(); return }
                root.effects.saveSlot(slotRow.index)
                root.confirmSlot=-1
              }
            }
          }
        }
        ActionKey {
          width: parent.width
          visible: !root.inMix
          text: root.auditioning ? pulseStrings.t("pulse.040") : pulseStrings.t("pulse.041")
          enabled: !!root.effects && !!root.effects.previous
          opacity: enabled ? 1 : .5
          onClicked: { root.clearVersions(); root.confirmSlot=-1; root.effects.applyProfile(root.effects.previous); root.auditioning=false; if(root.inGallery) Qt.callLater(demo.replay) }
        }
      }
      Text { visible: root.page===3 && root.mode===0; text: pulseStrings.t("pulse.050"); color: Commons.Color.popups.text; font.pixelSize: Style.font.body }
      Text {
        width: parent.width
        wrapMode: Text.Wrap
        visible: root.page!==6
        text: !root.effects ? pulseStrings.t("pulse.049") : root.effects.problem ||
          (root.page===5 ? (root.effects.quiet ? pulseStrings.t("pulse.234") : root.stereo && root.effects.pin!==1 ? pulseStrings.t("pulse.124") : pulseStrings.t("pulse.069")) : root.page===4 ? (root.effectTab===4 ? pulseStrings.t("pulse.209") : root.effects.design===3 ? (root.effects.pin ? pulseStrings.t("pulse.070") : root.effectTab===2 && root.lightTab===2 ? pulseStrings.t("pulse.202") : pulseStrings.t("pulse.150")) : pulseStrings.t("pulse.072")) : root.page===2 ? (root.inMix ? pulseStrings.t("pulse.138") : root.inGallery ? pulseStrings.t("pulse.056") : pulseStrings.t("pulse.130")) : root.page===1 ? (root.effects.design===3 ? (root.effects.pin ? pulseStrings.t("pulse.186") : pulseStrings.t("pulse.148")) : root.custom ? pulseStrings.t("pulse.159") : pulseStrings.t("pulse.298")) :
          root.mode===0 ? pulseStrings.t("pulse.045") :
          !root.live ? pulseStrings.t("pulse.155") :
          root.stereo && [4,8,9,11].includes(root.mode) ? pulseStrings.t("pulse.244") : [4,8].includes(root.mode) ? pulseStrings.t("pulse.226") :
          root.mode===9 ? pulseStrings.t("pulse.119") :
          root.mode===11 ? pulseStrings.t("pulse.128") : pulseStrings.t("pulse.237"))
        opacity: .72
        font.family: Style.font.family
        font.pixelSize: Style.font.body
        color: Commons.Color.popups.text
      }
      }
    }
  }
}
