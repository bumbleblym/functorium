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
    const node={title,depth:marks.length,body:[],children:[]}
    stack.at(-1).children.push(node)
    stack.push(node)
  }
  const [root,...others]=stack[0].children
  const points=root?.body.flatMap(p=>/^\*\*(.+?)\.\*\*/.exec(p)?.slice(1)??[])
  if (others.length || !points?.length || !root.children.length) throw Error('Missing Structure')
  for (const branch of root.children) {
    if (branch.children.length!==points.length || points.some((point,i)=>
        !branch.children[i].title.startsWith(point+' in ')))
      throw Error('Apply every point of Structure in order in '+branch.title)
  }
  return root
}

function section({title,depth,body,children}) {
  const id=title.toLowerCase().replaceAll(' ','-')
  const paragraphs=body.map(p=>{
    const role=p.startsWith('In [')?'neighbours':p.startsWith('[')?'index':''
    return '<p'+(role?' class="'+role+'"':'')+'>'+inline(p)+'</p>'
  })
  return `<section id="${id}" aria-labelledby="heading-${id}">
<h${depth+1} id="heading-${id}">${title}</h${depth+1}>
${[...paragraphs,...children.map(section)].join('\n')}
</section>`
}

export function polaris(source) {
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
${section(structure(source))}
<a href="#structure">Back to Structure ↑</a>
</main></body></html>\n`
}
