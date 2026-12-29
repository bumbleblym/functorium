import findings from '../dist/frontier.json' with { type: 'json' }
import assert from 'node:assert/strict'
import { catalogue } from '../dist/data.js'
import { carriers, expected } from './slot-matrix.mjs'

const {slots}=catalogue.atlas.parallel
const trials=Object.values(slots).flatMap(s=>s.trials)
const key=t=>t.methods.join(' & ')+' / '+t.law.lawOwner.set+' / '+t.law.lawName
const carrier=t=>t.domain.carrier
const code={count:'C',shape:'S',positions:'P',exception:'!',Bounded:'+',Prefix:'~'}

function audit(tests) {
  const actual=Map.groupBy(tests,key)
  assert.deepEqual([...actual.keys()].sort(),Object.keys(expected))
  assert.deepEqual([...new Set(tests.map(carrier))].sort(),carriers)
  for(const [id,group] of actual){
    const byHead=new Map(group.map(t=>[carrier(t),t]))
    assert.equal(byHead.size,group.length,id)
    carriers.forEach((name,i)=>{
      const t=byHead.get(name)
      if(t)assert(t.cases>0 && !!t.failure===!!t.difference,id+' at '+name)
      assert.equal(t?code[t.difference??t.scope]:'-',expected[id][i],id+' at '+name)
    })
  }
}
audit(trials)
const is=(m,l,n)=>t=>t.methods.join(' ')===[m,n].filter(Boolean).join(' ')&&t.law.lawName===l
const unit=is('MonadZip.mzip','Unit preservation','Applicative.pure')
assert.equal(trials.filter(unit).length,catalogue.concepts.MonadZip.instances.length)
assert(trials.filter(unit).every(t=>!t.failure))
for(const m of ['Zip.zip','MonadZip.mzip']){
  const result=(c,l,n)=>trials.find(t=>carrier(t)===c&&is(m,l,n)(t))
  for(const [c,zippy] of [['[]',false],['Tree',false],['NonEmpty',false],['Maybe',true],['Identity',true],
     ...(m==='Zip.zip'?[['(->) Bool',true]]:[])]){
    assert.equal(!result(c,'Join preserves pairing').failure,zippy,c)
    assert.equal(!result(c,'Agreement of compatible pairings','Applicative.<*>').failure,zippy,c)
  }
}
const map=trials.filter(t=>carrier(t)==='Map Bool')
assert.equal(map.find(is('Zip.zip','Join preserves pairing')).failure,null)
assert.equal(map.find(is('Zip.zip','Agreement of compatible pairings','Apply.<.>')).failure,null)
assert(!map.some(t=>t.methods.includes('Applicative.pure')))
const cartesian=trials.find(t=>carrier(t)==='[]'&&is('Apply.<.>','Diagonal')(t))
assert.throws(()=>audit(trials.map(t=>carrier(t)==='[]'&&is('MonadZip.mzip','Diagonal')(t)?
  {...cartesian,methods:t.methods}:t)),/MonadZip.mzip .*Diagonal at \[\]/)
assert.throws(()=>audit(trials.filter(t=>t.law.lawName!=='Invariant choice')))
assert.throws(()=>audit(trials.filter(t=>t.law.lawName!=='Invariant zero')))
console.log(trials.length+' slot verdicts over '+carriers.length+' carriers')
const cofree=trials.find(t=>carrier(t)==='Cofree Maybe' && is('Key.Zip.zip','Unit preservation','Applicative.pure')(t))
assert.equal(cofree.difference,'exception')
assert.match(cofree.failure,/zipWith: Nothing/)
for(const m of ['Zip.zip','MonadZip.mzip'])assert.equal(trials.find(t=>carrier(t)==='[]'&&is(m,'Right unit','Applicative.pure')(t)).difference,'count')
for(const n of ['Applicative.pure','Repeat.repeat'])assert.equal(trials.find(t=>carrier(t)==='ZipList'&&is('Zip.zip','Unit preservation',n)(t)).scope,'Prefix')

const choice=is('Alt.<!>','Agreement with Alternative','Alternative.<|>')
assert.throws(()=>audit(trials.filter(t=>!choice(t))))
assert(trials.some(t=>choice(t)&&carrier(t)==='[]'&&!t.failure))
for (const test of [choice,is('Alt.<!>','Right unit','Alternative.empty'),
  is('Alt.<!>','Right unit','Plus.zero'),is('Plus.zero','Agreement with Alternative','Alternative.empty')]) {
  const io=trials.find(t=>carrier(t)==='IO'&&test(t))
  assert.equal(io.difference,'exception')
  assert.match(io.failure,/ErrorCall|IOException/)
}
for(const k of ['cofree-cartesian','cofree-zip-identity'])
  assert(findings.experiments[k].counterexample,k)
