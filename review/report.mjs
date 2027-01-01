import assert from 'node:assert/strict'
import { spawnSync } from 'node:child_process'
import { mkdirSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'

export function writeReview(output,{base,head,before,after,verdict,moves}) {
  for (const side of ['base','candidate']) mkdirSync(join(output,side),{recursive:true})
  const lines = ['## Catalogue review','','Comparing `'+base+'` with `'+head+'`.','',verdict,'']
  let patch = ''
  assert.deepEqual(Object.keys(before).sort(),Object.keys(after).sort(),'Missing comparison layer')
  for (const layer of Object.keys(before)) {
    const a=join(output,'base',layer+'.txt'), b=join(output,'candidate',layer+'.txt')
    writeFileSync(a,before[layer])
    writeFileSync(b,after[layer])
    const result = spawnSync('diff',['-U0','--label','base/'+layer,'--label','candidate/'+layer,a,b],
      {encoding:'utf8',maxBuffer:64<<20,env:{...process.env,LC_ALL:'C'}})
    if (result.error) throw result.error
    assert.equal(result.status,Number(before[layer]!==after[layer]),result.stderr || 'Incorrect diff status')
    assert.equal(result.stdout.length===0,before[layer]===after[layer],'Diff lost changes')
    patch += result.stdout
    const added = result.stdout.match(/^\+\[/gm)?.length ?? 0
    const removed = result.stdout.match(/^-\[/gm)?.length ?? 0
    lines.push('- '+layer+' (+'+added+', −'+removed+')')
  }
  writeFileSync(join(output,'catalogue.diff'),patch)
  lines.push('',patch ? 'Inspect the changes in `catalogue.diff` in the **catalogue-review** artifact.'
                      : 'No catalogue facts or exported fields changed.')
  if (moves.length) {
    const changes = moves.map(([oldKey,newKey,quotation])=>({oldKey,newKey,quotation}))
    const listing = changes.map(row=>JSON.stringify(row)).join('\n')+'\n'
    writeFileSync(join(output,'addresses.jsonl'),listing)
    lines.push('','<details><summary>'+moves.length+' re-keyed quotations</summary>','',
      'Each row gives the released key, its content key and the verbatim quotation.','',
      '    '+listing.trimEnd().replaceAll('\n','\n    '),'','</details>')
  }
  const report = lines.join('\n')+'\n'
  writeFileSync(join(output,'review.md'),report)
  return report
}
