// Resolve typed owner references to their public anchors independently of the reader.
import original from '../dist/catalogue.json' with { type: 'json' }

export function publication() {
  const data = structuredClone(original)
  const anchor = key => data.concepts[key].anchor
  const book = data.lawBook
  book.articles = Object.fromEntries(Object.entries(book.articles).map(([k,a]) => [anchor(k.replace(/^\$/, '')), a]))
  for (const ref of [...data.lawAssessment.map(r => r[0]), ...book.trials.map(r => r[0]),
                     ...book.shapeTrials.map(r => r.law)]) {
    const owner = ref.lawOwner
    if (owner.class) owner.class = anchor(owner.class.$class)
  }
  data.concepts = Object.fromEntries(Object.values(data.concepts).map(c => [c.anchor,c]))
  return data
}
