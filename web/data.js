// Adapt the portable catalogue to the existing graph and inspector.
import catalogue from './catalogue.json' with { type: 'json' }

if (catalogue.schemaVersion !== 1) throw new Error('Unsupported catalogue version')
const { concepts, packages, relationships, comparisons } = catalogue
export const sourceRoots = Object.fromEntries(
  Object.entries(packages).map(([pkg, version]) => [pkg, pkg + '-' + version]),
)
export const papers = Object.values(concepts)
  .filter((c) => c.source?.kind === 'paper')
  .map((c) => c.source)
export const contrasts = comparisons.map(({ left, right, text }) => [left, right, text])
export const entries = Object.create(null)
export const pairings = Object.create(null)
export const structuralLinks = []
export const declarations = relationships.filter(r => r.kind === 'superclass')

function moduleUrl(id) {
  const c = concepts[id]
  const mod = c.module.replaceAll('.', '-')
  return (
    'https://hackage-content.haskell.org/package/' + sourceRoots[c.package] + '/docs/' + mod + '.html#t:' + id.split('.').at(-1)
  )
}

for (const [id, c] of Object.entries(concepts)) {
  const source = c.source
  entries[id] = {
    id,
    paper: source?.kind === 'paper',
    op: c.operations.join(' · '),
    kind: c.kind,
    pkg: c.package,
    mod: c.module ?? source.title ?? source.id,
    url: source?.url ?? moduleUrl(source?.id ?? id),
    parents: [],
    description: c.description,
    def: c.definition,
    alt: c.alternative,
    laws: c.laws.map(({ name, equation }) => [name, equation]),
    instances: c.instances.map(({ type, description }) => [type, description]),
    example: c.example.code,
    imp: c.example.imports,
    detail: c.detail,
  }
}

for (const r of relationships) {
  switch (r.kind) {
    case 'superclass':
      entries[r.subclass].parents.push(r.superclass)
      break
    case 'equivalence':
      pairings[r.classId] = r.presentationId
      structuralLinks.push({
        kind: r.kind,
        from: r.classId,
        to: r.presentationId,
        reason: 'Equivalent presentation. ' + r.assumptions,
      })
      break
    case 'conceptual':
      structuralLinks.push(r)
      break
    default:
      throw new Error('Unknown relationship kind')
  }
}
