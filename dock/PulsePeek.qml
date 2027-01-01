import QtQuick
import qs.Commons
Rectangle {
  id: card
  required property var settings
  property string edge:"bottom"
  property real progress:0
  readonly property int mode:settings.options.peek
  readonly property bool side:edge==="left" || edge==="right"
  readonly property real sign:edge==="bottom" || edge==="right" ? 1 : -1
  readonly property real rest:1-progress
  readonly property real travel:sign*rest*[0,.26,.08,.19,.42,.12][mode]
  signal hidden()
  function play(out) {
    motion.stop()
    motion.to=out ? 0 : 1
    if(!mode || Style.reduceMotion || progress===motion.to) {
      progress=motion.to
      if(out) hidden()
      return
    }
    motion.start()
  }
  NumberAnimation {
    id:motion;target:card;property:"progress"
    duration:Style.duration((to===0?155:card.mode===3?390:265)*[.72,1,1.42][card.settings.options.peekSpeed])
    easing.type:to===0?Easing.InQuad:card.mode===3?Easing.OutBack:Easing.OutCubic
    easing.overshoot:1.04
    onFinished:if(to===0) card.hidden()
  }
  opacity:Math.max(0,Math.min(1,progress*1.6))
  transform:[
    Scale {
      origin.x:card.side ? (card.sign>0?card.width:0) : card.width/2
      origin.y:card.side ? card.height/2 : (card.sign>0?card.height:0)
      xScale:1-card.rest*(card.mode===2?(card.side?.85:.06):[0,.62,0,.39,0,.06][card.mode])
      yScale:1-card.rest*(card.mode===2?(card.side?.06:.85):[0,.56,0,.39,0,.06][card.mode])
    },
    Rotation {
      origin.x:card.width/2;origin.y:card.height/2
      axis.x:card.side?0:1;axis.y:card.side?1:0;axis.z:0
      angle:card.mode===5?card.sign*card.rest*62:0
    },
    Translate { x:card.side?card.travel*card.width:0;y:card.side?0:card.travel*card.height }
  ]
}
