import QtQuick
import qs.Commons as Commons
import qs.Commons
Item {
  id: tile
  required property var prefs
  required property int ordinal
  required property int count
  required property real reveal
  required property bool hot
  property real cellSpan: width
  readonly property real lightSpan: Math.min(width*1.34,cellSpan*.95/Math.max(.01,scale))
  readonly property real glow: raised ? 0 : heat*(.55+.45*heat)*Math.max(0,(phase-.9)*10)
  property real proximity:0
  property bool down:false
  property bool raised:false
  property bool launching:false
  property string edge:"bottom"
  property real shift:0
  readonly property var opt:prefs.options
  readonly property real amount:[.65,1,1.32][opt.strength]
  readonly property real u:count>1 ? ordinal/(count-1) : .5
  property int motionMode:opt.entry
  readonly property real delay:motionMode===5?.28*Math.abs(2*u-1):motionMode===6?.47*(1-u):motionMode===2 ? .42*Math.abs(2*u-1) : motionMode===3 ? .47*u : 0
  readonly property real t:Style.reduceMotion || motionMode<2 ? 1 : Math.max(0,Math.min(1,(reveal-delay)/(1-delay)))
  readonly property real phase:t*t*(3-2*t)
  property real heat:hot ? 1 : opt.hover>=2 && opt.hover!==3 && opt.hover!==4 ? proximity : 0
  Behavior on heat { NumberAnimation { duration:Style.duration(145*tile.prefs.pace);easing.type:Easing.OutCubic } }
  property real push:down && !raised && opt.click!==0 ? 1 : 0
  Behavior on push { NumberAnimation { duration:Style.duration(tile.down ? 58 : 165);easing.type:Easing.OutCubic } }
  property real kick:0
  onDownChanged: if(down && opt.click===2 && !Style.reduceMotion) tap.restart()
  SequentialAnimation {
    id:tap
    NumberAnimation {target:tile;property:"kick";to:1;duration:110;easing.type:Easing.OutQuad}
    NumberAnimation {target:tile;property:"kick";to:0;duration:205;easing.type:Easing.OutCubic}
  }
  property real launchPhase:0
  SequentialAnimation {
    running:tile.launching && tile.opt.launch!==0 && !Style.reduceMotion && tile.reveal>.01
    loops:Animation.Infinite
    onRunningChanged:if(!running)tile.launchPhase=0
    NumberAnimation {target:tile;property:"launchPhase";from:0;to:1;duration:Style.duration(340*tile.prefs.pace);easing.type:Easing.InOutSine}
    NumberAnimation {target:tile;property:"launchPhase";to:0;duration:Style.duration(340*tile.prefs.pace);easing.type:Easing.InOutSine}
  }
  readonly property bool side:edge==="left" || edge==="right"
  readonly property real direction:edge==="left" || edge==="top" ? 1 : -1
  readonly property real lift:Style.reduceMotion || raised ? 0 : width*amount*((opt.hover===5 ? .23 : opt.hover===1 ? 0.13:opt.hover===2 ? 0.095:0)*heat+.14*kick+(opt.launch===2 ? 0.2*launchPhase:0)-(1-phase)*.28)
  opacity:phase*(opt.launch===1?1-.48*launchPhase:1)
  scale:Style.reduceMotion ? 1 : (raised ? 1.12 : (1-(1-phase)*(motionMode===4 ? 0.65:.28))*(1+heat*amount*[0,.04,.16,.075,.14,.22][opt.hover]-.105*push))
  rotation:!Style.reduceMotion && opt.hover===3 ? 7*heat*amount*(ordinal%2===0?1:-1) : 0
  readonly property real offset: shift+(motionMode===5 && !raised ? (0.5-u)*Math.min(count-1,9)*width*1.35*(1-phase):0)
  Rectangle {
    z:-3;anchors.centerIn:parent
    visible:tile.opt.accent===4 && tile.heat>.005
    width:tile.lightSpan;height:width;radius:width/2
    color:Util.alpha(Commons.Color.accent,.125);opacity:tile.glow
    Rectangle {anchors.centerIn:parent;width:parent.width*.89;height:width;radius:width/2;color:Util.alpha(Commons.Color.accent,.16)}
  }
  transform:Translate {
    x:tile.side?tile.direction*tile.lift:tile.offset
    y:tile.side?tile.offset:tile.direction*tile.lift
  }
  Rectangle {
    rotation:-tile.rotation
    z:-2
    anchors.centerIn:parent
    width:Math.min(parent.width*1.09,tile.lightSpan);height:width
    radius:Math.min(width/2,Style.cornerRadius+2)
    visible:tile.opt.accent===1 || tile.opt.accent===3
    color:Util.alpha(Commons.Color.accent,.14)
    border.width:tile.opt.accent===3?1:0
    border.color:Util.alpha(Commons.Color.accent,.62)
    opacity:tile.glow
  }
  Rectangle {
    visible:tile.opt.accent===2
    readonly property real len:Math.min(tile.lightSpan,tile.width*(.08+.55*tile.heat))
    width:tile.side?2:len;height:tile.side?len:2
    x:(parent.width-width)/2-(tile.side?tile.direction*parent.width*.59:0)
    y:(parent.height-height)/2-(tile.side?0:tile.direction*parent.height*.59)
    radius:2;color:Commons.Color.accent;opacity:tile.glow
  }
}
