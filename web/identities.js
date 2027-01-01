// ClassId and the Class branch of ConceptId carry their type across JSON.
// The encoder marks values and dictionary keys. A free string is always
// text, even in a field called "class" or when it spells a dictionary key.
export function mapClassIds(data, resolve, retain = false) {
  function visit(x) {
    if (!x || typeof x !== 'object') return x
    if (Object.hasOwn(x,'$class')) {
      if (typeof x.$class !== 'string' || Object.keys(x).length !== 1) throw Error('Invalid class reference')
      const key = resolve(x.$class)
      return retain ? {$class:key} : key
    }
    let out = x
    if (Array.isArray(x)) {
      for (let i=0; i<x.length; ++i) {
        const v = visit(x[i])
        if (v === x[i]) continue
        if (out === x) out = x.slice()
        out[i] = v
      }
      return out
    }
    for (const k of Object.keys(x)) {
      const v = visit(x[k])
      const key = k.startsWith('$class/') ? (retain?'$':'') + resolve(k.substring(1)) : k
      if (v === x[k] && key === k) continue
      if (out === x) out = {...x}
      if (key !== k) {
        if (Object.hasOwn(out,key)) throw Error('Duplicate class key '+key)
        delete out[k]
      }
      out[key] = v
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
  const names = new Map(Object.entries(guide.references).map(([id, r]) => [r.class?.$class,id]))
  return mapClassIds(guide, key => names.get(key) ?? key)
}
