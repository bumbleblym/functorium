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

export function unpackViews(data) {
  return mapTables(data, ({ size, columns }) => {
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
  })
}
