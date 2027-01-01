import QtQuick
import Quickshell
import Quickshell.Io
Item {
  id: prefs
  visible: false
  readonly property var defaults: ({peek:3,peekSpeed:1,peekDelay:1,exit:0, glass:1, entry:5, hover:2, accent:1, speed:1, strength:1, click:1, launch:2})
  readonly property var limits: ({peek:5,peekSpeed:2,peekDelay:2,exit:6, glass:2, entry:6, hover:5, accent:4, speed:2, strength:2, click:2, launch:2})
  property var options: defaults
  readonly property real pace: [0.72,1,1.42][options.speed]
  property string issue: ""
  function apply(obj) {
    let v={}
    for (let k of Object.keys(defaults)) v[k]=Number.isInteger(obj[k]) && obj[k]>=0 && obj[k]<=limits[k] ? obj[k] : defaults[k]
    if(JSON.stringify(v)!==JSON.stringify(options)) options=v
  }
  function save(changes) {
    apply(Object.assign({},options,changes))
    file.setText(JSON.stringify(options)+"\n")
  }
  FileView {
    id:file
    path: Quickshell.env("HOME")+"/.config/omarchy/pulse-dock.json"
    watchChanges:true
    atomicWrites:true
    preload:true
    printErrors:false
    onFileChanged:reload()
    onLoaded: {
      try { prefs.apply(JSON.parse(text()));prefs.issue="" } catch(err) { prefs.issue="Не удалось прочитать настройки дока" }
    }
    onSaveFailed: prefs.issue="Не удалось сохранить настройки дока"
  }
}
