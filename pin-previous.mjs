// Run before advancing published/export.json. The pinned Git ref
// identifies the source commit even when checkout history is shallow.
import assert from 'node:assert/strict'
import { execFileSync } from 'node:child_process'
import { readFileSync, writeFileSync } from 'node:fs'
import { gunzipSync } from 'node:zlib'
import { published, sha256 } from './publication.mjs'
import { semanticHash } from './test/semantic-hash.mjs'

const {sha256:tag,semantic} = JSON.parse(readFileSync(published))
const repo = execFileSync('gh',['repo','view','--json','nameWithOwner','--jq','.nameWithOwner'],{encoding:'utf8'}).trim()
const get = url => execFileSync('curl',['-fsSL',url],{maxBuffer:Infinity})
const name = 'refs/tags/catalogue-'+tag
const ref = execFileSync('git',['ls-remote','--exit-code','https://github.com/'+repo+'.git',name,name+'^{}'])
const bytes = get('https://github.com/'+repo+'/releases/download/catalogue-'+tag+'/export.json.gz')
const payload = gunzipSync(bytes)
assert.match(ref.toString(),new RegExp('^[0-9a-f]{40}\\t'+name+'\\n$'))
assert([sha256(payload),sha256(bytes)].includes(tag),'Release tag does not identify this export')
assert.equal(semanticHash(Buffer.from(JSON.parse(payload)['catalogue.json'])),semantic)
writeFileSync('published/previous.json',JSON.stringify({tag,refHash:sha256(ref),sha256:sha256(payload)},null,2)+'\n')
