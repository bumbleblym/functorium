// A failed motion probe must not mask an independent cold-load failure.
import { pathToFileURL } from 'node:url'
import { execute, job, schedule } from './browsers.mjs'
import engines from './engines.json' with {type:'json'}

export async function live(engine, start = execute) {
  const probes = engines[engine] ? ['motion','load'] : ['load']
  await schedule(probes.map(name => job(engine,name)),1,async task => {
    console.log('Live', engine, task.name)
    const result = await start(task)
    if (result.error || result.status !== 0) throw Error(result.error ?? 'exit '+result.status)
  })
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) await live(process.argv[2])
