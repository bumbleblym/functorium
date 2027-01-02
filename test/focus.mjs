// Select by affected behaviour and optionally add individual reader groups.
import { parseArgs } from 'node:util'
import { execute, job, playwright, schedule, workerCount } from './browsers.mjs'

export const behaviours = {
  text: ['coordinates','sheets','typography','layout'],
  startup: ['appearance','catalogue'],
  assets: ['appearance'],
  motion: ['selectors','feedback'],
  frontier: ['frontier_controls','frontier_phone','frontier_desktop'],
  hierarchy: ['branches','settings'],
  cube: ['camera','nested'],
  operations: ['formula','catalogue'],
}

export function plan(changes, extra = [], engine = 'chromium') {
  if (!playwright.includes(engine)) throw Error('Expected one of '+playwright.join(', '))
  if (!(changes.length || extra.length) || changes.some(name => !Object.hasOwn(behaviours,name)))
    throw Error('Select '+Object.keys(behaviours).join(', ')+' or a --group')
  const tasks = []
  if (changes.includes('motion')) tasks.push(job(engine,'motion'))
  if (changes.includes('startup') || changes.includes('assets')) {
    for (const target of new Set(['webkit',engine,'chrome'])) tasks.push(job(target,'load'))
    if (changes.includes('startup')) tasks.push(job('chrome','native'))
  }
  const selected = new Set(['counts',...changes.flatMap(name => behaviours[name]),...extra])
  for (const name of selected) {
    if (['load','motion'].includes(name)) throw Error('Select a browser group instead of '+name)
    tasks.push(job(engine,name))
  }
  return tasks
}

export async function run(tasks, workers, preview = false) {
  const diagnostics = []
  try {
    await schedule(tasks,workers,async task => {
      const command = ['node',...task.args].join(' ')
      console.log(command)
      if (preview) return
      const result = await execute(task)
      for (const line of result.timingDiagnostics) diagnostics.push(command+' — '+line)
      if (result.error) throw Error(result.error+' exit='+result.status)
    })
  } finally {
    if (diagnostics.length) console.log('Timing diagnostics\n'+diagnostics.join('\n'))
  }
}

if (import.meta.main) {
  const {values,positionals} = parseArgs({allowPositionals:true,options:{
    plan:{type:'boolean'},engine:{type:'string',default:'chromium'},
    workers:{type:'string',default:'3'},group:{type:'string',multiple:true},
  }})
  await run(plan(positionals,values.group,values.engine),workerCount(values.workers),values.plan)
}
