import { copyFileSync, mkdirSync, writeFileSync } from 'node:fs'
import { catalogue } from './domain/catalogue.ts'

mkdirSync('dist', { recursive: true })
for (const asset of ['index.html', 'style.css', 'mark.svg', 'app.js', 'graph.js', 'data.js']) {
  copyFileSync('web/' + asset, 'dist/' + asset)
}
for (const notice of ['LICENSE', 'THIRD_PARTY_NOTICES.txt']) {
  copyFileSync(notice, 'dist/' + notice)
}
writeFileSync('dist/catalogue.json', JSON.stringify(catalogue, null, 2) + '\n')
