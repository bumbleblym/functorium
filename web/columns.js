// Keep the transport layout out of the catalogue projection. Only these
// long tables repeat enough values to benefit from column dictionaries.
export function mapTables(data, convert) {
  const { atlas, lawBook } = data
  const slots = Object.fromEntries(Object.entries(atlas.parallel.slots).map(([name, slot]) =>
    [name, { ...slot, trials: convert(slot.trials) }]))
  return {
    ...data,
    atlas: { ...atlas, contextGaps: convert(atlas.contextGaps), parallel: { ...atlas.parallel, slots } },
    lawBook: { ...lawBook, shapeTrials: convert(lawBook.shapeTrials) },
  }
}

// A type recurs across several tables. Share one dictionary across them,
// without rewriting the public download or deriving identity from labels.
export function mapSignatures(atlas, convert) {
  const row = r => ({ ...r, term: convert(r.term),
    ...('unitTerm' in r && { unitTerm: convert(r.unitTerm) }) })
  return {
    ...atlas,
    operations: atlas.operations.map(row),
    provisions: atlas.provisions.map(row),
    parallel: { ...atlas.parallel, bags: atlas.parallel.bags.map(row) },
    slices: atlas.slices.map(s => s.cells
      ? { ...s, cells: s.cells.map(row) }
      : { ...s, rows: s.rows.map(row) }),
  }
}

function unpack({ size, columns }) {
  const rows = Array.from({ length: size }, () => ({}))
  for (const [key, { values, indices }] of Object.entries(columns)) {
    if (indices.length !== size) throw Error('Incomplete column ' + key)
    for (let i = 0; i < size; i++) {
      const index = indices[i]
      if (index === -1) continue
      if (values[index] === undefined) throw Error('Unknown value in column ' + key)
      rows[i][key] = values[index]
    }
  }
  return rows
}

// Place each credit next to its quotation for the site's compressed
// download. The coordinates below restore property order within the
// proposition table only. The passage identity always comes from sourceRef.
function mapPassages(x, convert) {
  if (Array.isArray(x)) return x.map(y => mapPassages(y, convert))
  if (!x || typeof x !== 'object') return x
  if (x.sourceRef) return convert(x)
  const out = {}
  for (const key of Object.keys(x)) out[key] = mapPassages(x[key], convert)
  return out
}

export function packCredits({ propositions, readings, ...facts }) {
  const bySource = new Map()
  const rows = propositions.map(({ attributions, ...row }, i) => {
    attributions.forEach(([key, credit], j) => {
      if (!bySource.has(key)) bySource.set(key, [])
      bySource.get(key).push([i, j, credit])
    })
    return row
  })
  const sources = mapPassages(readings, p => {
    const [key] = p.sourceRef
    const credits = bySource.get(key)
    bySource.delete(key)
    return credits ? { ...p, credits } : p
  })
  if (bySource.size) throw Error('Unresolved passage credit')
  return { ...facts, propositions: rows, readings: sources }
}

function unpackCredits({ propositions, readings, ...facts }) {
  const rows = propositions.map(p => ({ ...p, attributions: [] }))
  const sources = mapPassages(readings, ({ credits = [], ...p }) => {
    for (const [i, j, credit] of credits) {
      if (!rows[i]) throw Error('Unknown proposition ' + i)
      const list = rows[i].attributions
      if (list[j]) throw Error('Duplicate attribution')
      list[j] = [p.sourceRef[0], credit]
    }
    return p
  })
  return { ...facts, propositions: rows, readings: sources }
}

// A claim and the parallel-slot report often cite the same law.
export function mapClaims({ lawBook, lawAssessment, atlas, ...rest }, ref, credits) {
  const { parallel } = atlas
  const laws = row => ({ ...row, laws: row.laws.map(ref) })
  const pairs = pair => ({ ...pair, instances: pair.instances.map(r => ({ ...r, law: ref(r.law) })) })
  const bags = parallel.bags.map(b => ({ ...b, pairs: b.pairs.map(pairs) }))
  const table = rows => rows.map(([id, ...values]) => [ref(id), ...values])
  const facts = credits(lawBook.facts)
  for (const row of facts.propositions) {
    const p = row.proposition
    if (p.kind === 'lawAt') {
      const [id, ...args] = p.contents
      row.proposition = { ...p, contents: [ref(id), ...args] }
    }
  }
  return { ...rest, lawAssessment: table(lawAssessment),
    lawBook: { ...lawBook, facts, trials: table(lawBook.trials) },
    atlas: { ...atlas, parallel: { ...parallel, bags,
      mixed: parallel.mixed.map(laws), effects: parallel.effects.map(laws) } } }
}

export function unpackViews({ instances, concepts, signatures, lawRefs, ...data }) {
  const classes = Object.fromEntries(Object.entries(concepts).map(([id, c]) =>
    [id, { ...c, instances: [] }]))
  for (const { owner, type, ...row } of unpack(instances)) {
    if (!Object.hasOwn(classes, owner)) throw Error('Unknown instance owner ' + owner)
    classes[owner].instances.push({ ...row, type: type.join(classes[owner].anchor) })
  }
  for (const [id, c] of Object.entries(classes)) {
    if (c.instances.length !== concepts[id].instances) throw Error('Wrong instance count for ' + id)
  }
  const views = mapTables(data, unpack)
  const atlas = mapSignatures(views.atlas, i => {
    if (!Number.isInteger(i) || !signatures[i]) throw Error('Unknown signature ' + i)
    return signatures[i]
  })
  return mapClaims({ ...views, atlas, concepts: classes }, i => {
    if (!Number.isInteger(i) || !lawRefs[i]) throw Error('Unknown law reference ' + i)
    return lawRefs[i]
  }, unpackCredits)
}
