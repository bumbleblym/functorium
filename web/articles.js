// The page renderers are independent of the browser's interaction state.
import { icon } from './icons.js'
import { prose, numerals, sentence, list, evidenceText, shapeRow, judgementLinks, classLabel, codeBlock, esc, fmt, lawMarkup, domainDetails, referenceText } from './markup.js'
import { operationTitle, compareMethods, operationDetails, provisionGraph } from './atlas.js'
import { catalogue, separators, operations, entries, pairings, structuralLinks, contrasts, sourceRoots, papers, lawCredits, lawAddress, citationTitle, edition, targetLink, pinLink, quotesFor } from './data.js'
import { modelLabel, proposalClaim, supportLabels, proposalDetails, adjunctionDetails } from './hierarchy.js'
import { slotOf, childrenOf } from './model.js'

// The noun stays on the handle when the sheet folds. Its predicate is
// shared by the full heading and the side-by-side comparison.
const capabilities = {
  'class/adjunctions/Data.Functor.Adjunction/Adjunction': [
    'moves a functor across a function arrow',
    'Taking a pair apart gives 2 arguments. The product and function functors are adjoint because you can reverse that change for any function on pairs.',
  ],
  'class/keys/Data.Key/Adjustable': [
    'updates a value at an existing key',
    'On a list, updating the second value leaves the list the same length.',
  ],
  'class/semialign/Data.Align/Align': [
    'adds an empty shape to Semialign',
    'Aligning a list with the empty list leaves every value on the other side.',
  ],
  'class/semigroupoids/Data.Functor.Alt/Alt': [
    'requires associativity of choice',
    'You can choose among 3 lists in either grouping. Both give the same concatenation.',
  ],
  'class/base/Control.Applicative/Alternative': [
    'adds choice and failure to Applicative',
    'Maybe keeps the first available value. Lists keep every result, with an empty list for failure.',
  ],
  'class/base/Control.Applicative/Applicative': [
    'combines independent effects',
    'You can add 2 optional numbers without seeing either value first. The sum is missing if either number is missing.',
  ],
  'class/semigroupoids/Data.Functor.Apply/Apply': [
    'combines effects without needing pure',
    'An IntMap of functions acts on an IntMap of values only at shared keys. Neither map needs a default value.',
  ],
  'class/base/Control.Arrow/Arrow': [
    'lifts functions and acts on pairs',
    'An arrow is a process with an input and an output. It can increment the number in a pair and pass the string through untouched.',
  ],
  'class/base/Control.Arrow/ArrowApply': [
    'lets an input choose the arrow to run',
    'A process can receive a number and a function together and use that function on the number.',
  ],
  'class/base/Control.Arrow/ArrowChoice': [
    'routes inputs by their Either tag',
    'A Left value can go to a function on numbers and a Right value to a function on strings.',
  ],
  'class/base/Control.Arrow/ArrowLoop': [
    'feeds an output back as input',
    'A calculation can use a result it also produces. Lazy evaluation lets the calculation start before that result is known.',
  ],
  'class/base/Control.Arrow/ArrowPlus': [
    'combines arrows as alternatives',
    '2 searches on the same input can contribute results to 1 list.',
  ],
  'class/base/Control.Arrow/ArrowZero': [
    'provides an arrow that always fails',
    'An arrow that returns an optional value can always return Nothing.',
  ],
  'class/base/Data.Bifoldable/Bifoldable': [
    'folds both parameters into 1 result',
    'You can render the number in a pair as text and append the accompanying string.',
  ],
  'class/base/Data.Bifunctor/Bifunctor': [
    'maps both parameters forward',
    'A single map over a pair can take the length of its string and increment its number.',
  ],
  'class/semigroupoids/Data.Functor.Bind/Bind': [
    'lets a result choose the next effect',
    'A list computation can replace each number with the 2 choices of that number and its negative.',
  ],
  'class/base/Data.Bitraversable/Bitraversable': [
    'visits both parameters with 1 effect',
    'A pair of optional values becomes 1 optional pair when both values are present.',
  ],
  'class/base/Control.Category/Category': [
    'adds identities to composition',
    'An identity arrow can run before or after a function without changing its result.',
  ],
  'class/profunctors/Data.Profunctor.Choice/Choice': [
    'acts on 1 branch of Either',
    'An operation on Left values passes every Right value through unchanged.',
  ],
  'class/profunctors/Data.Profunctor.Closed/Closed': [
    'passes 1 input to both sides',
    'If a function returns a number, you can increment its result at every input.',
  ],
  'class/profunctors/Data.Profunctor.Choice/Cochoice': [
    'feeds 1 branch back into the input',
    'An operation can keep returning an intermediate Right value until it produces a final Left value.',
  ],
  'class/comonad/Control.Comonad/Comonad': [
    'reads a value in its surrounding context',
    'On a nonempty list, extraction reads the head. Extension gives each element a view of the suffix starting there.',
  ],
  'class/comonad/Control.Comonad/ComonadApply': [
    'applies functions inside a comonad',
    'In Identity, the single function acts on the single argument. Extracting the result must agree with applying the extracted function.',
  ],
  'class/comonad/Control.Comonad.Env.Class/ComonadEnv': [
    'reads a shared environment',
    'A pair can hold a language setting beside a value. Reading the language leaves the value in place.',
  ],
  'class/comonad/Control.Comonad.Store.Class/ComonadStore': [
    'lets you inspect another position',
    'A store holds a lookup function and a current position. A peek elsewhere leaves that position unchanged.',
  ],
  'class/comonad/Control.Comonad.Traced.Class/ComonadTraced': [
    'reads a value at a relative offset',
    'For a function on strings, an offset is another string. Concatenation combines offsets.',
  ],
  'class/semigroupoids/Data.Functor.Contravariant.Conclude/Conclude': [
    'adds an impossible branch to Decide',
    'When 1 branch takes a value of the empty type Void, every defined input goes to the other branch.',
  ],
  'class/adjunctions/Data.Functor.Contravariant.Adjunction/Adjunction': [
    'exchanges 2 inputs to a relation',
    'A Boolean relation can fix either argument first and turn the other into an input to a predicate.',
  ],
  'class/adjunctions/Data.Functor.Contravariant.Rep/Representable': [
    'expresses a consumer as a function',
    'A predicate consumes a value and produces a Boolean. The result type stays fixed as the input type varies.',
  ],
  'class/base/Data.Functor.Contravariant/Contravariant': [
    'adapts a function’s input',
    'Taking the length of a string turns a test for even numbers into a test for even-length strings.',
  ],
  'class/profunctors/Data.Profunctor.Strong/Costrong': [
    'feeds 1 output of a pair back as input',
    'A component of a pair can supply feedback while the other carries the result.',
  ],
  'class/semialign/Data.Crosswalk/Crosswalk': [
    'can transpose rows of different lengths',
    'On lists, the second column of a short row can be missing. The longer row still contributes its second value.',
  ],
  'class/contravariant/Data.Functor.Contravariant.Divisible/Decidable': [
    'lets a consumer handle either branch',
    'A predicate can test numbers for evenness and another can test strings for emptiness. An Either tag selects the test.',
  ],
  'class/semigroupoids/Data.Functor.Contravariant.Decide/Decide': [
    'routes an input to either of 2 consumers',
    'The Either tag chooses which predicate receives the input. The other predicate need never run.',
  ],
  'class/distributive/Data.Distributive/Distributive': [
    'moves a fixed shape outside a functor',
    'A list of functions becomes 1 function returning a list. Each function sees the same input.',
  ],
  'class/semigroupoids/Data.Functor.Contravariant.Divise/Divise': [
    'splits an input between 2 consumers',
    'A predicate can check the first number of a pair and a second predicate can check the other.',
  ],
  'class/contravariant/Data.Functor.Contravariant.Divisible/Divisible': [
    'adds a consumer that ignores its input',
    'A predicate that always accepts leaves the other test unchanged when the 2 tests are combined.',
  ],
  'class/semigroupoids/Data.Functor.Extend/Extend': [
    'lets each position see its surroundings',
    'On lists, a calculation at each position can read the entire suffix starting there.',
  ],
  'class/witherable/Witherable/Filterable': [
    'can drop values while mapping',
    'A mapping function can keep even numbers and return Nothing for odd ones.',
  ],
  'class/witherable/Witherable/FilterableWithIndex': [
    'can drop values by position',
    'A list filter can keep the even positions, regardless of the values stored there.',
  ],
  'class/base/Data.Foldable/Foldable': [
    'combines elements in order',
    'A fold can turn the numbers in a list into strings and concatenate them in list order.',
  ],
  'class/base/Data.Foldable1/Foldable1': [
    'can fold without an identity element',
    'A nonempty input supplies the first contribution, so an associative operation suffices.',
  ],
  'class/indexed-traversable/Data.Foldable.WithIndex/FoldableWithIndex': [
    'exposes each position during a fold',
    'A fold over text can record each character together with its original offset.',
  ],
  'class/keys/Data.Key/FoldableWithKey': [
    'includes keys in a fold',
    'A fold over a map can inspect each key as well as the value stored there.',
  ],
  'class/keys/Data.Key/FoldableWithKey1': [
    'folds keys without an empty case',
    'A nonempty input supplies the first keyed contribution, so the accumulator needs only a Semigroup.',
  ],
  'class/base/Data.Functor/Functor': [
    'changes values and keeps the structure',
    'Mapping length over an optional string returns an optional number. A missing string stays missing.',
  ],
  'class/indexed-traversable/Data.Functor.WithIndex/FunctorWithIndex': [
    'maps with access to each index',
    'Mapping over a string can attach each character’s original offset to it.',
  ],
  'class/functor-combinators/Data.Functor.Invariant.Internative/Inalt': [
    'tags alternatives in both directions',
    'Producing an Either records the branch taken. Consuming it uses the same tag to choose a branch.',
  ],
  'class/keys/Data.Key/Indexable': [
    'reads a value at a known key',
    'List indices start at 0. Reading beyond the last element can fail.',
  ],
  'class/functor-combinators/Data.Functor.Invariant.Inplicative/Inplicative': [
    'can supply a constant',
    'A wrapped Applicative can use pure to supply a value without taking an input.',
  ],
  'class/functor-combinators/Data.Functor.Invariant.Internative/Inplus': [
    'adds an empty choice to Inalt',
    'The empty alternative produces no value. On the input side, the empty type Void rules out that branch.',
  ],
  'class/functor-combinators/Data.Functor.Invariant.Inplicative/Inply': [
    'pairs values in both directions',
    'A producer can build a pair while a consumer can split it into its 2 fields.',
  ],
  'class/functor-combinators/Data.Functor.Invariant.Internative/Internative': [
    'combines pairing with choice',
    'The class inherits pairing, choice and their units. It introduces no further methods.',
  ],
  'class/invariant/Data.Functor.Invariant/Invariant': [
    'allows a parameter to be read and written',
    'A type that both reads and writes a value needs conversions in both directions.',
  ],
  'Join': [
    'flattens 2 layers into 1',
    'Flattening a list of lists concatenates the inner lists in order.',
  ],
  'class/keys/Data.Key/Zip': [
    'pairs values at matching positions',
    'With lists, the shorter input determines how many pairs survive.',
  ],
  'class/keys/Data.Key/Keyed': [
    'maps with access to each key',
    'A list supplies an offset while a map supplies the key used when storing each value.',
  ],
  'class/keys/Data.Key/Lookup': [
    'reports when a key is missing',
    'List lookup returns Nothing for an index beyond the end.',
  ],
  'class/profunctors/Data.Profunctor.Mapping/Mapping': [
    'lifts a process through any functor',
    'A function on numbers can act inside Maybe while leaving a missing value alone.',
  ],
  'class/base/Control.Monad/Monad': [
    'lets 1 result determine what runs next',
    'A computation can read a number and decide whether to return half of it or fail.',
  ],
  'class/base/Control.Monad.Fail/MonadFail': [
    'handles failed pattern matches in do',
    'When a pattern match fails in a Maybe computation, the whole computation can return Nothing.',
  ],
  'class/base/Control.Monad.Fix/MonadFix': [
    'lets an effect refer to its own result',
    'A lazy computation can produce the start of an infinite list and use its own result for the tail.',
  ],
  'class/base/Control.Monad/MonadPlus': [
    'combines sequencing with choice',
    'A list computation can reject the odd numbers by returning no results for each odd number.',
  ],
  'class/base/Control.Monad.Zip/MonadZip': [
    'pairs matching positions in a monad',
    'With lists, mzip stops at the shorter input. Applicative pairing would produce every combination.',
  ],
  'class/base/Data.Monoid/Monoid': [
    'gives an empty fold a result',
    'The empty string is the identity for concatenation. Appending it changes neither side.',
  ],
  'Monoidal': [
    'expresses Applicative with pairs and a unit',
    'A single effect carrying the unit value can supply any constant. Pairing combines 2 effects.',
  ],
  'class/semigroupoids/Data.Functor.Plus/Plus': [
    'adds an empty choice to Alt',
    'Choosing the empty list on either side of another list leaves that list unchanged.',
  ],
  'class/product-profunctors/Data.Profunctor.Product/ProductProfunctor': [
    'runs 2 processes on a pair',
    '2 functions can transform the 2 components of a pair independently.',
  ],
  'class/profunctors/Data.Profunctor/Profunctor': [
    'adapts inputs and outputs in opposite directions',
    'A numeric function can take a string’s length as input and return its result as text.',
  ],
  'class/semialign/Data.Zip/Repeat': [
    'fills every position with the same value',
    'On lists, repetition gives an infinite list. Taking a finite prefix lets you inspect it.',
  ],
  'class/semialign/Data.Semialign.Indexed/RepeatWithIndex': [
    'computes a value for each position',
    'A list can hold the square of each successive index, starting at 0.',
  ],
  'class/adjunctions/Data.Functor.Rep/Representable': [
    'expresses a functor as a lookup table',
    'A fixed index selects a value. For a function, that index is its argument.',
  ],
  'class/semialign/Data.Align/Semialign': [
    'keeps positions from either input',
    'A list alignment keeps the tail of the longer list. A tag records whether a position came from the left, the right or both.',
  ],
  'class/semialign/Data.Semialign.Indexed/SemialignWithIndex': [
    'labels each position in a union',
    'The combining function sees the output index and which inputs contributed values there.',
  ],
  'class/base/Data.Semigroup/Semigroup': [
    'requires associativity of combination',
    'Appending 3 strings gives the same result whichever 2 neighbours you join first.',
  ],
  'Semigroupal': [
    'expresses Apply by pairing results',
    'A pair of optional values yields an optional pair when both values are present.',
  ],
  'class/semigroupoids/Data.Semigroupoid/Semigroupoid': [
    'composes arrows without requiring identities',
    '2 arrows compose when the first output type matches the second input type.',
  ],
  'class/profunctors/Data.Profunctor.Strong/Strong': [
    'passes 1 part of a pair through unchanged',
    'A process on numbers can act on a number paired with a Boolean and leave the Boolean alone.',
  ],
  'Sum pairing': [
    'records which alternative was chosen',
    'Giving each side its own Either tag lets you recover the source of each result.',
  ],
  'Sum unit': [
    'adds a branch that cannot produce a value',
    'The type Void has no defined values. It can stand for the missing side of a choice.',
  ],
  'class/product-profunctors/Data.Profunctor.Product/SumProfunctor': [
    'runs a different process on each branch',
    'The Either tag chooses the process and marks the corresponding output.',
  ],
  'class/base/Data.Traversable/Traversable': [
    'runs effects and rebuilds the same shape',
    'Validating each value in a list can return the whole list on success or a single failure.',
  ],
  'class/semigroupoids/Data.Semigroup.Traversable/Traversable1': [
    'needs only Apply for its effects',
    'A nonempty input supplies the first effect. The traversal never needs pure to rebuild an empty structure.',
  ],
  'class/indexed-traversable/Data.Traversable.WithIndex/TraversableWithIndex': [
    'lets each effect see its position',
    'A traversal can add each element’s original offset to its value while running an effect.',
  ],
  'class/keys/Data.Key/TraversableWithKey': [
    'lets each effect see its key',
    'On maps, each effect can inspect the original key. The rebuilt map retains those keys.',
  ],
  'class/keys/Data.Key/TraversableWithKey1': [
    'visits at least 1 key',
    'The first key supplies an effect. Apply can combine it with the effects at further keys.',
  ],
  'class/profunctors/Data.Profunctor.Traversing/Traversing': [
    'lifts a process through a traversal',
    'A process that increments 1 number can act on every number in a list.',
  ],
  'class/semialign/Data.Align/Unalign': [
    'splits tagged values by their source',
    'A shared key returns to both maps. A key from just the left or right returns only to that side.',
  ],
  'Unit & join': [
    'expresses Monad by injection and flattening',
    'The unit puts a value into a context. Flattening removes 1 layer of nesting.',
  ],
  'class/semialign/Data.Zip/Unzip': [
    'separates pairs without losing positions',
    'A list of pairs yields 2 lists, each as long as the original.',
  ],
  'class/witherable/Witherable/Witherable': [
    'can drop values during a traversal',
    'A traversal can succeed overall while dropping selected elements. An inner Maybe decides which values survive.',
  ],
  'class/witherable/Witherable/WitherableWithIndex': [
    'can filter by position during a traversal',
    'A traversal can remove the second character of a string by testing its original index.',
  ],
  'class/semialign/Data.Zip/Zip': [
    'keeps positions shared by both inputs',
    '2 lists yield as many pairs as the shorter list has elements.',
  ],
  'class/semialign/Data.Semialign.Indexed/ZipWithIndex': [
    'uses the index at each shared position',
    'A combining function can add 2 list elements and their shared offset.',
  ],
  'class/keys/Data.Key/ZipWithKey': [
    'uses the key at each shared position',
    'A combining function can use the key as well as both values stored there.',
  ],
}

function capability(d) {
  const [action,...rest] = d.description.split(' ')
  return capabilities[d.key]?.[0] ?? 'lets you '+[action.toLowerCase(),...rest].join(' ').split('. ')[0].replace(/\.$/,'')
}
function heading(name,claim) {
  return '<h1><span class="subject">'+classLabel(name)+'</span><span class="claim"> '+esc(claim)+'</span></h1>'
}

function introduction(d) {
  return '<p class="lead">'+esc(capabilities[d.key]?.[1] ?? d.description)+'</p>'
}

// The expressions come from the declaration notes. Each caption should
// still make sense when the code is read as a separate block.
const reassociate = 'The function assoc regroups triples. Its inverse is unassoc.'
const captions = {
  'class/base/Control.Applicative/Applicative': 'The computations are chosen in advance. Effects can still run in order. Application must agree with mapping.',
  'class/base/Control.Arrow/Arrow': reassociate, 'class/base/Control.Arrow/ArrowLoop': reassociate,
  'class/semigroupoids/Data.Functor.Bind/Bind': 'You can supply join instead of bind.',
  'class/semigroupoids/Data.Functor.Contravariant.Conclude/Conclude': 'The laws use route and none. Since Void has no defined values, the other consumer handles every possible input.',
  'class/contravariant/Data.Functor.Contravariant.Divisible/Decidable': 'The laws use route to combine consumers by the tag of an Either. The function assocSum moves the parentheses in a nested Either to the right.',
  'class/semigroupoids/Data.Functor.Contravariant.Divise/Divise': 'In these laws, both sends the same input to each consumer.',
  'class/contravariant/Data.Functor.Contravariant.Divisible/Divisible': 'For predicates, both is conjunction and conquer always returns True.',
  'Join': 'Mapping a function and then flattening the result recovers bind.',
  'class/base/Control.Monad/Monad': 'A variable binding in do notation uses bind. Binding to the identity function recovers join. The declaration in base does not mention Bind.',
  'class/base/Control.Monad.Fail/MonadFail': 'A pattern in do notation can fail and require MonadFail. A plain variable always matches.',
  'Monoidal': 'Mapping a constant over the unit recovers pure. Regrouping pairs and mapping each side lets us recover application.',
  'class/profunctors/Data.Profunctor/Profunctor': 'For functions, dimap transforms the input and the output. A Bifunctor maps both arguments in the same direction.',
  'Semigroupal': 'Here assoc regroups pairs and the second function maps each component. Evaluating the paired function and argument recovers application.',
  'Sum pairing': 'Removing the tags recovers choice.',
  'Sum unit': 'Void has no defined values. Its elimination function changes the result type of the empty branch, recovering zero. This assumes natural choice and zero.',
  'Unit & join': 'Mapping a function and then flattening the result recovers bind.',
}
export function checkArticles(keys) {
  const ids = new Set(keys)
  for (const key of [...Object.keys(capabilities),...Object.keys(captions)])
    if (!ids.has(key)) throw Error('Unknown article key '+key)
  for (const key of ids)
    if (!Object.hasOwn(capabilities,key)) throw Error('Missing article '+key)
}
function annotation(id,text) {
  const code = [...text.matchAll(/`([^`]+)`/g)].map(m=>m[1]).filter(x=>x.includes(' ') && x!=='f a')
  if(!code.length) return '<p class="note">'+fmt(text.replaceAll(' · ', ', '))+'</p>'
  const caption = captions[id] ?? text.replace(/`[^`]+`/g,'the expression below')
  return '<p class="note">'+esc(caption)+'</p><pre>'+esc(code.join('\n'))+'</pre>'
}

function relations(d,proposed) {
  const links=structuralLinks.filter(r=>r.from===d.id||r.to===d.id)
  const rows=[]
  const add=(name,ids)=>rows.push([name,ids])
  if(d.kind === 'class') {
    add(proposed?'Current superclasses':'Superclasses',d.parents)
    add(proposed?'Current subclasses':'Subclasses',childrenOf(d.id))
  }
  for(const [kind,label] of [
    ['equivalence', d.kind === 'presentation'?'Equivalent class':'Equivalent presentation'],
    ['from','Extended by'], ['to','Extends'], ['analogy','Analogies'],
  ]) {
    const matches=links.filter(r=>{
      if(kind==='from'||kind==='to') return r.basis==='extension'&&r[kind]===d.id
      return (r.basis??r.kind)===kind
    })
    if(matches.length) add(label,matches.map(r=>r.from===d.id?r.to:r.from))
  }
  return '<table class="relations"><tbody>'+rows.map(([label,list])=>'<tr><th scope="row">'+label+'</th><td><div class="tags">'+
    (list.length?list.map(id=>tag(id,links.find(r=>r.from===id||r.to===id)?.reason)).join(''):'None in this guide')+'</div></td></tr>').join('')+'</tbody></table>'
}
function presentationSwitch(id) {
  const slot=slotOf(id), form=pairings[slot]
  if(!form)return ''
  const link=structuralLinks.find(r=>r.kind==='equivalence' && r.from===slot)
  return '<div class="forms segment" role="group" aria-label="Presentation">'+[slot,form].map(name=>
    '<button data-go="'+esc(name)+'" aria-pressed="'+(id===name)+'">'+esc(name)+'</button>'
  ).join('')+'</div>'+(id===form?'<p class="note">'+esc(link.reason.replaceAll(' · ', ', '))+'</p>':'')
}
function tag(id,reason=''){return '<button title="'+esc(reason)+'" class="tag" data-go="'+esc(id)+'"><span>'+classLabel(id)+'</span></button>'}
function crumb(d){
 const label=d.paper?'Read the paper':d.kind === 'presentation'?'Based on '+d.mod:d.mod+' '+d.version
 const title=d.paper && esc(d.mod.replaceAll(' · ', ', '))
 const credit=d.paper?' title="'+title+'" aria-label="Read the paper, '+title+'"':''
 return '<div class="crumb"><span class="pkg">'+(d.pkg ?? d.kind)+'</span>'+
   '<a target="_blank" rel="noopener noreferrer" href="'+esc(d.url)+'"'+credit+'><span>'+classLabel(label)+'</span>'+icon('external')+'</a></div>'
}
function defText(d){
 const notes=[d.alt,d.detail,d.paper&&d.mod].filter(Boolean)
 const scope=d.inferred?.length
   ? '<p class="note">Inferred kind scope <code>forall '+d.inferred.map(k=>'{'+esc(k)+'}').join(' ')+'.</code></p>' : ''
 return scope+codeBlock(d.def, 'definition')+notes.map(note=>annotation(d.key,note)).join('')
}
// A presentation can share a graph slot with a class, but it has no
// declaration or instances of its own. Keep that distinction in Gemini.
const sections = [
  { key: 'def', title: 'Minimal definition', presentation: 'Presentation',
    mixed: 'Definition and presentation', icon: 'code', render: defText },
  { key: 'rel', title: 'Relationships', icon: 'orion', render: relations },
  { key: 'laws', title: 'Laws', icon: 'laws', render: lawList },
  { key: 'instances', title: 'Instances', presentation: 'Concrete types',
    mixed: 'Instances and concrete types', icon: 'cube', render: d => instanceList(d) },
  { key: 'example', title: 'Example', icon: 'terminal', render: d => codeBlock(d.example, 'example', d.imp) },
]
// One disclosure per term, even if it has several independent sources.
// Keep the popover in the term's focus order and above scroll containers.
export function reasonsMarkup(reasons) {
  const labels = {restated:'Context',notation:'Notation',formalised:'Formalisation',
    erratum:'Erratum',interpretation:'Interpretation'}
  return reasons.map(r => {
    const label = labels[r.kind]+' — '
    if (r.contents.includes(' = ')) return '<p>'+label+'the source and book use these forms.</p><pre>'+esc(r.contents)+'</pre>'
    return '<p>'+label+esc(numerals(sentence(r.contents)))+'</p>'
  }).join('')
}

function lawText(owner,law) {
  const quotes = quotesFor(owner,law.name)
  const term = '<pre>'+lawMarkup(law)+'</pre>'
  if (!quotes.length) return term
  const label = quotes.length === 1 ? 'Source' : prose.count(quotes.length,'source')
  return '<div class="lawText" data-owner="'+esc(owner)+'" data-law="'+esc(law.name)+'">'+term+
    '<button class="seeQuote" aria-expanded="false" aria-label="Show sources for '+esc(law.name)+'">'+
    label+'</button></div>'
}

export function qualification(wording) {
  const label = {reported:'Is reported to fail at',failsAt:'Fails at',upToLaziness:'Holds up to laziness at'}[wording?.kind]
  if (!label) return ''
  return '<p>The equation '+label.toLowerCase()+' '+wording.contents.map(([n,args]) => '<code>'+esc([n,...args].join(' '))+'</code>').join(', ')+'.</p>'
}

function readingList(id, readings) {
  if (!readings?.length) return ''
  const stating=readings.filter(({entries})=>entries.some(({disposition:d})=>
    d.kind==='written' && lawAddress(d.contents)[0]===id))
  return `<details class="lawSource readings" data-readings="${esc(id)}"><summary>Source readings — `+
    prose.count(readings.length,'location')+' read, '+prose.count(stating.length,'location')+
    ' with laws for '+esc(id)+'</summary></details>'
}

export function readingBody(readings) {
  function address({ kind, contents }) {
    if (kind === 'otherClassDoc') return contents.join('.') + ' · Class'
    if (kind === 'otherMethodDoc') return contents.join('.') + ' · Method'
    if (kind === 'instanceDoc') return contents.join(' · ') + ' · Instance'
    if (kind === 'functionDoc') return contents.join('.') + ' · Function'
    if (kind === 'moduleHeader') return contents + ' · Module header'
    if (kind === 'moduleSection' && contents[1] === 'also') return contents[0] + ' · See also'
    if (kind === 'documentTarget') return citationTitle(contents)
    if (['classTarget','moduleTarget','classDoc'].includes(kind)) return contents
    return contents.join(kind === 'methodDoc' ? '.' : ' · ')
  }
  function label({ kind, contents }) {
    if (kind === 'document') return citationTitle(...contents)
    if (kind === 'citation') return [contents[1], contents[3]].filter(Boolean).join(' · ')
    const [pkg, version, location] = contents
    return address(location) + ' · ' + pkg + ' ' + version
  }
  function detail({ kind, contents }) {
    if (kind === 'written') return lawAddress(contents).join(' — ').replaceAll(' · ',' — ')
    if (kind === 'proposes') return 'Hierarchy proposal'
    if (kind === 'statedType') return 'Type of '+contents.join('.')
    if (kind === 'statedInstance') return 'Instance of '+contents[0]+' for '+contents[1].join(' ')
    const [who, why] = contents
    if (kind === 'refers') return 'See ' + address(who) + '. ' + why
    return (kind === 'outside' ? 'Outside the logic' : 'Omitted') + ' — ' +
      (who === 'InstanceSpecific' ? 'Instance specific' : who === 'QuantifiedHypothesis' ? 'Quantified hypothesis' : who) + '. ' + why
  }
  function note(correction) {
    if (!correction || correction.kind === 'equivalenceSign') return ''
    const label = { restated: 'Context', notation: 'Notation', transcription: 'Transcription', formalised: 'Formalisation' }
    const why = Array.isArray(correction.contents) ? correction.contents[0] : correction.contents
    return `<p>${label[correction.kind] ?? 'Correction'} — ${esc(why ?? correction)}</p>`
  }
  function item({ disposition, correction, reasons, wording, printed }) {
    const [target,why] = disposition.kind === 'refers' ? disposition.contents : []
    const link = target?.kind === 'documentTarget' ? [address(target),edition(target.contents)?.[1] ?? target.contents.url] : target && targetLink(target)
    const at = target?.at ? ', ' + target.at.kind + ' ' + target.at.contents : ''
    const reference = link
      ? `<cite><a href="${esc(link[1])}" target="_blank" rel="noopener noreferrer">${esc((link[0]+at).replaceAll(' · ', ', '))}${icon('external')}</a></cite>. ${esc(numerals(why))}`
      : esc(numerals(detail(disposition)+at).replaceAll(' · ', ', '))
    return `<p>${reference}</p>` + (printed ? '<pre>'+esc(printed)+'</pre>' : '') +
      qualification(wording) + (reasons ? reasonsMarkup(reasons) : note(correction))
  }
  function quotation(entry,previous) {
    const {pin,firstLine,passage} = entry
    if (passage === previous?.passage && firstLine === previous.firstLine && pin === previous.pin) return ''
    const link = pin && pinLink(pin,undefined,firstLine,passage)
    return (link ? '<cite><a href="'+esc(link[1])+'" target="_blank" rel="noopener noreferrer">'+esc(link[0])+icon('external')+'</a></cite>' : '') +
      '<blockquote>'+esc(passage)+'</blockquote>'
  }
  function locator(source) {
    const key = source.kind === 'document' && edition(source.contents[0])
    if (!key) return ''
    const [name,url] = key
    return '<p><a href="' + esc(url) + '" target="_blank" rel="noopener noreferrer">' +
      esc(name.replaceAll(' · ',', ')) + icon('external') + '</a></p>'
  }
  return readings.map(({source,entries}) => '<details><summary>' + esc(label(source)) + '</summary>' +
    (entries.some(e => e.pin) ? '' : locator(source)) +
    (entries.length ? entries.map((entry,i) =>
      quotation(entry,entries[i-1]) + item(entry)).join('') : '<p>No law stated here.</p>') +
    '</details>').join('')
}

// One credit per owned law. Nested transformation laws can appear on
// several pages, but belong to their own set for search coverage.
function searchGaps(credits) {
  return Object.keys(credits).filter(name=>!credits[name].tested)
}
function lawNames(names) {
  return list(names.map(name=>'“'+esc(name.replaceAll(' · ',' — '))+'”'))
}
function searchSummary(missing,total) {
  return 'Bounded search could not instantiate '+prose.count(total,'law','',missing)+'.'
}
function lawList({ id, laws, cases, lawSource: source, credits, readings, pkg, version, section, url }) {
  const coverage = {
    Documented: 'Explicit laws',
    Descriptive: 'Laws from the description',
    Unspecified: 'No explicit laws in the class documentation',
  }
  function citation(s) {
    const target = section ? url.split('#')[0] + '#' + section : url
    const label = (section ? 'Haddock · '+esc(section) : 'Haddock') + ' · ' + esc(pkg) + ' ' + esc(version)
    const excerpt = s.excerpts?.length ? s.excerpts.map(({pin,firstLine,quotationText}) => {
      const [title,href] = pinLink(pin,undefined,firstLine,quotationText)
      return '<a class="excerpt" title="'+esc(title)+'" href="'+esc(href)+'" target="_blank" rel="noopener noreferrer">'+
        esc(quotationText)+'</a><small class="excerptCredit">'+esc(title)+'</small>'
    }).join('\n') : esc(s.passage)
    const exceptions = Object.entries(s.lawless ?? {})
    return `<aside class="lawSource"><b>${coverage[s.coverage]}</b>` +
      `<blockquote>${excerpt}</blockquote>` +
      `<cite>${section ? `<a href="${esc(target)}" target="_blank" rel="noopener">${label}</a>` : label}</cite>` +
      s.notes.map(n => `<p>${esc(numerals(n))}</p>`).join('') +
      (exceptions.length ? '<details><summary>Methods without equations</summary>' +
        exceptions.map(([name,reason]) => `<p><code>${esc(name)}</code> ${esc(reason)}</p>`).join('') +
        '</details>' : '') + '</aside>'
  }
  function badge(info) {
    if (!info) return ''
    if (typeof info === 'string') return `<small>${esc(info)}</small>`
    if (!info.source) return '<small>Documented</small>'
    return `<small>${esc(info.source)} (${esc(info.kind.toLowerCase())})</small>`
  }
  function title(law) {
    const info=credits[law.name]
    const failed=info.carriers.some(c=>c.finding==='Falsified')
    const claim=failed ? 'fails for some instances' : {
      Required:'is required', Convention:'depends on the instance', Qualified:'has exceptions',
      Ideal:'is desirable', Named:'applies to named instances', Refuted:'has a counterexample',
      Conjecture:'is a proposed law',
    }[info.verdict]
    return '<h4><span class="lawName">“'+esc(law.name.replaceAll(' · ',' — '))+'”</span> '+claim+badge(info)+'</h4>'
  }
  function verdict(law, set) {
    const {name} = law
    const info=(set ? lawCredits[set] : credits)?.[name]
    if (!info) return ''
    const rows = set ? catalogue.lawCases.filter(row=>row.law.lawOwner.set===set && row.law.lawName===name)
      : cases.filter(row => lawAddress(row.law)[1] === name)
    const {verdict:scope,named,statement,tested,shapes=[],carriers=[],reports=[]} = info
    const labels = {
      Required:'Every instance must satisfy this equation under its stated assumptions.',
      Convention:'This convention depends on the instance.',
      Qualified:'The claim depends on the instance and its stated qualifications.',
      Ideal:'The source recommends this property without requiring it.',
      Named:'The source makes this claim only for the named instances.',
      Refuted:'A counterexample rules out this equation in general.',
      Conjecture:'Functorium asks whether this extra equation holds.',
    }
    function inputMarkup({domain,code}) {
      return (domain ? '<p>'+esc(domain)+'</p>' : '') +
        (code ? '<pre><code>'+esc(code)+'</code></pre>' : '')
    }
    const example = ({instance,domain,code,left,right,outcome,support,supportId,binds,judgement,scope:trial,result}) => {
      const agrees = outcome==='Agrees'
      const finding = agrees ? {
        Checked:'Both sides agree throughout the tested domain.',
        Sampled:'Both sides agree in this example.',
        Vacuous:'This example has no distinct inputs to compare.',
      }[result] : (binds ?? scope === 'Required') ? 'The verdict is “Law violation”.' : 'This example refutes the equation.'
      const reason = support?.kind==='byQuotation' ? 'The test uses the example in the source.' :
        support ? '<q>'+referenceText(sentence(support.contents))+'</q>' : ''
      return `<li data-support="${esc(supportId)}">The test uses <code>${esc(instance)}</code>. <b>${finding}</b>` + inputMarkup({domain,code}) +
        (trial?.evaluatedInputs ? '<p>'+prose.count(esc(right),'comparison','agree',esc(left))+'.</p>'+domainDetails(trial.axes) :
          `<pre><code>${esc(left)} ${agrees ? '=' : '≠'} ${esc(right)}</code></pre>`) +
        (judgement ? '<p>The generic test gives the verdict “'+esc(judgement.label)+'”. '+esc(numerals(judgement.reason)).replace('calls fail _ = mzero a popular definition.',
          'describes this common definition.</p><pre>fail _ = mzero</pre><p>')+'</p>' : '') +
        (reason ? '<p>'+reason+'</p>' : '')+'</li>'
    }
    const results = carriers.map(({instance,level,finding,sourceRefs}) => {
      const label = {
        Falsified:'Fails',LazyOnly:'Agrees only up to laziness',SampleOnly:'Agrees in the sample',
        GenericAgreement:'Agrees on the tested shapes',Vacuous:'Has no distinct test inputs',
        Untested:'Has no test',Passed:supportLabels[level],
      }[finding]
      const detail = rows.find(t=>t.instance===instance && t.result===level)
      return `<li data-finding="${esc(finding)}">The verdict for <code>${esc(instance)}</code> is “<b>${esc(label)}</b>”.` +
        (detail ? inputMarkup(detail) : '') + judgementLinks(sourceRefs) + '</li>'
    })
    const failures = rows.filter(r => r.outcome === 'Differs')
    const matches = rows.filter(r => r.outcome === 'Agrees')
    const passed = carriers.filter(t=>t.finding==='Passed' && t.level==='Checked')
    const failed = carriers.filter(t=>t.finding==='Falsified').map(t=>t.instance)
    const finding = passed.length||failed.length ? '<p>'+esc(evidenceText(passed.length,failed))+'</p>' : ''
    const [why,equation] = statement?.replace('A pairing preserves a point when pairing two pointed values points to their pair.',
      'A point inserts a value into a context, as pure does for Maybe. Pairing 2 inserted values should give the same result as inserting their pair.').split('simplifies to ') ?? []
    const rationale = why ? '<p>'+esc(numerals(sentence(why+(equation?'has this simpler form':''))))+'</p>'+
      (equation?'<pre>'+esc(equation.replace(/\.$/,''))+'</pre>':'') : ''
    return `<div class="verdict" data-verdict="${scope}" data-assessment="${esc(name)}">${labels[scope]}` +
      (named ? '<p>The source names ' + list(named.map(n => '<code>'+esc(n)+'</code>')) + '.</p>' : '') +
      rationale + finding + lawText(set ?? id,law) +
      (reports.length ? '<ul class="reports">'+reports.map(({instance,status}) =>
        '<li>The status for <code>'+esc(instance)+'</code>'+(pkg?' in '+esc(pkg)+' '+esc(version):'')+' is “<b>'+esc(status)+'</b>”.</li>').join('')+'</ul>' : '') +
      (results.length ? '<ul class="carrierResults">'+results.join('')+'</ul>' : '') +
      (failures.length ? '<ul>' + failures.map(example).join('') + '</ul>' : '') +
      (tested == null ? '' : '<p class="tested">Bounded search covered ' +
        (!set && entries[id]?prose.count(entries[id].instances.length,'instance declaration','',tested):prose.count(tested,'carrier'))+'.</p>') +
      (shapes.length ? '<details><summary>Counts, shapes and position maps ('+prose.count(shapes.length,'domain')+')</summary>'+
        '<p>Each input position has its own label. For lists, those labels distinguish the first element from the second, even if they have equal values. A bind continuation chooses an inner shape for each label. Bounds apply to the whole input tree.</p><ul>'+
        shapes.map(shapeRow).join('')+'</ul></details>' : '') +
      (matches.length ? '<details><summary>'+prose.count(matches.length,'matching example')+
        '</summary><ul>' + matches.map(example).join('') + '</ul></details>' : '') + '</div>'
  }
  const missing=searchGaps(credits)
  const summary=missing.length ? '<details class="searchGaps"><summary>'+searchSummary(missing.length,laws.length)+
    '</summary><p>'+lawNames(missing)+'</p></details>' : ''
  return summary+laws.map(([law, sets]) =>
    '<div class="law">'+title(law) + verdict(law) +
    sets.map(([id,conditions]) => `<details><summary>${esc(id)}</summary>` +
      conditions.map(l => verdict(l,id)).join('') + '</details>').join('') + '</div>').join('') +
    (source ? citation(source) : '') + readingList(id,readings)
}
function instanceList({instances,cases,credits}) {
 const rows = instances.map(([name,description]) => {
   const broken = cases.filter(row => row.outcome === 'Differs' && (row.instance === name || (!row.supportId && name.endsWith(' => '+row.instance))))
   return [name, [description && esc(description),...new Set(broken.map(row => {
     const law = lawAddress(row.law)[1]
     return ((row.binds ?? credits[law].verdict === 'Required') ? 'This instance breaks ' : 'This instance is a counterexample to ') + esc(law.replaceAll(' · ',' — '))+'.'
   }))].filter(Boolean).join(' ')]
 })
 const annotated = rows.filter(([, description]) => description)
 const remaining = rows.filter(([, description]) => !description)
 const examples = annotated.map(([name, description]) =>
   `<div class="instance"><b>${esc(name)}</b><span>${description}</span></div>`).join('')
 if (!remaining.length) return examples
 const rest = remaining.map(([name]) => `<li><code>${esc(name)}</code></li>`).join('')
 return examples + `<details class="otherInstances"><summary>${prose.count(remaining.length,examples?'more instance':'instance')}</summary><ul>${rest}</ul></details>`
}
function sectionTitle(section, first, second = first) {
  if (!section.presentation) return section.title
  if (first.kind !== second.kind) return section.mixed
  return first.kind === 'presentation' ? section.presentation : section.title
}
export function orionTitle(state) {
  return state.operation ? operations.get(state.operation).name : state.focused ? state.selected : 'Class hierarchy'
}
export function orionArticle(state,lastOperation,previous=new Map()) {
  if (!state.focused) {
    const name = orionTitle(state)
    const claim = state.operation ? operationTitle(state.operation).slice(name.length+1) :
      state.layer==='proposed' ? 'shows how the proposed requirements would change' : 'shows what each class requires'
    const details = state.operation ? operationDetails(state.operation,true) :
      `<div class="hero"><p class="lead">${state.layer==='proposed' ? 'The proposed hierarchy separates new requirements from those in the libraries.' : 'A solid arrow points from a superclass to the class that needs it.'}</p>
       <p>For example, Monad requires Applicative. Select a class to see its prerequisites, operations and laws.</p>
       ${state.layer==='proposed' ? '<details><summary>How proposed classes are named</summary><p>Names describe a capability without a Functor suffix. Zip starts each name in the pairing family. Shape ends each position bound. TotalLookup promises a value at every key. Indexable keeps its meaning from keys, where a missing key can fail.</p></details>' : ''}</div>
       <h2>Classes supply operations in Atlas</h2>
       <button class="tag" data-inspect="${esc(lastOperation)}">View providers of ${esc(operations.get(lastOperation).name)}</button>`
    return `<header class="classHead"><div class="nameRow">${heading(name,claim)}</div></header>
      <div class="detailBody" tabindex="0" role="region" aria-label="${esc(name)}">${details}</div>`
  }
  const d = entries[state.selected]
  if (!d) {
    const id=state.selected
    const slot=catalogue.atlas.parallel.slots[id]
    const article=slot && {id,credits:lawCredits[id],
      cases:catalogue.lawCases.filter(t=>lawAddress(t.law)[0]===id),
      laws:catalogue.lawSets.find(s=>s.id===id).conditions.map(l=>[l,[]])}
    const terms=slot && '<details open data-section="laws"><summary><h2>Laws</h2></summary>'+
      '<div class="secBody" id="sec-laws">'+lawList(article)+'</div></details>'
    return `<header class="classHead"><div class="nameRow">${heading(id,proposalClaim(id))}</div></header>
      <div class="detailBody" tabindex="0" role="region" aria-label="Proposal for ${esc(state.selected)}">
      ${state.layer==='current' ? '<p>This class appears only in the proposed hierarchy.</p><button class="tag" data-layer="proposed">Show proposal</button>' : ''}
      ${proposalDetails(state.selected,terms)}</div>`
  }
  const rows = sections.map(section => {
    const { key, render } = section
    const open = previous.get(key) ?? ['def', 'rel', 'example'].includes(key)
    const count = Array.isArray(d[key]) ? `<b>${d[key].length}</b>` : ''
    return `<details data-section="${key}"${open ? ' open' : ''}>
      <summary><h2>${sectionTitle(section, d)}${count}</h2></summary>
      <div id="sec-${key}" class="secBody">${render(d,state.layer==='proposed')}</div>
    </details>`
  })
  return `<header class="classHead">
    <div class="nameRow">
      ${heading(d.id,capability(d))}
      <button class="outline" id="pairNow" aria-label="Compare ${esc(d.id)}">${icon('compare')}<span>Compare</span></button>
    </div>
    ${crumb(d)}
  </header>
  <div class="detailBody" tabindex="0" role="region" aria-label="Details for ${esc(d.id)}">
    <div class="hero">${introduction(d)}${presentationSwitch(d.id)}</div>
    ${state.layer==='proposed' ? proposalDetails(slotOf(d.id)) : adjunctionDetails(d.id)}
    ${d.kind === 'class' ? provisionGraph(d.id) : ''}
    ${rows.join('')}
  </div>`
}
function comparisonTitle(a,b) {
  for(const [x,y] of [[a,b],[b,a]]) {
    if(pairings[x]===y) return y+' expresses the same operations as '+x
    if(entries[y].parents.includes(x)) return y+' requires '+x
  }
  const common=entries[a].parents.filter(id=>entries[b].parents.includes(id))
  if(common.length)return a+' and '+b+' both require '+list(common)
  return a+' '+capability(entries[a])+', while '+b+' '+capability(entries[b])
}
function overview(a,b){
  const match=contrasts.find(([x,y])=>x===a&&y===b||x===b&&y===a)
  if(match) {
    const [x,y,text]=match
    const conversions = {
      Apply:'Applying functions and pairing results determine each other.',
      Applicative:'A pair and a unit recover both application and pure.',
      Bind:'Flattening a nested result and binding a computation determine each other.',
    }
    if(pairings[x]===y && conversions[x]) {
      const code = [...text.matchAll(/`([^`]+)`/g)].map(m=>m[1])
      return conversions[x]+'<pre>'+esc(code.join('\n'))+'</pre>'
    }
    return fmt(text.replaceAll(' · ', ', '))
  }
  for(const [x,y] of [[a,b],[b,a]]) {
    if(entries[y].parents.includes(x))return esc(y+' '+capability(entries[y])+'. '+x+' '+capability(entries[x])+'.')
  }
  return esc(a+' and '+b+' have no direct superclass relationship. Compare their methods and the constraints on their instances.')
}
function pick(id,slot){
 return '<div class="pickWrap"><button class="pick" data-pick="'+slot+'" aria-label="Change '+(slot==='a'?'left':'right')+' '+entries[id].kind+', '+esc(id)+'"><span>'+classLabel(id)+'</span>'+icon('down')+'</button><button class="iconBtn" title="Locate '+esc(id)+' in Orion" aria-label="Locate '+esc(id)+' in Orion" data-go="'+esc(id)+'">'+icon('orion')+'</button></div>';
}
export function showGap({from,to,head,missing,models,notCompared}) {
   return '<div class="contextGap">'+(models.length?'<strong>Confirmed separator</strong>':'')+
     '<pre>'+esc(from)+'\n'+esc(to)+'</pre><p>For <code>'+esc(head.join(' '))+
     '</code>'+(notCompared?', the comparison skips this pair ('+esc(notCompared)+').':
       ', the first context does not supply <code>'+esc(missing.join(', '))+'</code>.')+'</p>'+
     models.map(m=>'<p><code>'+esc(modelLabel(m.model))+'</code> has evidence level “'+esc(m.level)+'”. '+esc(numerals(m.reason))+
       '</p><details><summary>Evidence reference</summary><code>'+esc(m.id)+'</code></details>').join('')+'</div>'
 }

export function compareContexts(a,b) {
 const groups = [[a,b],[b,a]].map(([from,to])=>({from,to,rows:separators(from,to)}))
 const confirmed = groups.flatMap(g=>g.rows.filter(r=>r.models.length))
 const details = groups.flatMap(({from,to,rows})=>[false,true].map(skipped=>{
   const candidates = rows.filter(r=>!r.models.length && !!r.notCompared===skipped)
   if (!candidates.length) return ''
   return '<details '+(skipped?'data-skipped="1" ':'')+'data-gap-from="'+esc(from)+'" data-gap-to="'+esc(to)+'"><summary>'+esc(from)+(skipped?' / ':' without ')+esc(to)+' ('+
     (skipped?prose.count(candidates.length,'head')+' not compared':prose.count(candidates.length,'candidate'))+')</summary></details>'
 })).join('')
 if (!confirmed.length && !details) return ''
 return '<section class="contextGaps"><h2>'+(confirmed.length?'These instance constraints differ':'Some instance constraints need closer inspection')+'</h2>'+
   '<p>An instance context lists the constraints before the double arrow. For example, a pair may need a Semigroup for Apply and a Monoid for Applicative. A concrete type that can meet the first requirement without meeting the other confirms the difference.</p>'+
   confirmed.map(showGap).join('')+
   '<p>Functorium matches the type variables in both declarations and follows declared superclasses. The comparison omits instance resolution and quantified constraints.</p>'+
   details+'</section>'
}

export function geminiArticle(a,b){
 const data=[entries[a],entries[b]]
 return '<div class="geminiInner"><div class="geminiTitle"><h1>'+esc(comparisonTitle(a,b))+'</h1><button class="outline" id="goBack">'+icon('orion')+'Orion</button></div>'+
 '<div class="suggestions">'+contrasts.slice(1,6).map(([l,r])=>'<button data-pair="'+l+','+r+'" class="'+(a===l&&b===r?'on':'')+'">'+l+' <span>/</span> '+r+'</button>').join('')+'</div>'+
 '<div class="pickRow">'+pick(a,'a')+'<button class="iconBtn" id="swap" title="Swap sides" aria-label="Swap sides">'+icon('swap')+'</button>'+pick(b,'b')+'</div>'+
 '<div class="contrast">'+overview(a,b)+'</div>'+compareMethods(a,b)+compareContexts(a,b)+'<div class="cRow intro">'+data.map(d=>'<div class="col">'+crumb(d)+introduction(d)+'</div>').join('')+'</div>'+
 sections.map(section => `<section class="cSection">
   <h2>${icon(section.icon)}${sectionTitle(section, ...data)}</h2>
   <div class="cRow">${data.map(d => `<div class="col">${section.render(d)}</div>`).join('')}</div>
 </section>`).join('')+
 '</div>';
}

export function branchMenu(groups) {
    return '<button data-branch="">Fit all</button>'+[...groups].map(([name,{signatures}])=>
      '<div><button data-branch="'+esc(name)+'">'+esc(name)+'</button>'+
      '<details><summary aria-label="Signatures in '+esc(name)+'">'+prose.count(signatures.length,'type')+'</summary>'+
      signatures.map(b=>'<pre>'+esc(b.signature)+'</pre><p>'+list(b.methods.map(esc))+'</p>').join('')+
      '</details></div>').join('')
}

function searchGuide(){
  const groups=Object.values(entries).map(d=>d.credits).concat(catalogue.lawSets.map(s=>lawCredits[s.id]))
  const total=groups.reduce((n,credits)=>n+Object.keys(credits).length,0)
  const missing=groups.reduce((n,credits)=>n+searchGaps(credits).length,0)
  // A law set need not have an article of its own.
  const sets=catalogue.lawSets.map(({id})=>{
    const names=searchGaps(lawCredits[id])
    return names.length ? '<p data-law-set="'+esc(id)+'"><b>'+esc(id)+'</b> — '+
      lawNames(names)+'</p>' : ''
  }).join('')
  return '<details class="lawSource"><summary>'+searchSummary(missing,total)+'</summary>'+
    '<p>The search covers eligible class and proposal laws. It needs a supported law signature, a matching instance and inputs it can generate. A law can still have examples, proofs or checks on shapes. Open Laws on a class or presentation to see its coverage.</p>'+
    (sets?'<p>These laws in separate law sets had no instance trial.</p>'+sets:'')+'</details>'
}

export function guideArticle(){
 return '<div class="modalTop">'+icon('book')+'<h2>Orion shows what each class requires</h2><button data-close class="iconBtn" aria-label="Close guide">'+icon('close')+'</button></div>'+
 '<div class="modalBody"><p><b>Solid arrows</b> point from a declared Haskell superclass to the class that requires it. Select a node to trace every prerequisite. Choose Clear focus, click the background or press Esc to see the whole page. Inspect reopens the last operation and highlights its providers.</p>'+
 '<p><b>Dashed arrows</b> show conceptual extensions. For example, compatible bind can be extended with pure, but Bind is not a superclass of Monad. Analogies appear in Relationships. The atlas lists the classes that provide each operation and unit.</p>'+
 '<h3>Proposals keep the same positions</h3><p>Switch layers without moving the classes. Choose a class to inspect each arrow and its previous level. Dimmed, struck-through names are proposed removals. Optics arrows mean “works as”.</p>'+
 '<p>Short dashes mark proposals. Longer dashes mark shared operation types, alternating dashes mark mapped laws, and heavy lines mark support for a named interpretation. An example can disprove agreement in another model.</p>'+
 '<h3>Frontier traces findings to their evidence</h3><p>Start with a type that supplies the operations, called a carrier. For instance, lists support both pairing and choice. Travel upwards to compare methods with the same type. Select the lift or the star path to jump. A Reproduces badge links to a source that already states the result. Related work covers part of it. A checked result applies to the displayed inputs. An argued result has a reasoned explanation. It has neither a check nor a proof. Open a finding’s level number to share it. Errata pairs the readings with their corrections, and Bifrost places open questions beside the milestones they await. Milestone dates use UTC.</p>'+
 '<h3>Atlas groups operations by type</h3><p>A slice groups operations with a common type pattern, such as combining 2 inputs. Choose a slice from the menu. A solid underline on the cube marks a supplied operation. A dotted underline marks a unit alone. Select an operation to highlight its providers in Orion. Matching types can have different implementations.</p>'+
 '<h3>Classes belong to pages and libraries</h3><p>Pages group classes by the kind of their parameter. Branches frame operation families, including inherited methods. Highlighted labels are members. Outlines mark their prerequisites. Use Libraries to filter the Haskell hierarchy by package. Faint dashed outlines mark filtered classes. A selected path keeps its prerequisites visible across packages.</p>'+
 '<h3>2 interfaces can describe the same class</h3><p>A presentation expresses a class through other operations. For example, pairing and a unit express Applicative. Switch presentations in the details panel. A ≃ label marks a presentation sharing its class’s position. The arrows always refer to the named class. Search and Gemini include both forms and classes.</p>'+
 '<h3>The URL keeps your selection</h3><p>Drag to pan, scroll or pinch to zoom. Select the zoom percentage to return to the selected class. Press <kbd>0</kbd> to fit, <kbd>/</kbd> to search or <kbd>Esc</kbd> to close a panel. Share the URL to include your selection and filters.</p>'+
 '<h3>Each law points to its source</h3><p>Each module name opens its own Haddock documentation. Definitions show 1 minimal implementation path with alternatives below it. Presentations are derived interfaces. A structural law describes 1 operation. A coherence law asks 2 ways of doing something to agree. Equality means equal results on every input. Examples show expected results in GHCi.</p>'+
 searchGuide()+'<div class="sources">'+Object.values(sourceRoots).map(v=>'<a target="_blank" rel="noopener noreferrer" href="https://hackage-content.haskell.org/package/'+v+'">'+v+icon('external')+'</a>').join('')+papers.map(p=>'<a target="_blank" rel="noopener noreferrer" href="'+esc(p.url)+'">'+esc(p.title)+icon('external')+'</a>').join('')+'</div></div>';
}
