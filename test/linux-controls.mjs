// Exercise the hosted and local commands without building a second catalogue.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from 'node:fs'
import { machine, tmpdir } from 'node:os'
import { join } from 'node:path'
import { branches, candidate, commands, inventory, run, verify } from './linux.mjs'

const rows = inventory()
const plan = (arch, component) => commands(rows, arch, component, '.')
const arm = plan('ARM64', 'native')
const x64 = plan('X64', 'native')
const check = name => '.#checks.' + machine() + '-linux.' + name
const build = ['nix', 'build', '--no-update-lock-file', '-L', '--keep-going', '--no-link']
const native = ['catalogue', 'core', 'evidence', 'laws', 'registration']
const packages = ['.#functorium', '.#core', '.#evidence', '.#laws', '.#registration']
const sameBuild = (actual, targets, flags = []) => {
  const prefix = [...build, ...flags]
  assert.deepEqual(actual.slice(0, prefix.length), prefix)
  assert.deepEqual(actual.slice(prefix.length).sort(), [...targets].sort())
}

// One build across all targets and one comparison per core policy, including
// installed packages with their own runtime checks. New checks join automatically.
sameBuild(arm.checks, [...native.map(check), ...packages, '.#tests'])
sameBuild(arm.rebuild, packages, ['--rebuild'])
sameBuild(arm['suite-rebuild'], ['.#tests'], ['--rebuild', '--cores', '1'])
sameBuild(x64.checks, [...native, 'sources'].map(check))
sameBuild(x64['review-rebuild'], ['.#review'], ['--rebuild', '--cores', '1'])
const extra = commands({...rows, extra:{lane:'native', rebuild:'extra', alsoRebuild:[]}}, 'ARM64', 'native', '.')
sameBuild(extra.checks, [...native.map(check), ...packages, '.#tests', check('extra'), '.#extra'])
sameBuild(extra.rebuild, [...packages, '.#extra'], ['--rebuild'])
for (const [name, targets] of [['laws',['.#laws']], ['catalogue',['.#functorium','.#tests']], ['evidence',['.#evidence']]]) {
  const focused = plan('ARM64', name)
  sameBuild(focused.checks, [check(name), ...targets])
  sameBuild(focused.rebuild, targets.slice(0,1), ['--rebuild'])
  if (name === 'catalogue') sameBuild(focused['suite-rebuild'], ['.#tests'], ['--rebuild', '--cores', '1'])
}
assert.throws(() => plan('X64', 'typo'), /Unknown component/)

function offline(text) {
  assert.doesNotMatch(text, /\.#sources\.(?:fetch|proof)|--external|--collect|--bundle|nix\/prove\.py/, 'Hosted source fetch')
}
for (const file of readdirSync('.github/workflows'))
  offline(readFileSync(join('.github/workflows', file), 'utf8'))
for (const bad of ['nix run .#sources.fetch', 'functorium-sources --external'])
  assert.throws(() => offline(bad), /Hosted source fetch/)

// Distinct hosted work must survive local deduplication. Compare the
// individual targets too, since a local set combines both hosted lists.
function workload(pairs) {
  const actions = [], rebuilds = []
  for (const [arch, component] of pairs) {
    for (const [name, command] of Object.entries(plan(arch, component))) {
      offline(command.join(' '))
      if (name === 'checks') actions.push(...command.filter(arg => arg.startsWith('.#')))
      else actions.push(command.join(' '))
      if (command.includes('--rebuild')) rebuilds.push(command)
    }
  }
  return {actions:new Set(actions), rebuilds:rebuilds.sort()}
}
const hosted = ['ARM64', 'X64'].flatMap(arch => [[arch, 'native'], [arch, 'site']])
const local = branches('both')
assert.deepEqual(workload(local), workload(hosted))
for (const name of ['native','web','integration'])
  assert.deepEqual(branches('both', name), [['ARM64', name], ['X64', name]])
const all = local.flatMap(([arch, component]) => Object.entries(plan(arch, component)))
const times = name => all.filter(([key]) => key === name).length
for (const name of ['site', 'site-rebuild', 'revision', 'compare', 'clean', 'lock']) assert.equal(times(name), 2, name)
for (const name of ['checks', 'rebuild', 'suite-rebuild', 'catalogue-review', 'review-rebuild', 'web-shell', 'publication', 'serve',
  'workers', 'reload', 'supervisor', 'promote_test', 'haddock', 'components', 'release_range', 'reservations',
  'documents', 'browser', 'nix', 'flake', 'receipts', 'versions', 'haskell', 'combined']) assert.equal(times(name), 1, name)
assert(!arm['catalogue-review'] && !x64.rebuild)
assert.deepEqual(x64['catalogue-review'].slice(-5,-1), ['.#review', '-c', 'node', 'review/compare.mjs'])
assert.deepEqual(arm.nix, ['python3', '-B', '-m', 'unittest', 'discover', '-s', 'test', '-p', 'nix_*_test.py'])
assert.deepEqual(arm.receipts, ['nix', 'run', '--no-update-lock-file', '.#history'])
const develop = ['nix', 'develop', '--no-update-lock-file']
const cabal = ['cabal', 'test', 'all', '--test-show-details=direct']
assert.deepEqual(arm.haskell, [...develop, '.#haskell', '-c', ...cabal])
assert.deepEqual(arm.combined.slice(0,-1), [...develop, '-c', 'bash', '-euc'])
assert.deepEqual(arm.combined.at(-1).split('\n'), ['"$FUNCTORIUM_SOURCES" --inventory', 'python3 -B test/public_homes.py',
  'PATH="$FUNCTORIUM_CABAL_PATH" ' + cabal.join(' '), 'npm test'])
const site = plan('X64', 'site')
assert.deepEqual(site['web-shell'], [...develop, '.#web', '-c', 'npm', 'test'])
assert.deepEqual(site.reload, [...develop, '.#web', '-c', 'python3', '-B', 'test/dev.py'])
sameBuild(site['site-rebuild'], ['.#web'], ['--rebuild'])

const start = process.cwd()
const root = mkdtempSync(join(tmpdir(), 'linux-controls-'))
const summary = process.env.GITHUB_STEP_SUMMARY
delete process.env.GITHUB_STEP_SUMMARY
try {
  const faults = await run(root, {
    first:['sh', '-c', 'exit 7'], second:['sh', '-c', 'exit 2'], missing:[join(root,'absent')],
    signal:['sh', '-c', 'kill -TERM $$'], last:['true'],
  })
  assert.match(faults.failures['wrapper/missing'], /ENOENT/)
  assert.equal(faults.failures['wrapper/signal'], 'SIGTERM')
  assert.equal(faults.failures.first, 7)
  assert.equal(faults.failures.second, 2)
  assert.equal(faults.tasks.last.status, 0)
  const incomplete = await run(root, {interrupted:[]}, async () => ({}))
  assert.equal(incomplete.failures['wrapper/interrupted'], 'Missing completion')

  // Never bind a candidate to the developer's own checkout or another
  // commit. Dirty the linked checkout after the last successful command.
  const dev = join(root,'dev'), frozen = join(root,'frozen')
  mkdirSync(dev)
  const git = (...args) => execFileSync('git', ['-c','user.name=Test','-c','user.email=test@example.com', ...args],
    {encoding:'utf8'}).trim()
  process.chdir(dev)
  git('init', '-q')
  git('commit', '-qm', 'candidate', '--allow-empty')
  const rev = git('rev-parse', 'HEAD')
  git('worktree', 'add', '-q', '--detach', frozen, rev)
  git('commit', '-qm', 'next', '--allow-empty')
  const later = git('rev-parse', 'HEAD')
  git('switch', '-q', '--detach')
  assert.throws(() => candidate(later), /linked/)
  writeFileSync('editing', '')
  process.chdir(frozen)
  candidate(rev)
  const options = {arch:'both', candidate:rev, logs:join(root, 'logs')}
  await assert.rejects(verify({...options, candidate:later}), /revision/)
  await assert.rejects(verify({...options, component:'core'}), /complete/)
  const read = name => JSON.parse(readFileSync(join(options.logs, name, 'result.json')))
  const status = await verify(options, rows, async name => {
    return {status:({checks:2, rebuild:7, 'suite-rebuild':3, combined:4, 'review-rebuild':8, reload:9})[name] ?? 0}
  })
  assert.equal(status, 1)
  const report = read('.')
  assert.equal(report.candidate, rev)
  assert.deepEqual(read('ARM64').failures, {checks:2, rebuild:7, 'suite-rebuild':3, combined:4, 'review-rebuild':8})
  assert.deepEqual(read('X64').failures, {reload:9})
  for (const label of ['ARM64','X64'])
    for (const [name, code] of Object.entries(read(label).failures))
      assert.equal(report.failures[label + '/' + name], code)
  options.logs = join(root,'dirty')
  assert.equal(await verify(options, rows, async (name, command, dir) => {
    if (name === 'clean' && dir.endsWith('X64')) writeFileSync('editing','')
    return {status:0}
  }), 1)
  assert.match(read('.').failures.candidate, /clean/)
  for (const label of ['ARM64','X64']) assert.deepEqual(read(label).failures, {})
  rmSync('editing')
  git('switch', '-qc', 'editable')
  assert.throws(() => candidate(rev), /detached/)
  options.logs = join(root,'changed')
  assert.equal(await verify({arch:'X64', component:'core', logs:options.logs}, rows, async name => {
    if (name === 'clean') git('commit', '-qm', 'moved', '--allow-empty')
    return {status:0}
  }), 1)
  assert.match(read('.').failures.revision, /changed/)
} finally {
  process.chdir(start)
  if (summary) process.env.GITHUB_STEP_SUMMARY = summary
  rmSync(root, {recursive:true, force:true})
}
console.log('Linux group, rebuild, failure and candidate controls passed')
