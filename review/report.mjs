import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdirSync, rmSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

// Compare the next edition on stdin with its parent on disk. The labels
// carry the revision, never an absolute path or a build timestamp.
function unified(layer, path, change, destination) {
  const before = change.before[layer], after = change.after[layer]
  const from = destination ? 'base' : change.parent
  const to = destination ? 'candidate' : change.rev
  const result = spawnSync('diff',['-U0','--label',from+'/'+layer,'--label',to+'/'+layer,path,destination ?? '-'],
    {input:destination ? undefined : after,encoding:'utf8',maxBuffer:64<<20,env:{...process.env,LC_ALL:'C'}})
  if (result.error) throw result.error
  assert.equal(result.status,Number(before!==after),result.stderr || 'Incorrect diff status')
  assert.equal(result.stdout.length===0,before===after,'Diff lost changes')
  return result.stdout
}

export function writeReview(output,range) {
  const {base,head,before,after,steps} = range
  for (const side of ['base','candidate']) mkdirSync(join(output,side),{recursive:true})
  const title = ['## Catalogue review','', 'Comparing `'+base+'` with `'+head+'`.','',
    'The **catalogue-review** artifact contains every commit diff in `review.md`, both readings and the range diff in `catalogue.diff`.','']
  if (range.baseFailure) title.push('Base '+range.baseFailure,'')
  const totals = ['### Range','']
  const patches = steps.map(()=>'')
  let patch = ''
  const layers = new Set([before,...steps.map(s=>s.after)].flatMap(row=>Object.keys(row ?? {})))
  for (const layer of layers) {
    const a=join(output,'base',layer+'.txt'), b=join(output,'candidate',layer+'.txt')
    const tmp=join(output,layer+'.parent')
    // Never bridge a gap. Only adjacent built commits have a diff.
    for (const [i,step] of steps.entries()) {
      if (!step.before || !step.after || step.before[layer]===step.after[layer]) continue
      writeFileSync(tmp,step.before[layer])
      patches[i] += unified(layer,tmp,step)
      rmSync(tmp)
    }
    for (const [path,data] of [[a,before],[b,after]]) {
      if (data) writeFileSync(path,data[layer])
      else rmSync(path,{force:true})
    }
    if (!before || !after) continue
    const text = unified(layer,a,range,b)
    patch += text
    const added = text.match(/^\+\[/gm)?.length ?? 0
    const removed = text.match(/^-\[/gm)?.length ?? 0
    totals.push('- '+layer+' (+'+added+', −'+removed+')')
  }
  writeFileSync(join(output,'catalogue.diff'),patch)
  if (!before || !after) totals.push('The range diff is unavailable.')
  else if (patch) totals.push('', 'Review each changed interpretation against the new passages and judgements or the declared computation change.')
  else totals.push('','The range diff is empty.')

  const commits = steps.map(({rev,verdict},i) => {
    const width = Array.from(patches[i].matchAll(/`+/g)).reduce((n,[ticks])=>Math.max(n,ticks.length+1),3)
    const fence = '`'.repeat(width)
    const diff = !steps[i].before || !steps[i].after ? 'The commit diff is unavailable.' :
      patches[i] ? fence+'diff\n'+patches[i]+fence : 'The commit diff is empty.'
    return '### `'+rev+'` '+verdict+'\n\n'+diff+'\n'
  })
  const report = [...title,...commits,...totals].join('\n')+'\n'
  writeFileSync(join(output,'review.md'),report)
  // Actions limits each step summary to 1 MiB. Keep large patches in the artifact.
  const limit = 1<<20
  if (Buffer.byteLength(report) <= limit) return report
  const index = steps.map(({rev,verdict})=>'- `'+rev+'` '+verdict)
  const brief = [...title,...index,'',...totals].join('\n')+'\n'
  return Buffer.byteLength(brief) <= limit ? brief : [...title,...totals].join('\n')+'\n'
}
