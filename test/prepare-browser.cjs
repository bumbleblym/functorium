// Run with the Node executable from the hash-locked Playwright wheel.
// Use the same registry, mirrors and --only-shell selection as its CLI.
// Leave host validation to the normal CLI after dpkg has finished.
const { join, dirname } = require('node:path')
const { registry } = require(join(dirname(process.execPath), 'package/lib/coreBundle.js')).registry
const executables = registry.resolveBrowsers([process.argv[2]], { shell: 'only' })
registry.install(executables).catch(error => {
  console.error(error)
  process.exitCode = 1
})
