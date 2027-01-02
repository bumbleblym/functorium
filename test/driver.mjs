export { withSite } from './server.mjs'
import { sandbox } from './sandbox.mjs'
export const playwright = await import(process.env.FUNCTORIUM_DRIVER + '/index.mjs')

export function launch(engine, options = {}) {
  if (engine === 'chrome') {
    if (!process.env.FUNCTORIUM_CHROME) throw Error('Missing locked Chrome')
    return playwright.chromium.launch(sandbox({...options, executablePath:process.env.FUNCTORIUM_CHROME}))
  }
  return playwright[engine].launch(engine === 'chromium'
    ? sandbox(options) : options)
}
