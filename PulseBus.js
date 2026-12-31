.pragma library
// Keep data inside the shell process. No messages on disk or on a command line.
var bar = null
var link = null
function connectBar(item) {
  bar=item
  if(link) link.panel=item
}
function disconnectBar(item) {
  if(bar!==item) return
  bar=null
  if(link) link.panel=null
}
function connectLink(item) {
  if(link && link!==item) link.panel=null
  link=item
  item.panel=bar
}
function disconnectLink(item) {
  if(link===item) link=null
}
