// The parent owns launcher outcomes, the matrix owns workers, and each
// worker must reach its harness's final signal as well as exit cleanly.
import { spawn } from 'node:child_process'
import { existsSync, mkdirSync, readFileSync, renameSync, rmSync, writeFileSync, appendFileSync } from 'node:fs'
import { constants } from 'node:os'
import { join } from 'node:path'
import { createInterface } from 'node:readline'
import { parseArgs } from 'node:util'
import engines from './engines.json' with {type:'json'}
import requests from './requests.json' with {type:'json'}
import { PREFIX } from './timing.mjs'

export const playwright = Object.keys(engines).filter(key => engines[key])
export const groups = Object.keys(requests).filter(name => name !== 'native')

export function job(engine, name) {
  if (!Object.hasOwn(engines,engine)) throw Error('Unknown engine '+engine)
  const budget = name === 'motion' || name === 'load'
  let args
  if (name === 'motion' && engines[engine]) args = ['test/'+engines[engine]+'.mjs']
  else if (name === 'load') args = ['test/load.mjs',engine]
  else if (name === 'native' && engine === 'chrome') args = ['test/native.mjs']
  else if (groups.includes(name) && playwright.includes(engine)) args = ['test/group.mjs',engine,name]
  else throw Error('Unknown browser check '+engine+'/'+name)
  const marker = [budget ? 'Budget' : 'Harness','finished',engine,name].join(' ')
  return {engine,name,args,marker,budget}
}

export function matrix() {
  // A cold WebKit launch must precede any multi-page load. Complete
  // every timing sample before any engine starts its functional pool.
  return [
    ...['webkit',...playwright.filter(e => e !== 'webkit')].map(engine => job(engine,'motion')),
    ...Object.keys(engines).map(engine => job(engine,'load')),
    ...playwright.flatMap(engine => groups.map(name => job(engine,name))),
    job('chrome','native'),
  ]
}

function watch(child) {
  return new Promise(resolve => {
    child.on('error',error => resolve({error:error.message,status:1}))
    child.on('close',(code,signal) => resolve({status:code ?? (128+constants.signals[signal]),signal}))
  })
}

// The process identity comes from spawn. An unrelated success line or
// a zero exit after process.exit(0) cannot take the place of a receipt.
export async function execute(task, {write=console.log, started=()=>{}, node=process.execPath, timeout=0} = {}) {
  const timingDiagnostics = []
  const start = performance.now()
  const child = spawn(node,task.args,{stdio:['ignore','pipe','pipe'],timeout})
  const result = watch(child)
  const pid = child.pid
  let receipts = 0
  if (pid) started(pid)
  async function read(stream, stdout) {
    for await (const line of createInterface({input:stream,crlfDelay:Infinity})) {
      if (stdout && line === task.marker) receipts++
      if (line.startsWith(PREFIX)) timingDiagnostics.push(line.slice(PREFIX.length))
      write(line)
    }
  }
  const [exit] = await Promise.all([result,read(child.stdout,true),read(child.stderr,false)])
  const {status,signal} = exit
  const role = task.budget ? 'budget' : 'worker'
  let error
  if (exit.error) error = 'wrapper launch failed '+exit.error
  else if (signal) error = role+' interrupted by '+signal
  else if (receipts > 1) error = 'harness duplicate completion'
  else if (status) error = receipts ? 'harness exited after completion' : role+' failed'
  else if (!receipts) error = 'harness missing completion'
  return {pid,status,signal,error,timingDiagnostics,seconds:(performance.now()-start)/1000}
}

export function workerCount(value) {
  const workers = Number(value)
  if (!Number.isSafeInteger(workers) || workers < 1) throw Error('--workers must be positive')
  return workers
}

// Timing runs serially. Remaining tasks use independent processes and
// share no browser sessions. Drain every queue before reporting failures.
export async function schedule(tasks, workers, run) {
  workerCount(workers)
  const errors = []
  async function check(task) {
    try {
      await run(task)
    } catch (cause) {
      errors.push(new Error(task.engine+'/'+task.name+' '+cause.message,{cause}))
    }
  }
  for (const task of tasks) if (task.budget) await check(task)
  // Complete each engine's pool before starting the next one.
  const groups = tasks.filter(task => !task.budget)
  for (const engine of new Set(groups.map(task => task.engine))) {
    const pool = groups.filter(task => task.engine === engine)
    let next = 0
    async function worker() {
      while (next < pool.length) await check(pool[next++])
    }
    await Promise.all(Array.from({length:Math.min(workers,pool.length)},worker))
  }
  if (errors.length) throw new AggregateError(errors,'Browser checks failed')
}

function record(path, data) {
  const tmp = path+'.tmp'
  writeFileSync(tmp,JSON.stringify({pid:process.pid,...data},null,2)+'\n')
  renameSync(tmp,path)
}

export async function runMatrix(directory, tasks, workers) {
  const file = join(directory,'matrix.json')
  const report = {engines:{},errors:[]}
  for (const {engine,name} of tasks) {
    const row = report.engines[engine] ??= {log:join(directory,engine+'.log'),checks:{}}
    if (Object.hasOwn(row.checks,name)) throw Error('Duplicate worker '+engine+'/'+name)
    row.checks[name] = {}
  }
  record(file,report)
  for (const {log} of Object.values(report.engines)) writeFileSync(log,'')
  try {
    await schedule(tasks,workers,async task => {
      const {engine,name} = task
      const row = report.engines[engine]
      const check = row.checks[name]
      const write = line => appendFileSync(row.log,engine+'/'+name+' '+line+'\n')
      try {
        Object.assign(check,await execute(task,{write,started(pid) {
          check.pid = pid
          record(file,report)
          write('Started pid='+pid)
        }}))
        write('Wrapper pid='+check.pid+' exit='+check.status+' '+(check.error ?? 'finished'))
      } catch (error) {
        check.error = 'wrapper '+error.message
      }
      record(file,report)
      console.log(engine+'/'+name,'pid='+check.pid,'exit='+check.status,'log='+row.log)
      if (check.error) throw Error(check.error+', exit='+check.status+', log='+row.log)
    })
  } catch (error) {
    if (!(error instanceof AggregateError)) throw error
    for (const failure of error.errors) {
      report.errors.push(failure.message)
      console.error('FAILED',failure.message)
    }
  }
  for (const [engine,row] of Object.entries(report.engines)) {
    const checks = Object.values(row.checks)
    row.status = Number(checks.some(check => check.status !== 0 || check.error))
    row.timingDiagnostics = checks.flatMap(check => check.timingDiagnostics ?? [])
    if (row.timingDiagnostics.length)
      console.log(engine,'reported',row.timingDiagnostics.length,'timing diagnostics in',row.log)
  }
  report.status = Number(report.errors.length>0 || Object.values(report.engines).some(row => row.status))
  record(file,report)
  return report.status
}

async function outer(directory, command) {
  const checkpoint = join(directory,'matrix.json'), result = join(directory,'result.json')
  rmSync(checkpoint,{force:true})
  record(result,{command})
  const start = performance.now(), errors = []
  const child = spawn(command[0],command.slice(1),{stdio:'inherit'})
  const watched = watch(child)
  record(result,{command,launcher:{pid:child.pid}})
  const launcher = {pid:child.pid,...await watched}
  if (launcher.error) errors.push('outer launcher '+launcher.error)
  const wrapper = existsSync(checkpoint) ? JSON.parse(readFileSync(checkpoint,'utf8')) : {}
  if (!wrapper.pid) errors.push('outer launcher did not start the matrix wrapper')
  else if (!Number.isInteger(wrapper.status)) errors.push('wrapper pid='+wrapper.pid+' did not finish')
  else if (wrapper.status !== launcher.status)
    errors.push('outer launcher exit='+launcher.status+' after wrapper exit='+wrapper.status)
  const status = launcher.status || wrapper.status || Number(errors.length>0)
  for (const error of errors) console.error('FAILED',error)
  record(result,{command,launcher,wrapper,errors,status,seconds:(performance.now()-start)/1000})
  console.log(result,'wrapper='+wrapper.status,'launcher='+launcher.status,'exit='+status)
  return status
}

if (import.meta.main) {
  const {values,positionals} = parseArgs({allowPositionals:true,options:{
    plan:{type:'boolean'},matrix:{type:'boolean'},workers:{type:'string',default:'4'},
    launcher:{type:'string',default:process.execPath},
  }})
  const workers = workerCount(values.workers)
  if (values.plan) {
    for (const task of matrix()) console.log('node',...task.args)
  } else {
    if (positionals.length !== 1) throw Error('Expected log directory')
    const [directory] = positionals
    mkdirSync(directory,{recursive:true})
    process.exitCode = values.matrix ? await runMatrix(directory,matrix(),workers)
      : await outer(directory,[values.launcher,import.meta.filename,'--matrix','--workers',String(workers),directory])
  }
}
