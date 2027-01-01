// Run with the Node executable from the hash-locked Playwright wheel.
// Use the same registry, mirrors and --only-shell selection as its CLI.
// Leave host validation to the normal CLI after dpkg has finished.
const { join, dirname } = require('node:path')
const { registry } = require(join(dirname(process.execPath), 'package/lib/coreBundle.js')).registry
const executables = registry.resolveBrowsers([process.argv[2]], { shell: 'only' })
if (process.argv[3] === '--manifest') {
  console.log(JSON.stringify(executables.map(x =>
    [x.browserName, x.browserVersion, x.directory, x.executablePath()])))
} else {
  registry.install(executables).catch(error => {
    console.error(error)
    process.exitCode = 1
  })
}
