// Real subprocess boundaries with tiny programs in place of browsers.
import assert from 'node:assert/strict'
import { copyFileSync, mkdirSync, mkdtempDisposableSync, readFileSync, writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { tmpdir } from 'node:os'
import { spawnSync } from 'node:child_process'
import { execute, groups, job, matrix, playwright, runMatrix, schedule, workerCount } from './browsers.mjs'
import { behaviours, plan, run } from './focus.mjs'
import engines from './engines.json' with {type:'json'}

const labels = tasks => tasks.map(t => t.engine+'/'+t.name)
const full = matrix()
const planned = labels(full)
assert.equal(full[0].args[0],'test/mobile.mjs')
assert.deepEqual(planned.filter(name => name.endsWith('/motion')).sort(),
  playwright.map(engine => engine+'/motion').sort())
assert.deepEqual(planned.filter(name => name.endsWith('/load')).sort(),
  Object.keys(engines).map(engine => engine+'/load').sort())
assert.deepEqual(planned.filter((_,i) => !full[i].budget).sort(),
  [...playwright.flatMap(e => groups.map(g => e+'/'+g)), 'chrome/native'].sort())
assert.throws(() => workerCount(0),/positive/)
assert.throws(() => job('chrome','motion'),/Unknown/)
assert.throws(() => plan(['missing']),/Select/)
assert.throws(() => plan([],['missing']),/Unknown/)

// Every phase is independent. A failed cold motion or load must still
// leave evidence for all groups, including the last uneven worker batch.
const seen = [], active = new Set()
let overlap = false
const defects = new Set(['webkit/motion','chromium/load','firefox/sheets','chrome/native'])
await assert.rejects(schedule(full,3,async task => {
  const name = task.engine+'/'+task.name
  if (active.size && (task.budget || [...active].some(t => t.budget || t.engine !== task.engine))) overlap = true
  active.add(task)
  seen.push(name)
  await new Promise(resolve => setImmediate(resolve))
  active.delete(task)
  if (defects.has(name)) throw Error('injected failure')
}),error => {
  assert.deepEqual(error.errors.map(e => e.message.split(' ')[0]).sort(),[...defects].sort())
  return true
})
assert.equal(overlap,false)
assert.deepEqual(seen,planned)

// Sheet and startup regressions escaped earlier, narrower focused runs.
const selected = (...changes) => labels(plan(changes))
const reachable = Object.keys(behaviours).flatMap(key => {
  const tasks = plan([key])
  assert.equal(tasks.length,new Set(labels(tasks)).size)
  assert(labels(tasks).includes('chromium/counts'))
  return tasks.filter(t => !t.budget && t.engine==='chromium').map(t => t.name)
})
assert.deepEqual(new Set(reachable),new Set(groups))
assert.deepEqual(selected('text'),['counts','coordinates','sheets','typography','layout'].map(g => 'chromium/'+g))
const startup = selected('startup')
assert.deepEqual(startup,['webkit/load','chromium/load','chrome/load','chrome/native',
  'chromium/counts','chromium/appearance','chromium/catalogue'])
assert.deepEqual(selected('assets'),['webkit/load','chromium/load','chrome/load','chromium/counts','chromium/appearance'])
const cold = labels(plan(['motion','assets'],[],'webkit'))
assert.equal(cold[0],'webkit/motion')
assert.equal(cold.filter(t => t === 'webkit/load').length,1)
const combined = labels(plan(['startup','assets','text','motion'],['sheets','formula']))
assert.equal(combined[0],'chromium/motion')
assert.equal(combined.length,new Set(combined).size)
assert.deepEqual(new Set(combined),new Set([...startup,...selected('text'),...selected('motion'),'chromium/formula']))
assert.deepEqual(labels(plan([],['branches'])),['chromium/counts','chromium/branches'])

function stub(name, script) {
  return {engine:'fixture',name,marker:'Harness finished fixture '+name,args:['-e',script]}
}
function report(name, tail='') {
  return stub(name,'console.log("Harness finished fixture '+name+'");'+tail)
}

using tmp = mkdtempDisposableSync(join(tmpdir(),'browser-controls-'))
const root = tmp.path
const log = [], info = console.log, warn = console.error
const emit = (...args) => log.push(args.join(' '))
try {
  console.log = console.error = emit
  const warning = report('sample','console.error("Timing diagnostic: cold load")')
  await run([warning],1)
  await assert.rejects(run([stub('broken','process.exit(7)'),warning],1),error =>
    error.errors.length === 1 && error.errors[0].message.includes('exit=7'))
  assert.equal(log.filter(line => line.includes('Timing diagnostics\n') && line.includes('cold load')).length,2)

  const tasks = [
    {...stub('motion','process.exit(9)'),budget:true},
    stub('broken','process.exit(7)'),
    stub('killed','process.kill(process.pid,"SIGTERM")'),
    report('post','process.exitCode=1'),
    stub('incomplete','console.log("Passed fixture/example")'),
    stub('wrong','console.log("Harness finished fixture another")'),
    report('duplicate','console.log("Harness finished fixture duplicate")'),
    report('last'),
  ]
  assert.equal(await runMatrix(root,tasks,3),1)
  const record = JSON.parse(readFileSync(join(root,'matrix.json')))
  assert.equal(record.status,1)
  assert.equal(record.errors.length,tasks.length-1)
  const rows = record.engines.fixture.checks
  assert.deepEqual(Object.keys(rows),tasks.map(t => t.name))
  for (const row of Object.values(rows)) assert(Number.isInteger(row.pid))
  assert.equal(rows.motion.error,'budget failed')
  assert.equal(rows.broken.error,'worker failed')
  assert.equal(rows.killed.error,'worker interrupted by SIGTERM')
  assert.equal(rows.post.error,'harness exited after completion')
  assert.equal(rows.incomplete.error,'harness missing completion')
  assert.equal(rows.wrong.error,'harness missing completion')
  assert.equal(rows.duplicate.error,'harness duplicate completion')
  assert.equal(rows.last.status,0)
  assert.equal(rows.last.error,undefined)
  const missing = await execute(report('missing'),{node:join(root,'no-node')})
  assert.match(missing.error,/wrapper launch failed/)
  assert.equal(await runMatrix(root,[report('ok')],1),0)
} finally {
  console.log = info
  console.error = warn
}

// Exercise the real outer launcher after a green matrix. A stale record
// cannot stand in for a new process that was interrupted or never started.
const test = join(root,'test')
mkdirSync(test)
for (const file of ['browsers.mjs','timing.mjs','engines.json'])
  copyFileSync(new URL(file,import.meta.url),join(test,file))
writeFileSync(join(test,'requests.json'),JSON.stringify({counts:[],native:[]}))
for (const [engine,probe] of Object.entries(engines)) {
  if (probe) writeFileSync(join(test,probe+'.mjs'),'console.log("Budget finished '+engine+' motion")')
}
writeFileSync(join(test,'load.mjs'),"console.log('Budget finished',process.argv[2],'load')")
writeFileSync(join(test,'native.mjs'),"console.log('Harness finished chrome native')")
writeFileSync(join(test,'group.mjs'),"console.log('Harness finished',process.argv[2],process.argv[3])")
const shim = join(root,'launcher')
function launch(path) {
  const result = spawnSync(process.execPath,['test/browsers.mjs','logs','--launcher',path],{cwd:root,encoding:'utf8'})
  const report = JSON.parse(readFileSync(join(root,'logs','result.json')))
  assert.equal(result.status,report.status,result.stderr)
  return report
}
writeFileSync(shim,'#!/bin/sh\n"'+process.execPath+'" "$@" || exit $?\nexit 17\n',{mode:0o700})
const late = launch(shim)
assert.equal(late.wrapper.status,0)
assert.deepEqual(Object.keys(late.wrapper.engines).sort(),Object.keys(engines).sort())
assert.equal(late.launcher.status,17)
assert.equal(late.status,17)
assert.match(late.errors[0],/outer launcher exit=17 after wrapper exit=0/)
const missing = launch(join(root,'missing'))
assert.deepEqual(missing.wrapper,{})
assert(missing.status && missing.errors[0].includes('outer launcher'))
writeFileSync(shim,'#!/bin/sh\necho \'{"pid":1,"engines":{}}\' > logs/matrix.json\nexit 19\n')
const killed = launch(shim)
assert.equal(killed.status,19)
assert.match(killed.errors[0],/wrapper pid=1 did not finish/)
console.log('Local timing isolation, focus, workers, harness, wrapper and outer launcher checked')
