import {spawnSync} from 'node:child_process'

// Git and Nix select the two editions. All semantic comparisons run in
// the same executable, built against the catalogue's own Haskell types.
export function guard(command,input) {
  const result=spawnSync(process.env.FUNCTORIUM_REVIEW ?? 'functorium-review',[command],
    {input,encoding:'utf8',maxBuffer:64<<20})
  if (result.error) throw result.error
  if (result.status!==0) throw Error(result.stderr.trim() || 'Review '+command+' failed')
  return result.stdout.trim()
}
