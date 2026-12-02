.pragma library

const limits={
    count:[0,20],fall:[800,4500],wind:[0,2],shake:[0,2],size:[.55,1.25],opacity:[.2,1],
    leftX:[-40,80],leftY:[0,30],rightX:[-80,40],rightY:[0,30],
    flowers:[.2,1],petalSize:[.5,2],direction:[-1,1],spin:[0,2],flutter:[0,2],
    growMs:[200,1200],stagger:[0,3],intensity:[.3,1.6]
}
// New keys default to the original behavior, so older saved settings look the same.
function defaults() {
    return {enabled:true,animation:true,count:8,fall:2000,wind:1,shake:1,size:1,opacity:.92,
        leftX:0,leftY:0,rightX:0,rightY:0,
        flowers:1,petalSize:1,direction:0,spin:1,flutter:1,growMs:470,stagger:1,intensity:1}
}
function read(raw) {
    const value=typeof raw==="string" ? JSON.parse(raw) : raw
    const result=defaults()
    if(!value || typeof value!=="object" || Array.isArray(value))throw new Error("Ajustes Sakura inválidos")
    for(const key of Object.keys(result)){
        if(value[key]===undefined)continue
        if(typeof value[key]!==typeof result[key])throw new Error("Ajuste Sakura inválido: "+key)
        const range=limits[key]
        if(range && (!Number.isFinite(value[key]) || value[key]<range[0] || value[key]>range[1]))
            throw new Error("Ajuste Sakura fuera de rango: "+key)
        result[key]=key==="count" || key==="fall" || key==="growMs" ? Math.round(value[key]) : value[key]
    }
    return result
}
// Whether the blossom at index stays visible for a density between .2 and 1.
// Removed blossoms are spread evenly along the branch.
function keepsFlower(index,density) {
    return density>=1 || Math.floor((index+1)*density)>Math.floor(index*density)
}
function particles(origins,settings) {
    if(!origins.length)return []
    const direction=settings.direction ?? 0, petal=settings.petalSize ?? 1
    const spin=settings.spin ?? 1, stagger=settings.stagger ?? 1
    const low=Math.min(1500,settings.fall), high=Math.max(2500,settings.fall)
    return Array.from({length:settings.count},(_,i)=>{
        const origin=origins[i%origins.length], variation=(i*7%19)/18
        const side=origin.side*(1-Math.abs(direction))+direction
        return {x:origin.x,y:origin.y,delay:Math.round((i*20+variation*64)*stagger),
            life:Math.max(low,Math.min(high,settings.fall+Math.round((variation-.5)*290))),
            drift:(side*(17+variation*21)+(i%4-1.5)*7)*settings.wind,
            drop:98+variation*52,rotation:(i%2 ? -1 : 1)*(19+variation*39)*spin,size:(5+variation*7)*petal,phase:i*.71,
            flutter:settings.flutter ?? 1}
    })
}
