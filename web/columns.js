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

export function unpackViews({ instances, concepts, signatures, ...data }) {
  const classes = Object.fromEntries(Object.entries(concepts).map(([id, c]) =>
    [id, { ...c, instances: [] }]))
  for (const { owner, type, ...row } of unpack(instances)) {
    if (!Object.hasOwn(classes, owner)) throw Error('Unknown instance owner ' + owner)
    classes[owner].instances.push({ ...row, type: type.join(owner) })
  }
  for (const [id, c] of Object.entries(classes)) {
    if (c.instances.length !== concepts[id].instances) throw Error('Wrong instance count for ' + id)
  }
  const views = mapTables(data, unpack)
  const atlas = mapSignatures(views.atlas, i => {
    if (!Number.isInteger(i) || !signatures[i]) throw Error('Unknown signature ' + i)
    return signatures[i]
  })
  return { ...views, atlas, concepts: classes }
}
