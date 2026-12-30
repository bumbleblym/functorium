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

export function unpackViews({ instances, concepts, ...data }) {
  const classes = Object.fromEntries(Object.entries(concepts).map(([id, c]) =>
    [id, { ...c, instances: [] }]))
  for (const { owner, type, ...row } of unpack(instances)) {
    if (!Object.hasOwn(classes, owner)) throw Error('Unknown instance owner ' + owner)
    classes[owner].instances.push({ ...row, type: type.join(owner) })
  }
  for (const [id, c] of Object.entries(classes)) {
    if (c.instances.length !== concepts[id].instances) throw Error('Wrong instance count for ' + id)
  }
  return { ...mapTables(data, unpack), concepts: classes }
}
