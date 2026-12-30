.pragma library
// CAVA raw ASCII frame grammar (assets/cava-rory.conf): exactly `bands` integer fields 0..1000
// separated by ';', with one optional trailing ';' (CAVA writes a delimiter after every bar).
// Anything else (empty fields, signs, decimals, out of range, wrong length, partial frames) is
// rejected as a whole so a malformed line can never publish a wrong band.
const FIELD=/^[0-9]{1,4}$/
function parse(line,bands){
 let text=String(line).trim()
 if(text.endsWith(";"))text=text.slice(0,-1)
 if(!text)return null
 const parts=text.split(";")
 if(parts.length!==bands)return null
 const values=new Array(bands)
 for(let i=0;i<bands;i++){
  const part=parts[i]
  if(!FIELD.test(part))return null
  const value=Number(part)
  if(value>1000)return null
  values[i]=value
 }
 return values
}
// Level 0..1 for display bar `index` of `count`. Upsampling interpolates between neighbouring
// bands (unchanged behaviour). Downsampling takes the maximum of the bands each bar covers, so a
// narrow peak between two sampled positions is no longer lost.
function sample(values,index,count){
 const n=values ? values.length : 0
 if(n===0)return 0
 let value
 if(n===1)value=Number(values[0])
 else if(count>=n){
  const position=index*(n-1)/Math.max(1,count-1),lo=Math.floor(position),hi=Math.min(n-1,lo+1),fraction=position-lo
  value=Number(values[lo])*(1-fraction)+Number(values[hi])*fraction
 }else{
  const lo=Math.floor(index*n/count),hi=Math.max(lo+1,Math.ceil((index+1)*n/count-1e-9))
  value=0
  for(let i=lo;i<hi && i<n;i++)value=Math.max(value,Number(values[i]))
 }
 return Math.max(0,Math.min(1,value/1000))
}
