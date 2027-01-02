// Give the count observer the literal quantities in the selected site inputs.
// A range is a single literal. Keep enough following words to distinguish
// “2 list elements” from “2 list”.
import { readdirSync, readFileSync } from 'node:fs'
import { pathToFileURL } from 'node:url'

export function quantities(root) {
  const phrases = new Set()
  const words = 'zero one two three four five six seven eight nine ten'.split(' ')
  const numeral = new RegExp('\\b(?:' + words.slice(1).join('|') + ')\\b', 'g')
  for (const file of readdirSync(root).sort()) {
    if (!/\.(js|json|html)$/.test(file)) continue
    const text = readFileSync(root + '/' + file, 'utf8').replaceAll('`', '')
      .replace(numeral, word => words.indexOf(word))
    for (const [phrase] of text.matchAll(/(?<![.\w])(?:\d+–)?\d+ [a-zA-Z]+(?:[- ][a-zA-Z]+){0,3}/g))
      phrases.add(phrase)
  }
  return JSON.stringify([...phrases].sort())
}

if (import.meta.url === pathToFileURL(process.argv[1]).href)
  process.stdout.write(quantities('dist'))
