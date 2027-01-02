// Playwright opts Chromium out of its sandbox by default.
export function sandbox(options = {}) {
  if (options.args?.some(arg => arg === '--no-sandbox' || arg.startsWith('--no-sandbox=')) ||
      options.chromiumSandbox === false)
    throw Error('The browser sandbox must stay enabled')
  return {...options, chromiumSandbox:true}
}
