import assert from 'node:assert/strict'
import {readFileSync} from 'node:fs'
import vm from 'node:vm'
const {entries,views,edgesFor,wirePath,layoutFor,nodeW,pairings,correspond}=vm.runInNewContext(['classes','graph'].map(f=>readFileSync('dist/'+f+'.js','utf8')).join('\n')+'\n;({entries,views,edgesFor,wirePath,layoutFor,nodeW,pairings,correspond})')
const names=Object.keys(entries)
const links=new Set(),visited=new Set()
for(const [k,d] of Object.entries(entries)){
 assert.ok(d.description&&d.def&&d.example.includes('--')&&d.instances.length&&d.laws.length&&d.url.startsWith('https:'),k)
 assert.ok(d.laws.concat(d.instances).every(t=>t.length===2&&t[1]),k)
 assert.ok(!/undefined|\[object Object\]/.test(JSON.stringify(d)))
 for(const p of d.parents)assert.ok(entries[p],p)
 const parentPaths=(n,stack=[])=>{assert(!stack.includes(n));entries[n].parents.forEach(p=>parentPaths(p,[...stack,n]))}
 parentPaths(k)
}
for(const [a,b] of correspond)assert(entries[a]&&entries[b]);
for(const [index] of views.entries())for(const narrow of [false,true])for(const fine of [false,true]){
 const v=layoutFor(index,narrow)
 const map=fine?v.fine:v.std;
 assert(map[v.start])
 for(const [id,[x,y]] of Object.entries(map)){
  visited.add(id)
  assert(entries[id],id)
  assert(fine||entries[id].pkg!=='semigroupoids')
  for(const [other,[x2,y2]] of Object.entries(map))if(id!==other)
   assert(Math.abs(y2-y)>68||Math.abs(x2-x)>(nodeW(id)+nodeW(other))*.5+3,id+' collides with '+other)
 }
 for(const [a,b,,soft] of edgesFor(index,fine)){
  if(v.custom&&fine&&!soft)continue
  assert(map[a]&&map[b])
  if(!soft){assert(entries[b].parents.includes(a));links.add(a+'→'+b)}
  let path=wirePath(a,b,map,index,fine,narrow)
  let [x,y,x1,y1,x2,y2,x3,y3]=path.match(/-?[0-9.]+/g).map(Number)
  if(path.includes('H')){x3=x1;y3=y2=y1=y;x2=x3}
  let blocked=new Set()
  for(let t=0;t<=1;t+=.01){
    let u=1-t,xx=u**3*x+3*t*u*u*x1+3*t*t*u*x2+t**3*x3,yy=u**3*y+3*t*u*u*y1+3*t*t*u*y2+t**3*y3;
    for(const [name,[cx,cy]] of Object.entries(map))if(name!==a&&name!==b&&Math.abs(xx-cx)<nodeW(name)/2+4&&Math.abs(yy-cy)<36)blocked.add(name)
  }
  if(blocked.size){console.error('Covered edge',v.title,fine,a,b,[...blocked]);process.exitCode=1}
 }
}
assert.equal(visited.size,names.length)
for(const d of Object.values(entries))for(const p of d.parents)assert(links.has(p+'→'+d.id),'unreachable '+p+'→'+d.id)
const c=Object.keys(pairings).length
console.log(names.length-c,'classes,',c,'presentations,',links.size,'distinct declared edges,',views.length*4,'layouts checked')
