// Run without a network or publisher's edition. Capture curl's actual
// arguments and CA file while exercising the production metadata parser.
import assert from 'node:assert/strict'
import { execFileSync, spawnSync } from 'node:child_process'
import { createHash } from 'node:crypto'
import { readFileSync, writeFileSync, unlinkSync } from 'node:fs'
import { resolve } from 'node:path'

const [, , reader, wrapped, fetch, extract, bundle, mutool] = process.argv
const url = 'https://example.org/paper'
const anchors = { NIX_SSL_CERT_FILE: 'nix.pem', SSL_CERT_FILE: 'host.pem' }
const request = (mode, html) => execFileSync('bash', ['-c', `
  curl() {
    printf '%s\\0' "$@" > args
    while [[ $1 != --cacert ]]; do shift; done
    cp "$2" roots
    printf '%s' "$response"
  }
  source "$@"
`, 'fixture', fetch, mode, url], { env: {...process.env, ...anchors, response:html}, encoding:'utf8', stdio:'pipe' })
writeFileSync('nix.pem', 'nix')
writeFileSync('host.pem', 'host')
const pinned = readFileSync(bundle, 'utf8')
// Citation metadata must not make curl read a local file.
const local = spawnSync(fetch, ['text', 'file://'+resolve('host.pem')])
assert.equal(local.status, 1, 'Expected curl to reject the file protocol')
assert.match(local.stderr.toString(), /Protocol "file" is disabled/)
assert.equal(request('text', 'body'), 'body')
assert.equal(readFileSync('roots', 'utf8'), pinned+'\nnix\nhost')
const args = readFileSync('args', 'utf8').split('\0')
assert.deepEqual(args, ['-q','--fail','--silent','--show-error','--location','--max-time','35',
  '--cacert',args[8],'--user-agent','Functorium-source-review','--globoff','--proto','=http,https','--',url,''])
unlinkSync('nix.pem')
writeFileSync('host.pem', '')
assert.equal(request('metadata', `<meta content="${url}?x&amp;y" name="citation_pdf_url">`), url+'?x&y')
assert.equal(readFileSync('roots', 'utf8'), pinned)
assert.throws(() => request('metadata', '<title>none</title>'), /No citation PDF/)
assert.throws(() => request('pdf', ''), /Unknown fetch mode/)

// Two blocks on each page. Keep the same PDF and change only the
// extractor, so the digest check passes before the proof sees a bad window.
const sha = bytes => createHash('sha256').update(bytes).digest('hex')
const script = (name, body) => {
  writeFileSync(name, '#!'+process.env.BASH+'\nset -eu\n'+body+'\n', {mode:0o755})
  return resolve(name)
}
writeFileSync('page', `%%Font Helv Helvetica
BT /Helv 12 Tf 50 150 Td (first) Tj ET
BT /Helv 12 Tf 50 50 Td (second) Tj ET
`)
execFileSync(mutool, ['create','-o','paper.pdf','page','page'])
const pin = {kind:'arXiv',contents:['1202.2919v1',sha(readFileSync('paper.pdf'))]}
const location = {contents:1,kind:'page'}
const slot = {kind:'documentSlot',contents:[pin,'paper',location]}
const id = sha(JSON.stringify([[['arXiv',pin.contents[0]],'paper',location],null])+'\0first')
const expected = 'first\nsecond\nfirst\nsecond\n'
const write = (file, data) => writeFileSync(file, JSON.stringify(data))
write('subject', {pin, quotes:[[slot,{quotationText:'first'},id]]})
write('windows', {[id]:sha('first\nsecond\nfirst')})
write('manifest', ['',{},'windows','edition'])
// Also run the shell's actual wrapper, with no inherited tool settings.
// Supply the file in place of curl, before any network access.
const offline = script('offline', `curl() {
  while [[ $1 != --output ]]; do shift; done
  cp paper.pdf "$2"
}`)
const wrappedRows = execFileSync(wrapped, ['--collect','subject'], {
  env: {...process.env, BASH_ENV:offline, FUNCTORIUM_FETCH:'', FUNCTORIUM_EXTRACT:''},
})
assert.deepEqual(JSON.parse(wrappedRows), [['https://arxiv.org/pdf/1202.2919v1', expected]])

const network = script('download', '[[ $1 = binary && $2 = https://arxiv.org/pdf/1202.2919v1 ]]\ncp paper.pdf "$3"')
function prove(tool, text) {
  const env = {...process.env, FUNCTORIUM_FETCH:network, FUNCTORIUM_EXTRACT:tool, FUNCTORIUM_PROOF:'manifest'}
  const rows = JSON.parse(execFileSync(reader, ['--collect','subject'], { env }))
  assert.deepEqual(rows, [['https://arxiv.org/pdf/1202.2919v1', text]])
  write('edition', rows)
  return spawnSync(reader, ['--prove','subject'], { env, encoding:'utf8' })
}
const ok = prove(extract, expected)
assert.equal(ok.status, 0, ok.stderr)
assert.deepEqual(JSON.parse(ok.stdout), {[id]:1})
const altered = script('alter', `"${extract}" "$1" | sed 's/second/changed/'`)
const bad = prove(altered, expected.replaceAll('second','changed'))
assert.equal(bad.status, 1)
assert.match(bad.stderr, /No unique reviewed occurrence/)
