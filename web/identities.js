// Project a dictionary identity to a route only at the presentation
// boundary. Visit typed references, never text that happens to spell one.
// Keep immutable subtrees shared, including quoted passages and examples.
export function mapClassIds(data, resolve) {
  const at = (values, i) => {
    const id = resolve(values[i])
    return id === values[i] ? values : values.with(i, id)
  }
  const keys = rows => Object.fromEntries(Object.entries(rows).map(([k,v]) => [resolve(k),v]))
  const fields = new Set(['class','superclass','subclass','classId','effect','mappingClass','relatedClass'])
  const lists = new Set(['strong','requires','operationClasses','unitClasses'])
  const subject = new Set(['explains','summary','classTarget'])
  const method = new Set(['viaMethod','statedType','statedInstance'])
  const slot = new Set(['fillSlot','providesSlot'])
  function visit(x) {
    if (!x || typeof x !== 'object') return x
    if (Array.isArray(x)) {
      let out = x
      for (let i=0; i<x.length; ++i) {
        const v = visit(x[i])
        if (v !== x[i]) {
          if (out === x) out = x.slice()
          out[i] = v
        }
      }
      return out
    }
    if (x.kind === 'ref' || x.kind === 'variable' || x.kind === 'apply' || x.kind === 'lambda') return x
    let out = x
    for (const key in x) {
      const old = x[key]
      let v = old
      if (fields.has(key) && typeof old === 'string') v = resolve(old)
      else if (key === 'name' && 'methods' in x && 'doc' in x) v = resolve(old)
      else if ((key === 'from' || key === 'to') && (x.kind === 'conceptual' || 'fromIndex' in x)) v = resolve(old)
      else if ((key === 'left' || key === 'right') && 'text' in x) v = resolve(old)
      else if (key === 'contents' && subject.has(x.kind)) v = resolve(old)
      else if (key === 'contents' && (x.tag === 'Requires' || method.has(x.kind))) v = at(visit(old),0)
      else if (key === 'contents' && slot.has(x.kind)) v = at(visit(old),1)
      else if (key === 'contexts' && x.symbols) v = old.map(row => at(row,1))
      else if (key === 'articles' || key === 'coincidingMethods') v = keys(old)
      else if (lists.has(key) && Array.isArray(old)) v = old.map(resolve)
      else if (old && typeof old === 'object' && key !== 'concepts') v = visit(old)
      if (v !== old) {
        if (out === x) out = {...x}
        out[key] = v
      }
    }
    return out
  }
  return visit(data)
}

export function anchoredCatalogue(data) {
  const anchors = new Map(Object.entries(data.concepts).map(([k,c]) => [k,c.anchor]))
  return mapClassIds(data, key => anchors.get(key) ?? key)
}

export function anchoredGuide(guide) {
  const names = new Map(Object.entries(guide.references).map(([id, r]) => [r.class,id]))
  return mapClassIds(guide, key => names.get(key) ?? key)
}
