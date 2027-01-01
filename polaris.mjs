// Build the reading as static, nested sections. The authoring subset is
// headings, paragraphs, emphasis, code and links, with plain heading names.
function inline(text) {
  return text.replaceAll('&','&amp;').replaceAll('<','&lt;').replaceAll('>','&gt;')
    .replace(/\*\*([^*]+)\*\*/g,'<strong>$1</strong>')
    .replace(/`([^`]+)`/g,'<code>$1</code>')
    .replace(/\[([^\]]+)\]\(([^)]+)\)/g,(_,label,href)=>{
      if (!/^(?:[A-Z]+\.md)?#[a-z0-9-]+$/.test(href)) throw Error('Unexpected reading link '+href)
      const base=href.startsWith('#')?'':'https://github.com/bumbleblym/functorium/blob/main/'
      return '<a href="'+base+href+'">'+label+'</a>'
    })
}

function structure(source) {
  const stack=[{children:[]}]
  const anchors=new Set()
  for (const block of source.trim().split(/\n\s*\n/)) {
    const heading=/^(#{1,3}) ([a-zA-Z0-9 ]+)$/.exec(block)
    if (!heading) {
      if (block.startsWith('#') || stack.length===1) throw Error('Unexpected section '+block)
      stack.at(-1).body.push(block.replaceAll('\n',' '))
      continue
    }
    const [,marks,title]=heading
    if (marks.length>=stack.length+1) throw Error('Skipped heading depth at '+title)
    stack.length=marks.length
    const id=title.toLowerCase().replaceAll(' ','-')
    if(anchors.has(id)) throw Error('Duplicate section '+id)
    anchors.add(id)
    const node={id,title,depth:marks.length,body:[],children:[]}
    stack.at(-1).children.push(node)
    stack.push(node)
  }
  const [root,...others]=stack[0].children
  if(!root||others.length) throw Error('Expected one root heading')
  return root
}

function section({id,title,depth,body,children}) {
  const paragraphs=body.map(p=>{
    if (/^`[^`]+`$/.test(p)) return '<pre>'+inline(p)+'</pre>'
    const role=p.startsWith('[') ? (p.includes(' › ')?'breadcrumb':'index') : ''
    return '<p'+(role?' class="'+role+'"':'')+'>'+inline(p)+'</p>'
  })
  return `<section id="${id}" aria-labelledby="heading-${id}">
<h${depth+1} id="heading-${id}">${title}</h${depth+1}>
${[...paragraphs,...children.map(section)].join('\n')}
</section>`
}

export function polaris(source) {
  const root=structure(source)
  return `<!doctype html>
<html lang="en"><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Polaris · Philosophy · Functorium</title>
<script src="appearance.js"></script>
<link rel="icon" href="mark.svg">
<link rel="stylesheet" href="style.css">
<link rel="stylesheet" href="polaris.css">
</head>
<body class="polarisPage">
<header><a class="brand" href="./"><img src="mark.svg" width="32" alt="">Functorium</a><a href="./#frontier=mondrian">← Frontier</a></header>
<main>
<h1><span aria-hidden="true">✧</span> Polaris</h1>
<p class="subtitle">Philosophy</p>
${section(root)}
<a href="#${root.id}">Back to ${root.title} ↑</a>
</main></body></html>\n`
}
