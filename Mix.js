// Each tuple is a designed pairing. Indices match the stable Pulse options.
// Display layout, audio analysis and screen scaling are never shuffled.
var sets = [
  {
    motion: [[14,10,6,2,0],[0,0,0,1,0],[9,0,3,2,0],[12,6,7,2,0],[5,0,1,1,0]],
    light: [[23,21,0,0],[20,0,2,0],[6,24,3,0],[13,10,0,0],[1,24,0,0]],
    hover: [[1,12,1,1],[15,7,2,2],[4,14,1,1],[7,13,2,1],[9,0,1,2],[12,4,0,1]],
    meter: [4,8,9,11]
  },
  {
    motion: [[2,0,9,1,1],[6,16,8,1,1],[7,6,6,1,1],[13,7,10,1,1],[11,1,2,0,1]],
    light: [[15,4,0,1],[3,16,1,1],[7,22,0,1],[9,15,2,1],[21,8,0,1]],
    hover: [[10,10,1,0],[3,8,1,1],[8,5,0,1],[2,1,1,0],[14,9,1,1]],
    meter: [4,5,2,10,11]
  },
  {
    motion: [[12,4,5,1,1],[8,10,0,2,1],[4,12,8,1,1],[15,6,11,2,1],[10,0,7,1,1],[1,14,6,2,1]],
    light: [[8,23,2,1],[2,21,0,1],[12,8,0,1],[19,7,3,0],[11,2,2,0],[22,24,0,1]],
    hover: [[11,11,2,2],[6,2,1,1],[5,15,1,1],[13,13,2,2],[3,6,2,1],[2,8,1,1]],
    meter: [1,3,6,7,9]
  }
]
function roll(current, mood, mask, rng) {
  const pools=sets[mood]
  const next=Object.assign({},current)
  const random=rng || Math.random
  function select(pool,keys) {
    const choices=pool.filter(row=>row[0]!==current[keys[0]])
    const row=choices[Math.floor(random()*choices.length)]
    for(let i=0;i<keys.length;i++) next[keys[i]]=row[i]
  }
  if(mask&1) select(pools.motion,["unfold","closing","order","tempo","force"])
  if(mask&2) select(pools.light,["flare","exitFlare","lightTempo","lightPower"])
  if(mask&4) select(pools.hover,["aura","highlight","extent","inertia"])
  if(mask&8) select(pools.meter.map(x=>[x]),["visual"])
  return next
}
