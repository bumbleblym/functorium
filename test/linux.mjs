// Give Nix whole sets of targets. Only operations outside the build graph
// (working trees, shell checks, deliberate comparisons) need sequencing here.
import assert from 'node:assert/strict'
import { execFileSync, spawn } from 'node:child_process'
import { appendFileSync, mkdirSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs'
import { machine } from 'node:os'
import { join } from 'node:path'
import { createInterface } from 'node:readline'
import { parseArgs } from 'node:util'

const checks = '.#checks.' + machine() + '-linux'
const locked = '--no-update-lock-file'
export function inventory() {
  return JSON.parse(execFileSync('nix', ['eval', locked, '--json', checks, '--apply',
    readFileSync(new URL('../nix/checks.nix', import.meta.url), 'utf8')]))
}

export function branches(arch, component) {
  assert(['ARM64', 'X64', 'both'].includes(arch), 'Unknown architecture ' + arch)
  // On one host the second comparison consumes dist from the combined shell.
  return arch === 'both' ? [['ARM64', component], ['X64', component ?? 'site-recheck']] : [[arch, component]]
}

export function commands(rows, arch, component, directory) {
  const tasks = {}
  function nix(name, action, ...args) {
    tasks[name] = ['nix', action, locked, ...args]
  }
  const lane = name => Object.keys(rows).filter(key => rows[key].lane === name)
  const [site] = lane('site')
  assert(site && lane('site').length === 1)
  const all = component == null
  const native = all || component === 'native'
  const review = native && (all || arch === 'X64')
  const web = all || component === site || component === 'site'
  const recheck = component === 'site-recheck' && arch === 'X64'
  const integration = native || component === 'integration'
  const selected = native ? lane('native') : component === 'independent' ? lane('independent') :
    !web && Object.hasOwn(rows, component) ? [component] : []
  if (review) selected.push(...lane('independent'))
  const build = ['-L', '--keep-going', '--no-link']
  if (selected.length) {
    const compare = selected.map(name => rows[name]).filter(row => arch === 'ARM64' && row.lane === 'native')
    const packages = compare.map(row => '.#' + row.rebuild)
    const suites = compare.flatMap(row => row.alsoRebuild).map(name => '.#' + name)
    // Install even the packages tested by separate runtime checks. Compare
    // all siblings even after an independent check or comparison fails.
    nix('checks', 'build', ...build, ...selected.map(name => checks + '.' + name), ...packages, ...suites)
    // Prefer small dependency sets for early comparisons. This is only
    // a priority hint. Nix realises each batch, even on a cold store or
    // when a focused check omits its prerequisites from the selection.
    for (const batch of Object.values(Object.groupBy(compare, row => row.requires.length))) {
      const targets = batch.map(row => '.#' + row.rebuild)
      const label = batch.map(row => row.rebuild).join('-')
      nix('install-' + label, 'build', ...build, ...targets)
      nix('rebuild-' + label, 'build', ...build, '--rebuild', ...targets)
    }
    if (suites.length) {
      nix('install-suites', 'build', ...build, ...suites)
      nix('suite-rebuild', 'build', ...build, '--rebuild', '--cores', '1', ...suites)
    }
  }
  if (review) {
    nix('catalogue-review', 'develop', '.#review', '-c', 'node', 'review/compare.mjs',
      join(process.env.RUNNER_TEMP ?? directory, 'catalogue-review'))
    nix('review-rebuild', 'build', ...build, '--rebuild', '--cores', '1', '.#review')
  }
  if (web || recheck) {
    nix('site', 'build', '-L', checks + '.' + site)
    nix('site-rebuild', 'build', ...build, '--rebuild', '.#' + site)
    const shell = (name, ...args) => nix(name, 'develop', '.#' + site, '-c', ...args)
    if (web) {
      shell('web-shell', 'npm', 'test')
      shell('publication', 'python3', '-B', 'test/publication.py')
      shell('serve', 'python3', '-B', 'test/serve.py')
      shell('workers', 'node', 'test/browser-controls.mjs')
    }
    if (arch === 'X64') shell('reload', 'python3', '-B', 'test/dev.py')
    tasks.revision = ['bash', '-ec', 'test "$(cat result/share/functorium/revision.txt)" = "$(git rev-parse HEAD)"']
    tasks.compare = ['diff', '-qr', '--exclude=revision.txt', 'dist', 'result/share/functorium']
  }
  if (integration) {
    tasks.supervisor = ['node', 'test/linux-controls.mjs']
    for (const script of ['promote_test', 'haddock', 'components', 'release_range', 'reservations', 'documents'])
      tasks[script] = ['python3', '-B', 'test/' + script + '.py']
    for (const prefix of ['browser', 'nix'])
      tasks[prefix] = ['python3', '-B', '-m', 'unittest', 'discover', '-s', 'test', '-p', prefix + '_*_test.py']
    tasks.flake = ['nix', 'flake', 'check', '--no-build', locked, '-L']
    nix('receipts', 'run', '.#history')
    nix('versions', 'develop', '.#sources', '-c', 'functorium-sources', '--version-controls')
    nix('haskell', 'develop', '.#haskell', '-c', 'cabal', 'test', 'all', '--test-show-details=direct')
    nix('combined', 'develop', '-c', 'bash', '-euc', `"$FUNCTORIUM_SOURCES" --inventory
python3 -B test/public_homes.py
PATH="$FUNCTORIUM_CABAL_PATH" cabal test all --test-show-details=direct
npm test`)
  }
  assert(Object.keys(tasks).length, 'Unknown component ' + component)
  tasks.lock = ['git', 'diff', '--exit-code', '--', 'flake.lock']
  tasks.clean = ['bash', '-ec', 'state=$(git status --porcelain); echo "$state"; test -z "$state"']
  return tasks
}

function git(...args) {
  return execFileSync('git', args, {encoding:'utf8'}).trim()
}

export function candidate(revision) {
  assert.equal(git('rev-parse', 'HEAD'), revision, 'Candidate revision does not match HEAD')
  const [local, common, branch] = git('rev-parse', '--path-format=absolute', '--git-dir',
    '--git-common-dir', '--abbrev-ref', 'HEAD').split('\n')
  assert.notEqual(local, common, 'Use a separate linked worktree')
  assert.equal(branch, 'HEAD', 'Candidate worktree must be detached')
  assert(!git('status', '--porcelain'), 'Candidate worktree must be clean')
}

async function execute(name, command, directory) {
  const log = join(directory, name + '.log')
  writeFileSync(log, '')
  console.log(name, ...command)
  const child = spawn(command[0], command.slice(1))
  for (const input of [child.stdout, child.stderr]) {
    createInterface({input}).on('line', line => {
      appendFileSync(log, line + '\n')
      console.log('[' + name + ']', line)
    })
  }
  return new Promise((resolve, reject) => {
    child.on('error', reject)
    child.on('close', (status, signal) => resolve({pid:child.pid, status, signal}))
  })
}

export async function run(directory, tasks, start = execute) {
  const report = {tasks:{}, failures:{}}
  const started = performance.now()
  async function perform(name) {
    const command = tasks[name]
    const before = performance.now()
    let record
    try {
      record = await start(name, command, directory)
      if (!Number.isInteger(record?.status)) throw Error(record?.signal ?? 'Missing completion')
      if (record.status) report.failures[name] = record.status
    } catch (error) {
      record = {wrapper:error.message}
      report.failures['wrapper/' + name] = error.message
    }
    record.seconds = Math.round(performance.now() - before) / 1000
    report.tasks[name] = record
    console.log(name, record)
  }
  // Only the comparison stream waits for individual installed outputs.
  // The site and Cabal commands share dist and dist-newstyle respectively
  // with the combined shell. Keep those writers in order on local runs.
  const streams = Object.groupBy(Object.keys(tasks), name => {
    if (name === 'lock' || name === 'clean') return 'final'
    if (name === 'checks' || name === 'receipts') return name
    if (name.startsWith('install-') || name.startsWith('rebuild-') || name === 'suite-rebuild') return 'comparisons'
    if (name === 'catalogue-review' || name === 'review-rebuild') return 'review'
    if (['site','site-rebuild','web-shell','publication','serve','workers','reload','revision','compare',
         'haskell','combined'].includes(name)) return 'workspace'
    return 'controls'
  })
  async function sequence(names) {
    for (const name of names) await perform(name)
  }
  const {final = [], ...work} = streams
  await Promise.all(Object.values(work).map(sequence))
  await sequence(final)
  assert(Object.keys(report.tasks).length, 'Empty schedule')
  report.seconds = Math.round(performance.now() - started) / 1000
  return report
}

export async function verify({arch = process.env.RUNNER_ARCH ?? 'both', component, candidate:rev, logs},
                             rows, start) {
  const plan = branches(arch, component)
  if (rev !== undefined) {
    assert(arch === 'both' && component == null, 'Candidate requires the complete schedule')
    candidate(rev)
  }
  const head = git('rev-parse', 'HEAD')
  rows ??= inventory()
  if (logs) mkdirSync(logs)
  // nix develop removes its private TMPDIR when the command exits.
  const root = logs ?? mkdtempSync(join(process.env.RUNNER_TEMP ?? '/tmp', 'linux-'))
  console.log('Linux logs', root)
  const started = performance.now()
  const result = {candidate:rev, tasks:{}, failures:{}}
  const save = (dir, data) => writeFileSync(join(dir, 'result.json'), JSON.stringify(data, null, 2) + '\n')
  for (const [label, selection] of plan) {
    const dir = plan.length > 1 ? join(root, label) : root
    if (dir !== root) mkdirSync(dir)
    const report = await run(dir, commands(rows, label, selection, dir), start)
    if (git('rev-parse', 'HEAD') !== head) report.failures.revision = 'Revision changed during verification'
    if (dir !== root) save(dir, report)
    for (const key of ['tasks', 'failures'])
      for (const [name, value] of Object.entries(report[key]))
        result[key][dir === root ? name : label + '/' + name] = value
  }
  if (rev !== undefined) {
    try { candidate(rev) } catch (error) { result.failures.candidate = error.message }
  }
  result.seconds = Math.round(performance.now() - started) / 1000
  save(root, result)
  if (process.env.GITHUB_STEP_SUMMARY) {
    const lines = ['| Check | Result | Seconds |', '|---|---|---:|']
    for (const [name, {status, seconds}] of Object.entries(result.tasks))
      lines.push(`| \`${name}\` | ${status === 0 ? 'passed' : status == null ? 'wrapper failure' : 'exit ' + status} | ${seconds} |`)
    appendFileSync(process.env.GITHUB_STEP_SUMMARY, lines.join('\n') + '\n')
  }
  for (const [name, error] of Object.entries(result.failures)) console.error(name, error)
  return Object.keys(result.failures).length ? 1 : 0
}

if (import.meta.main) {
  const {values} = parseArgs({options:Object.fromEntries(['arch','component','candidate','logs'].map(k => [k,{type:'string'}]))})
  process.exitCode = await verify(values)
}
