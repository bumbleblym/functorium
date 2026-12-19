"use strict";
const pairings = {
  Apply:'Semigroupal', Applicative:'Monoidal', Alt:'Sum pairing', Plus:'Sum unit', Bind:'Join', Monad:'Unit & join'
};
const correspond = [
 ['Apply','Applicative','Add pure to compatible application.'],
 ['Bind','Monad','Add pure to compatible bind.'],
 ['Plus','Alternative','Supply compatible applicative structure.'],
 ['Alt','Alternative','Choice agrees when both instances are compatible.'],
 ['Semigroupoid','Category','Add identity arrows.'],
 ['Extend','Comonad','Add extract to compatible extension.'],
 ['Divise','Divisible','Add the neutral consumer conquer.'],
 ['Conclude','Decidable','Supply compatible Divisible operations.'],
 ['Decide','Decidable','Choice agrees when both instances are compatible.'],
 ['Semigroupal','Monoidal','Add unit to pairing.'],
 ['Sum pairing','Sum unit','Add the empty branch.'],
 ['Join','Unit & join','Add the unit transformation.'],
 ...Object.entries(pairings).map(([k,v])=>[k,v,'An equivalent presentation of '+k+'.'])
];
const views = [
 {title:'Core hierarchy',start:'Applicative',hint:'Effects, choice and algebra',w:900,h:610,
  std:{
    Semigroup:[98,95], Monoid:[98,239],Functor:[450,57], Foldable:[800,95],Traversable:[800,239],
    Applicative:[450,207], Alternative:[295,365], Monad:[598,365], MonadPlus:[387,526],MonadFail:[713,526]
  },
  fine:{
    Semigroup:[95,48],Functor:[450,48],Foldable:[805,48],
    Monoid:[95,176],Alt:[272,176],Apply:[628,176],Traversable:[805,176],
    Plus:[233,305],Applicative:[450,305],Bind:[667,305],
    Alternative:[262,434],Monad:[571,434],
    MonadPlus:[369,562],MonadFail:[687,562]
  }
 },
 {title:'Monoidal forms',start:'Monoidal',hint:'Products, sums and composition',w:900,h:610,
  std:{Functor:[450,46],Applicative:[310,207],Monoidal:[600,207],Alternative:[108,377],Monad:[310,377],'Unit & join':[600,377],MonadPlus:[210,548]},
  fine:{Apply:[115,70],Alt:[447,70],Bind:[779,70],
    Semigroupal:[115,220],'Sum pairing':[447,220],Join:[779,220],
    Monoidal:[115,380],'Sum unit':[447,380],'Unit & join':[779,380],
    Applicative:[115,535],Plus:[447,535],Monad:[779,535]},
  custom:true
 },
 {title:'Folds & traversal',start:'Traversable',hint:'One or two type parameters',w:900,h:560,
  std:{Functor:[375,80],Foldable:[142,80],Foldable1:[107,268],Traversable:[302,268],
    Bifunctor:[563,268],Bifoldable:[778,268],Bitraversable:[670,469]},
  fine:{Functor:[375,80],Foldable:[142,80],Foldable1:[107,268],Traversable:[302,268],Traversable1:[200,469],
    Bifunctor:[563,268],Bifoldable:[778,268],Bitraversable:[670,469]}},
 {title:'Monads & comonads',start:'Monad',hint:'Sequencing, fixed points and context',w:900,h:600,
  std:{Functor:[447,63],Applicative:[368,206],Comonad:[701,206],Alternative:[145,360],Monad:[461,360],
    MonadPlus:[215,518],MonadFail:[401,518],MonadFix:[586,518],MonadZip:[771,518]},
  fine:{Functor:[437,48],Apply:[537,173],Applicative:[316,173],Bind:[537,298],Extend:[742,173],Comonad:[742,298],
    Alternative:[124,298],Monad:[402,423],MonadPlus:[191,550],MonadFail:[380,550],MonadFix:[570,550],MonadZip:[760,550]}},
 {title:'Arrows & categories',start:'Arrow',hint:'Composition, routing and feedback',w:900,h:600,
  std:{Category:[450,74],Arrow:[450,222],ArrowZero:[155,370],ArrowChoice:[355,370],ArrowApply:[555,370],ArrowLoop:[755,370],ArrowPlus:[155,514]},
  fine:{Semigroupoid:[450,49],Category:[450,172],Arrow:[450,299],ArrowZero:[155,426],ArrowChoice:[355,426],ArrowApply:[555,426],ArrowLoop:[755,426],ArrowPlus:[155,550]}},
 {title:'Variance',start:'Contravariant',hint:'Contravariant functors and profunctors',w:900,h:560,
  std:{Functor:[195,100],Bifunctor:[195,280],Profunctor:[195,460],Contravariant:[599,100],Divisible:[599,280],Decidable:[599,460]},
  fine:{Functor:[128,82],Bifunctor:[128,271],Profunctor:[128,468],Contravariant:[561,82],
    Divise:[355,271],Divisible:[561,271],Decide:[763,271],Conclude:[763,468],Decidable:[561,468]}}
];
const defaults = {Apply:'Applicative',Bind:'Monad',Alt:'Alternative',Plus:'Alternative',Semigroupal:'Monoidal',
  'Sum pairing':'Alternative','Sum unit':'Alternative',Join:'Unit & join',Extend:'Comonad',Semigroupoid:'Category',
  Traversable1:'Traversable',Divise:'Divisible',Decide:'Decidable',Conclude:'Decidable'};
function edgesFor(idx,fine){
  const view=views[idx],coords=fine?view.fine:view.std,edges=[];
  for(const [id,pt] of Object.entries(coords)){
    for(const p of entries[id].parents) if(coords[p]) edges.push([p,id,'Declared superclass']);
  }
  for(let [a,b,reason] of correspond) {
    if(!coords[a]||!coords[b]) continue;
    if((a==='Alt'&&coords.Plus)||(a==='Decide'&&coords.Conclude))continue;
    if(view.custom&&fine&&Object.keys(pairings).includes(a)&&Object.keys(pairings).includes(b))continue;
    if(view.custom&&fine&&coords[a][1]>coords[b][1]) [a,b]=[b,a];
    edges.push([a,b,reason,true]);
  }
  return view.custom&&fine?edges.filter(e=>e[3]):edges;
}
const tones={violet:'Application',blue:'Algebra',amber:'Choice',mint:'Traversal',rose:'Sequencing'};
function nodeW(name){return Math.max(142, name.length*10.35+30, entries[name].op.length*8.4+30)}
const nodeH=64;
function wirePath(a,b,coords,idx,fine,narrow=false){
  let [x,y]=coords[a], [u,v]=coords[b],p=x,q=u;
  if(y===v){
    let sign=Math.sign(u-x);
    if(idx===1&&fine){
      return 'M'+x+','+(y-32)+' C'+x+','+(y-85)+' '+u+','+(y-85)+' '+u+','+(v-33);
    }
    return 'M'+(x+sign*nodeW(a)/2)+','+y+' H'+(u-sign*(nodeW(b)/2+1));
  }
  if(narrow){
    if(idx===0&&fine&&a==='Functor'&&(b==='Alt'||b==='Apply')){
      const sign=b==='Alt'?-1:1;
      return 'M'+(243+21*sign)+',78 C'+(243+69*sign)+',105 '+(243+49*sign)+',234 '+(243+90*sign)+',255';
    }
    if(idx===3&&fine&&a==='Functor'&&b==='Comonad')return 'M305,42 C478,42 488,80 488,218 Q488,277 485,277';
    if(idx===3&&fine&&a==='Applicative'&&b==='Monad')return 'M142,193 C172,224 144,334 182,361';
    if((idx===3&&b==='MonadZip')||(idx===4&&b==='ArrowLoop')){
      return 'M'+(x+39)+','+(y+32)+' C326,'+(y+57)+' 327,'+(y+70)+' 327,'+(v-33);
    }
  }
  if(!narrow&&idx===0&&a==='Functor'&&b==='Traversable'){
    return fine?'M521,48 C660,48 726,82 780,143':'M521,57 C672,57 597,239 726,239';
  }
  if(idx===3&&fine&&a==='Functor'&&b==='Comonad'){
    return 'M'+(x+71)+','+y+' C868,'+y+' 881,100 881,212 Q881,298 '+(u+nodeW(b)/2+1)+',298';
  }
  if(idx===3&&fine&&a==='Applicative'&&b==='Monad'){
    p+=18;q-=17;
  } else {
    p+=Math.sign(u-x)*Math.min(31,Math.abs(u-x)*.16);
    q-=Math.sign(u-x)*Math.min(25,Math.abs(u-x)*.13);
  }
  y+=nodeH/2;v-=nodeH/2+1;
  const k=(v-y)*.55;
  return 'M'+p+','+y+' C'+p+','+(y+k)+' '+q+','+(v-k)+' '+q+','+v;
}

// Narrow screens use additional ranks instead of shrinking a wide hierarchy.
const narrowMaps = [
  {h:620, std:{Semigroup:[81,49],Functor:[243,49],Foldable:[405,49],Monoid:[81,181],Applicative:[243,181],Traversable:[405,181],Alternative:[137,350],Monad:[346,350],MonadPlus:[167,523],MonadFail:[377,523]},
   fine:{Semigroup:[81,46],Functor:[243,46],Foldable:[405,46],Monoid:[81,151],Traversable:[405,151],Alt:[81,256],Apply:[405,256],Plus:[81,361],Applicative:[243,361],Bind:[405,361],Alternative:[137,466],Monad:[339,466],MonadPlus:[178,571],MonadFail:[377,571]}},
  {h:610, std:{Functor:[220,46],Applicative:[178,190],Monoidal:[372,190],Alternative:[82,365],Monad:[243,365],'Unit & join':[405,365],MonadPlus:[159,535]},
   fine:{Apply:[81,70],Alt:[243,70],Bind:[405,70],Semigroupal:[81,220],'Sum pairing':[243,220],Join:[405,220],Monoidal:[81,380],'Sum unit':[243,380],'Unit & join':[405,380],Applicative:[81,535],Plus:[243,535],Monad:[405,535]}},
  {h:590,std:{Foldable:[83,55],Functor:[334,55],Foldable1:[85,199],Traversable:[250,199],Bifunctor:[385,328],Bifoldable:[181,328],Bitraversable:[286,501]},
   fine:{Foldable:[83,55],Functor:[332,55],Foldable1:[85,195],Traversable:[250,195],Bifunctor:[390,310],Bifoldable:[201,394],Bitraversable:[300,536],Traversable1:[88,310]}},
  {h:704,std:{Functor:[243,44],Applicative:[155,181],Comonad:[360,181],Alternative:[82,325],Monad:[310,325],MonadPlus:[81,480],MonadFail:[243,480],MonadFix:[405,480],MonadZip:[328,619]},
   fine:{Functor:[234,42],Apply:[243,161],Applicative:[81,161],Bind:[243,277],Extend:[402,161],Comonad:[402,277],Alternative:[77,277],Monad:[236,394],MonadPlus:[81,509],MonadFail:[243,509],MonadFix:[405,509],MonadZip:[328,637]}},
  {h:670,std:{Category:[243,69],Arrow:[243,205],ArrowZero:[81,355],ArrowChoice:[243,355],ArrowApply:[405,355],ArrowLoop:[327,528],ArrowPlus:[81,528]},
   fine:{Semigroupoid:[243,48],Category:[243,172],Arrow:[243,296],ArrowZero:[81,433],ArrowChoice:[243,433],ArrowApply:[405,433],ArrowLoop:[327,585],ArrowPlus:[81,585]}},
  {h:633,std:{Functor:[116,84],Bifunctor:[116,302],Profunctor:[116,531],Contravariant:[367,84],Divisible:[367,302],Decidable:[367,531]},
   fine:{Functor:[81,57],Bifunctor:[243,57],Profunctor:[405,57],Contravariant:[243,226],Divise:[81,381],Divisible:[243,381],Decide:[405,381],Conclude:[405,546],Decidable:[243,546]}}
];
function layoutFor(i,narrow){return narrow?{...views[i],...narrowMaps[i],w:486,narrow:true}:views[i]}
