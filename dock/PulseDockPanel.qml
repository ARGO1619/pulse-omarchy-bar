import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Ui
Column {
  id:panel
  Commons.Translations { id: strings; directory: Qt.resolvedUrl("../i18n") }
  spacing:Style.space(9)
  PulsePrefs { id:prefs }
  property bool closing:false
  property int section:0
  onSectionChanged:replay()
  readonly property var scenes:[
    {entry:5,exit:5,hover:5,accent:4,glass:2,click:2,launch:2,speed:1,strength:1},
    {entry:3,exit:6,hover:1,accent:2,glass:1,click:1,launch:1,speed:1,strength:2},
    {entry:4,exit:2,hover:3,accent:3,glass:2,click:2,launch:2,speed:0,strength:1},
    {entry:1,exit:1,hover:2,accent:1,glass:0,click:1,launch:1,speed:2,strength:0}]
  property bool demoLaunch:false
  property bool demoPress:false
  Timer { id:launchStop; interval:1200; onTriggered:panel.demoLaunch=false }
  Timer { id:pressStop; interval:155; onTriggered:panel.demoPress=false }
  property real opening:1
  property real cursor:3
  function replay() {
    if(section===3){demo.play(true);return}
    show.stop();closing=true
    if(Style.reduceMotion) { opening=1;return }
    show.restart()
  }
  Component.onCompleted: Qt.callLater(replay)
  SequentialAnimation {
    id:show
    NumberAnimation {target:panel;property:"opening";to:0;duration:prefs.options.entry===0?0:285*prefs.pace;easing.type:Easing.InCubic}
    ScriptAction {script:panel.closing=false}
    PauseAnimation {duration:105}
    NumberAnimation {target:panel;property:"opening";to:1;duration:prefs.options.entry===0?0:425*prefs.pace;easing.type:Easing.OutQuad}
    NumberAnimation {target:panel;property:"cursor";from:0;to:6;duration:1100*prefs.pace;easing.type:Easing.InOutSine}
    NumberAnimation {target:panel;property:"cursor";to:3;duration:580*prefs.pace;easing.type:Easing.InOutSine}
  }
  Rectangle {
    visible:panel.section!==3
    width:parent.width;height:Style.space(74)
    radius:Style.cornerRadius;clip:true
    color:Util.alpha(Commons.Color.popups.text,.055)
    Rectangle {
      anchors.horizontalCenter:parent.horizontalCenter
      width:Math.min(panel.width-12,Style.space(344))*(.15+.85*panel.opening)
      height:Style.space(50);y:Style.space(15)+(1-panel.opening)*parent.height
      radius:Style.cornerRadius;opacity:panel.opening
      color:Util.alpha(Commons.Color.background,[.35,.84,.94][panel.previewPrefs.options.glass])
      border.width:panel.previewPrefs.options.glass===2?1:0
      border.color:Util.alpha(Commons.Color.accent,.38)
    }
    Row {
      anchors.horizontalCenter:parent.horizontalCenter
      y:Style.space(23)+(1-panel.opening)*parent.height
      Repeater {
        model:["󰣇","󰖟","󰍛","󰒓","󰂯","󰋋","󰤨"]
        Item {
          required property string modelData
          required property int index
          width:Math.min(panel.width/7,Style.space(48));height:Style.space(34)
          readonly property real distance:Math.abs(index-(hit.containsMouse?Math.max(0,Math.min(6,(hit.mouseX-hit.width/2)/width+3)):panel.cursor))
          PulseTile {
            anchors.centerIn:parent
            width:Style.space(28);height:width
            cellSpan:parent.width
            prefs:previewPrefs
            ordinal:parent.index;count:7
            motionMode:panel.closing && opt.exit ? opt.exit : opt.entry
            reveal:panel.opening;hot:parent.distance<=.5
            down:(hot && hit.pressed) || (panel.demoPress && parent.index===3)
            launching:panel.demoLaunch && parent.index===3
            proximity:Math.max(0,1-parent.distance/2)
            Text {anchors.centerIn:parent;text:parent.parent.modelData;font.family:Style.font.family;font.pixelSize:Style.space(24);color:Commons.Color.popups.text}
          }
        }
      }
    }
    MouseArea {id:hit;anchors.fill:parent;hoverEnabled:true;onClicked:panel.replay()}
  }
  Rectangle {
    visible:panel.section===3
    width:panel.width;height:Style.space(146);clip:true;radius:Style.cornerRadius
    color:Util.alpha(Commons.Color.popups.text,.055)
    PulsePeek {
      id:demo
      settings:panel.previewPrefs
      anchors.horizontalCenter:parent.horizontalCenter
      y:10;width:172;height:98;radius:10
      color:Commons.Color.popups.background;border.color:Commons.Color.popups.border
      onHidden:if(panel.section===3) replayDelay.restart()
      Timer {id:replayDelay;interval:100;onTriggered:demo.play(false)}
      Text {x:12;y:6;text:"PULSE                       ×";color:Commons.Color.popups.text;font.pixelSize:12}
      Row {
        anchors.centerIn:parent;anchors.verticalCenterOffset:11;spacing:4
        Repeater {
          model:[10,22,34,15,28,47,38,26,12,23,36,55,31,20,10]
          Rectangle {width:5;height:modelData;radius:2;y:(55-height)/2;color:Commons.Color.accent}
        }
      }
    }
    Rectangle {anchors.horizontalCenter:parent.horizontalCenter;y:115;width:25;height:25;radius:7;color:Commons.Color.accent}
    MouseArea {anchors.fill:parent;onClicked:panel.replay()}
  }
  readonly property var previewPrefs:prefs
  Row {
    spacing:Style.space(4)
    Repeater {
      model:[strings.t("dock.00"),strings.t("dock.01"),strings.t("dock.02"),strings.t("dock.03")]
      Button {
        required property int index
        required property string modelData
        horizontalPadding:1;width:(panel.width-3*parent.spacing)/4;text:modelData;selected:panel.section===index
        bordered:true;onClicked:panel.section=index
      }
    }
  }
  Repeater {
    model:panel.section===2 ? [strings.t("dock.04"),strings.t("dock.05"),strings.t("dock.06"),strings.t("dock.07")] : []
    Button {
      required property int index
      required property string modelData
      width:panel.width;text:modelData;bordered:true
      selected:Object.keys(panel.scenes[index]).every(k=>panel.scenes[index][k]===panel.previewPrefs.options[k])
      onClicked:{panel.previewPrefs.save(panel.scenes[index]);panel.replay()}
    }
  }
  Repeater {
    model:[
      [strings.t("dock.08"),"peek",[strings.t("dock.09"),strings.t("dock.10"),strings.t("dock.11"),strings.t("dock.12"),strings.t("dock.13"),strings.t("dock.14")]],
      [strings.t("dock.15"),"peekSpeed",[strings.t("dock.16"),strings.t("dock.17"),strings.t("dock.18")]],
      [strings.t("dock.19"),"peekDelay",[strings.t("dock.20"),strings.t("dock.21"),strings.t("dock.22")]],
      [strings.t("dock.23"),"entry",[strings.t("dock.09"),strings.t("dock.24"),strings.t("dock.25"),strings.t("dock.26"),strings.t("dock.27"),strings.t("dock.28"),strings.t("dock.29")]],
      [strings.t("dock.30"),"exit",[strings.t("dock.31"),strings.t("dock.24"),strings.t("dock.25"),strings.t("dock.26"),strings.t("dock.27"),strings.t("dock.28"),strings.t("dock.29")]],
      [strings.t("dock.32"),"glass",[strings.t("dock.33"),strings.t("dock.34"),strings.t("dock.35")]],
      [strings.t("dock.36"),"hover",[strings.t("dock.09"),strings.t("dock.37"),strings.t("dock.38"),strings.t("dock.39"),strings.t("dock.40"),strings.t("dock.41")]],
      [strings.t("dock.42"),"accent",[strings.t("dock.43"),strings.t("dock.44"),strings.t("dock.45"),strings.t("dock.35"),strings.t("dock.46")]],
      [strings.t("dock.47"),"click",[strings.t("dock.43"),strings.t("dock.48"),strings.t("dock.49")]],
      [strings.t("dock.50"),"launch",[strings.t("dock.43"),strings.t("dock.51"),strings.t("dock.52")]],
      [strings.t("dock.53"),"speed",[strings.t("dock.16"),strings.t("dock.17"),strings.t("dock.18")]],
      [strings.t("dock.54"),"strength",[strings.t("dock.55"),strings.t("dock.17"),strings.t("dock.56")]]
    ]
    Column {
      id:setting
      required property var modelData
      visible:panel.section===(modelData[1].startsWith("peek")?3:["hover","click","launch","accent"].includes(modelData[1])?1:0)
      width:panel.width;spacing:Style.space(3)
      Text {text:setting.modelData[0];font.family:Style.font.family;font.pixelSize:Style.font.body;color:Commons.Color.popups.text;opacity:.76}
      Grid {
        columns:setting.modelData[2].length===6?3:setting.modelData[2].length>5?4:setting.modelData[2].length
        spacing:Style.space(5)
        Repeater {
          model:setting.modelData[2]
          Button {
            required property string modelData
            required property int index
            text:modelData
            width:(panel.width-(parent.columns-1)*Style.space(5))/parent.columns
            height:Style.space(27);horizontalPadding:Style.space(2);verticalPadding:Style.space(1)
            bordered:true;foreground:Commons.Color.popups.text
            selected:prefs.options[setting.modelData[1]]===index
            onClicked:{
              const update={}
              update[setting.modelData[1]]=index
              prefs.save(update)
              if(setting.modelData[1]==="launch") {panel.demoLaunch=true;launchStop.restart()}
              else if(setting.modelData[1]==="click"){panel.demoPress=true;pressStop.restart()}
              else panel.replay()
            }
          }
        }
      }
    }
  }
  Row {
    spacing:Style.space(6)
    Button {text:strings.t("dock.57");width:(panel.width-parent.spacing)/2;onClicked:panel.replay();bordered:true}
    Button {text:strings.t("dock.58");width:(panel.width-parent.spacing)/2;onClicked:{prefs.save(panel.section===3?{peek:3,peekDelay:1,peekSpeed:1}:prefs.defaults);panel.replay()} bordered:true}
  }
  Text {
    width:parent.width;wrapMode:Text.Wrap
    text:prefs.issue || (panel.section===3?strings.t("dock.59"):strings.t("dock.60"))
    opacity:.72;color:Commons.Color.popups.text;font.family:Style.font.family;font.pixelSize:Style.font.body
  }
}
