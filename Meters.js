// CAVA stereo has 24 logarithmic bands per channel, bass at the centre.
function sample(s,parts,now) {
  if(parts.length<48) return
  const bins=[],lr=[0,0],peaks=[0,0],hold=[0,0]
  const gain=[0.0065,0.0105,0.015][s.gain]
  const release=[0.38,0.205,0.108][s.decay]
  let high=0, power=0, low=0, flux=0
  // Onsets in the lowest CAVA bands, independent of the display filter/gain.
  const current=[], previous=s.lowBands||[]
  for(let i=0;i<5;i++){
    const v=Math.max(0,Math.min(1,Math.max(Number(parts[23-i])||0,Number(parts[24+i])||0)/100))
    current.push(v)
    low+=v/5
    flux+=Math.max(0,v-(previous[i]||0))/5
  }
  // Stretch the selected CAVA band across the full display. The rim still follows bass.
  const band=s.band||0, start=[0,0,6,16][band], count=[24,6,10,8][band]
  for(let i=0;i<24;i++){
    const j=start+Math.floor(i*count/24)
    const l=Math.max(0,Math.min(1,(Number(parts[23-j])||0)*gain))
    const r=Math.max(0,Math.min(1,(Number(parts[24+j])||0)*gain))
    lr[0]+=l*l
    lr[1]+=r*r
    const a=Math.max(l,r)
    high=Math.max(high,a)
    const old=s.bins[i]||0
    const level=old+(a-old)*(a>old?0.68:release)
    bins.push(level)
    power+=level*level
  }
  if(high<0.008 && low<0.008 && !s.loud && !s.bass) return
  for(let c=0;c<2;c++){
    const target=Math.min(1,1.42*Math.sqrt(lr[c]/24))
    const prev=s.lr[c]||0
    lr[c]=prev+(target-prev)*(target>prev?0.78:release)
    hold[c]=s.hold[c]||0
    peaks[c]=s.peaks[c]||0
    if(lr[c]>=peaks[c]) { peaks[c]=lr[c]; hold[c]=now+([0,480,200,1000][s.markers]??480) }
    else if(now>hold[c]) peaks[c]=Math.max(lr[c],peaks[c]-0.037)
  }
  s.lr=lr; s.hold=hold; s.peaks=peaks
  if(s.visual===7 && (++s.beatTick%2)===0)
    s.trace=s.trace.slice(-16).concat([Math.min(1,Math.sqrt(power/24)*1.5)])
  const noise=s.fluxFloor||0
  if(low>.043 && flux>Math.max(.019,noise*1.65) && low>s.floorBass*1.025+.009 && now-s.lastHit>225) {
    s.lastHit=now
    s.hit=Math.min(1,.44+flux*2.35+Math.max(0,low-s.floorBass)*.82)
  }
  s.lowBands=current
  s.fluxFloor=noise*.91+flux*.09
  s.floorBass+=.105*(low-s.floorBass)
  s.lastBass=low
  const age=now-s.lastHit
  s.bass=s.hit*Math.max(0,1-age/390)**1.55
  s.bins=bins
  s.loud=high>0.008 || Math.max(...bins)>0.015 || Math.max(...peaks)>0.01
  if(!s.loud && !s.bass && low<0.008) clear(s)
}
function clear(s) {
  s.bins=[];s.trace=[];s.lr=[0,0];s.peaks=[0,0];s.hold=[0,0]
  s.lowBands=[];s.fluxFloor=0;s.bass=0;s.floorBass=0;s.lastBass=0;s.lastHit=0;s.hit=0;s.loud=false
}
