"use strict";
// The only inputs to solid graph edges are the declared superclass lists.
const entries = Object.create(null);
const sourceRoots = {
  base:'base-4.22.0.0', semigroupoids:'semigroupoids-6.0.2', comonad:'comonad-5.0.9',
  contravariant:'contravariant-1.5.5', profunctors:'profunctors-5.6.2'
};
const paper='https://www.staff.city.ac.uk/~ross/papers/Applicative.pdf#page=10';
function entry(id,tone,op,source,parents,description,def,alt,laws,instances,example,imp,detail=''){
  const [pkg,mod] = source.split('/');
  const url = pkg==='form' ? (mod==='McBride & Paterson'?paper:entries[mod].url) :
    'https://hackage-content.haskell.org/package/'+sourceRoots[pkg]+'/docs/'+mod.replaceAll('.','-')+'.html#t:'+id;
  const item = {id,tone,op,pkg,mod,url,parents:parents?parents.split(' '):[],description,def,alt,
    laws:laws.map(x=>[x.slice(0,x.indexOf('~')),x.slice(x.indexOf('~')+1)]),instances:instances.map(x=>x.split('~')),example,imp,detail};
  entries[id]=item;
}
const maybe='Maybe~A missing value propagates as Nothing.', list='[]~Combines every possible result in list order.',io='IO~Performs actions in sequence.',either='Either e~Stops at the first Left.',ne='NonEmpty~The result always has at least one element.', intMap='IntMap~Combines values only at matching keys.', choiceM='Maybe~Keeps the first Just. If both sides fail, the result is Nothing.',choiceL='[]~Concatenates both lists in order.',choiceI='IntMap~Takes a left-biased union of keys.',nilM='Maybe~Nothing is the identity for choice.',nilL='[]~The empty list is the identity.',nilI='IntMap~An empty map contributes no keys.';
const nonEmptyImport='import Data.List.NonEmpty (NonEmpty(..))';
entry('Functor','violet','fmap','base/Data.Functor','',
  'Transform the values inside a context while preserving its structure.',
  'class Functor f where\n  fmap :: (a -> b) -> f a -> f b','',
  ['Identity~fmap id x = x','Composition~fmap (g . f) x = fmap g (fmap f x)'],
  ['Maybe~Maps over Just and preserves Nothing.','[]~Maps over each element.','Either e~Transforms only Right.','(->) r~Post-composes the result of a function.','IO~Transforms the result of an action.'],
  'fmap length (Just "Haskell")\n-- Just 7','',
  'The operator <$> is the infix spelling of fmap. A Functor alone cannot combine two independent contexts.');
entry('Apply','violet','<.>','semigroupoids/Data.Functor.Apply','Functor',
  'Apply a function in one context to a value in another. Both contexts must already exist.',
  'class Functor f => Apply f where\n  (<.>) :: f (a -> b) -> f a -> f b',
  'You can define `liftF2` instead of `(<.>)`.',
  ['Composition~(.) <$> u <.> v <.> w = u <.> (v <.> w)','Map the argument~x <.> (f <$> y) = (. f) <$> x <.> y','Map the result~f <$> (x <.> y) = (f .) <$> x <.> y'],
  [maybe,list,intMap,'Const s~Accumulates a Semigroup s. There is no need for mempty.',io],
  '(+) <$> Just 2 <.> Just 3\n-- Just 5','import Data.Functor.Apply',
  'IntMap is a useful dividing line. Application intersects its key sets. A lawful pure would need to supply a value at every key, which this instance does not provide.');
entry('Applicative','violet','pure · <*>','base/Control.Applicative','Functor',
  'Lift pure values into a context and combine independent computations.',
  'class Functor f => Applicative f where\n  pure  :: a -> f a\n  (<*>) :: f (a -> b) -> f a -> f b',
  'You can define `liftA2` instead of `(<*>)`.',
  ['Identity~pure id <*> v = v','Composition~pure (.) <*> u <*> v <*> w = u <*> (v <*> w)','Homomorphism~pure f <*> pure x = pure (f x)','Interchange~u <*> pure y = pure ($ y) <*> u'],
  [maybe,list,either,io,'ZipList~Zips functions and arguments pointwise. Its pure repeats a value indefinitely.','Const m~Accumulates a Monoid m and uses mempty for pure.'],
  '(+) <$> Just 2 <*> Just 3\n-- Just 5\n\npure 42 :: Maybe Int\n-- Just 42','',
  'Independence means the next computation is chosen in advance. Effects can still run in order. For a lawful instance, `fmap f x = pure f <*> x`.');
entry('Alt','amber','<!>','semigroupoids/Data.Functor.Alt','Functor',
  'Combine two alternatives of the same type with an associative choice.',
  'class Functor f => Alt f where\n  (<!>) :: f a -> f a -> f a','',
  ['Associativity~(x <!> y) <!> z = x <!> (y <!> z)','Mapping preserves choice~f <$> (x <!> y) = (f <$> x) <!> (f <$> y)'],
  [choiceM,choiceL,choiceI,'NonEmpty~Concatenation has no empty nonempty list.'],
  'Nothing <!> Just 7\n-- Just 7\n\n[1,2] <!> [3]\n-- [1,2,3]','import Data.Functor.Alt',
  'Choice on `f a` behaves like a semigroup and is preserved by fmap. With a compatible Alternative instance, `<!>` agrees with `<|>`.');
entry('Plus','amber','zero','semigroupoids/Data.Functor.Plus','Alt',
  'Add an empty alternative that leaves either side of a choice unchanged.',
  'class Alt f => Plus f where\n  zero :: f a','',
  ['Left identity~zero <!> x = x','Right identity~x <!> zero = x'],
  [nilM,nilL,nilI,'Seq~The identity is the empty sequence.'],
  'zero <!> Just 7\n-- Just 7\n\n[1,2] <!> zero\n-- [1,2]','import Data.Functor.Plus',
  'At each result type, `zero` and `<!>` give a monoid. Plus requires no way to inject a value with pure.');
entry('Bind','rose','>>-','semigroupoids/Data.Functor.Bind','Apply',
  'Choose the next computation from a previous result, without requiring pure.',
  'class Apply m => Bind m where\n  (>>-) :: m a -> (a -> m b) -> m b',
  'You can define `join :: m (m a) -> m a` instead.',
  ['Associativity~(m >>- f) >>- g = m >>- (\\x -> f x >>- g)','Flattening~join . join = join . fmap join','Agreement with Apply~u <.> v = u >>- (\\f -> fmap f v)','Agreement with join~m >>- f = join (fmap f m)'],
  [maybe,list,intMap,ne,io],
  '[1,2] >>- (\\x -> [x, -x])\n-- [1,-1,2,-2]','import Data.Functor.Bind',
  'Like multiplication of a semigroup, join is associative. Here the operation combines two layers of the same functor by composition.');
entry('Monad','rose','>>=','base/Control.Monad','Applicative',
  'Sequence computations where an earlier result determines what happens next.',
  'class Applicative m => Monad m where\n  (>>=) :: m a -> (a -> m b) -> m b',
  'The unit is `pure`, inherited from Applicative.',
  ['Left identity~pure a >>= k = k a','Right identity~m >>= pure = m','Associativity~(m >>= f) >>= g = m >>= (\\x -> f x >>= g)','Applicative coherence~u <*> v = u >>= (\\f -> fmap f v)'],
  [maybe,list,either,io,'(->) r~Passes the same environment to both computations.'],
  'Just 4 >>= \\x ->\n  if even x then Just (x `div` 2) else Nothing\n-- Just 2','',
  'A do block with a variable binding desugars to bind. You can recover `join` as `(>>= id)`. The class declaration in base does not mention Bind.');
entry('Alternative','amber','empty · <|>','base/Control.Applicative','Applicative',
  'Choose between computations and represent failure with an empty alternative.',
  'class Applicative f => Alternative f where\n  empty :: f a\n  (<|>) :: f a -> f a -> f a','',
  ['Associativity~(x <|> y) <|> z = x <|> (y <|> z)','Left identity~empty <|> x = x','Right identity~x <|> empty = x','Repetition (least solutions)~some v = (:) <$> v <*> many v\nmany v = some v <|> pure []'],
  [choiceM,choiceL,'IO~Runs the second action if the first raises an IO exception.','ReadP~Combines possible parses.'],
  'empty <|> Just 8 <|> Just 9\n-- Just 8\n\n[1] <|> [2]\n-- [1,2]','import Control.Applicative',
  'Compatible Alt and Plus operations match `<|>` and `empty`. The superclass in base is Applicative. Choice need not be left-biased.');
entry('MonadPlus','amber','mzero · mplus','base/Control.Monad','Alternative Monad',
  'Use failure and associative choice together with dependent sequencing.',
  'class (Alternative m, Monad m) =>\n      MonadPlus m where\n  mzero :: m a\n  mzero = empty\n  mplus :: m a -> m a -> m a\n  mplus = (<|>)',
  'No methods are required. Both have defaults.',
  ['Left zero~mzero >>= k = mzero','Right zero (documented expectation)~v >> mzero = mzero','Monoid identity~mplus mzero m = m = mplus m mzero','Associativity~mplus (mplus x y) z = mplus x (mplus y z)'],
  [choiceM,choiceL,'ReadP~Backtracks across possible parses.'],
  '[1..5] >>= \\n ->\n  if even n then pure n else mzero\n-- [2,4]','import Control.Monad',
  'The zero equations are the expectations in Control.Monad. Observable effects such as IO can complicate right zero. Left catch and distribution are distinct stronger conventions.');
entry('MonadFail','rose','fail','base/Control.Monad.Fail','Monad',
  'Handle a failed pattern match in do notation inside the computation.',
  'class Monad m => MonadFail m where\n  fail :: String -> m a','',
  ['Left zero~fail msg >>= k = fail msg'],
  ['Maybe~Returns Nothing.','[]~Produces no results.','IO~Raises an IO error with the message.'],
  'fail "no match" :: Maybe Int\n-- Nothing','',
  'A refutable pattern such as `Just x <- action` may need MonadFail. An ordinary variable pattern always matches.');
entry('MonadFix','rose','mfix','base/Control.Monad.Fix','Monad',
  'Feed the eventual result back into a computation through a lazy fixed point.',
  'class Monad m => MonadFix m where\n  mfix :: (a -> m a) -> m a','',
  ['Purity~mfix (pure . h) = pure (fix h)','Left shrinking~mfix (\\x -> a >>= \\y -> f x y) = a >>= \\y -> mfix (\\x -> f x y)','Sliding (strict h)~mfix (fmap h . f) = fmap h (mfix (f . h))','Nesting~mfix (\\x -> mfix (\\y -> f x y)) = mfix (\\x -> f x x)'],
  ['Maybe~Can tie a knot inside Just.','IO~Executes the action once and shares its result.','Identity~Reduces to an ordinary lazy fixed point.'],
  'fmap (take 4) (mfix (\\xs -> Just (1:xs)))\n-- Just [1,1,1,1]','import Control.Monad.Fix',
  'Demanding the feedback value before producing any output can cause divergence. This class supports recursive do notation.');
entry('MonadZip','rose','mzip','base/Control.Monad.Zip','Monad',
  'Combine matching positions from two monadic structures.',
  'class Monad m => MonadZip m where\n  mzip :: m a -> m b -> m (a,b)',
  'You can define `mzipWith` instead.',
  ['Naturality~fmap (f *** g) (mzip x y) = mzip (fmap f x) (fmap g y)','Information preservation~If (() <$ x) = (() <$ y), then\nmunzip (mzip x y) = (x,y)'],
  ['[]~Zips to the length of the shorter list.',maybe,'NonEmpty~Zips two nonempty lists.'],
  'mzip [1,2,3] "ab"\n-- [(1,\'a\'),(2,\'b\')]','import Control.Monad.Zip',
  'The operator `***` acts on each half of a pair. For lists, mzip pairs corresponding positions while applicative pairing produces every combination.');
entry('Semigroup','blue','<>','base/Data.Semigroup','',
  'Combine two values of the same type. Grouping the operations does not affect the result.',
  'class Semigroup a where\n  (<>) :: a -> a -> a','You can define `sconcat` instead.',
  ['Associativity~(x <> y) <> z = x <> (y <> z)'],
  ['[a]~Appends two lists.','NonEmpty a~Appends lists that must each have an element.','Sum Int~Adds the wrapped numbers.','Ordering~Keeps the first non-EQ result.'],
  '"type" <> "class"\n-- "typeclass"','',
  'A semigroup can combine one or more values. A nonempty list has an associative append but no empty list of the same type.');
entry('Monoid','blue','mempty','base/Data.Monoid','Semigroup',
  'Equip an associative operation with an identity, allowing even an empty collection to fold.',
  'class Semigroup a => Monoid a where\n  mempty :: a',
  'You can define `mconcat` instead. The default `mappend` is `(<>)`.',
  ['Left identity~mempty <> x = x','Right identity~x <> mempty = x','Concatenation~mconcat xs = foldr (<>) mempty xs'],
  ['[a]~Uses the empty list.','Sum Int~The identity for addition is zero.','Product Int~The identity for multiplication is one.','Ordering~EQ lets the next comparison decide.'],
  'mconcat ["type", mempty, "class"]\n-- "typeclass"','',
  'The same underlying type can carry several monoids. Sum and Product select different operations and identities for numbers.');
const pairLaws=['Naturality~fmap (f *** g) (pair x y) = pair (fmap f x) (fmap g y)','Associativity~fmap assoc (pair (pair x y) z) = pair x (pair y z)'];
const pairText='Here `assoc ((a,b),c) = (a,(b,c))` and `(f *** g) (a,b) = (f a,g b)`. Recover application with `fmap (uncurry ($)) (pair fs xs)`.';
entry('Semigroupal','blue','pair','form/Apply','',
  'Pair the results of two existing computations. This presents Apply using products.',
  'pair :: Apply f => f a -> f b -> f (a,b)\npair = liftF2 (,)',
  'Equivalent interface: a Functor with `pair`.',
  pairLaws,[maybe,list,intMap],
  'liftF2 (,) (Just 3) (Just True)\n-- Just (3,True)','import Data.Functor.Apply',pairText);
entry('Monoidal','blue','unit · pair','form/McBride & Paterson','',
  'Add a unit to product pairing. This is the strong lax monoidal presentation of Applicative.',
  'unit :: Applicative f => f ()\nunit = pure ()\n\npair :: Applicative f => f a -> f b -> f (a,b)\npair = liftA2 (,)',
  'Equivalent interface: a Functor with `pair` and `unit`.',
  [...pairLaws,'Left unit~fmap snd (pair unit x) = x','Right unit~fmap fst (pair x unit) = x'],
  [maybe,list,io,'Const m~Uses the underlying monoid for the unit and product.'],
  'let unit = Just ()\nfmap (const 7) unit\n-- Just 7\n\nliftA2 (,) (Just 1) (Just 2)\n-- Just (1,2)','import Control.Applicative',
  'Recover `pure a = fmap (const a) unit`. '+pairText);
const sumLaws=['Associativity~(u <!> v) <!> w = u <!> (v <!> w)','Naturality~f <$> (u <!> v) = (f <$> u) <!> (f <$> v)'];
const sumPair='branch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)';
entry('Sum pairing','amber','branch','form/Alt','',
  'Tag each alternative with Left or Right before combining them. This is the sum presentation of Alt.',
  sumPair,'Recover choice with `fmap (either id id) (branch x y)`.',
  sumLaws,[choiceM,choiceL,choiceI],
  '(Left <$> [1]) <!> (Right <$> "ab")\n-- [Left 1,Right \'a\',Right \'b\']','import Data.Functor.Alt',
  'The laws here use recovered choice. Equivalently, branch is natural in both arguments and associative up to reassociating nested Either values.');
entry('Sum unit','amber','none · branch','form/Plus','',
  'Use Void as the unit of Either. This adds an impossible alternative to sum pairing.',
  'none :: Plus f => f Void\nnone = zero\n\n'+sumPair,
  'Recover `zero = fmap absurd none`.',
  [...sumLaws,'Left unit~fmap (either absurd id) (branch none v) = v','Right unit~fmap (either id absurd) (branch v none) = v'],
  [nilM,nilL,nilI],
  'let none = zero :: Maybe Void\nfmap absurd none <!> Just 5\n-- Just 5','import Data.Functor.Plus\nimport Data.Void',
  'Void has no defined inhabitants. The function `absurd :: Void -> a` changes the result type of the empty branch. This construction assumes natural choice and zero.');
entry('Join','rose','join','form/Bind','',
  'Collapse two nested layers into one. This is semigroup multiplication under functor composition.',
  'join :: Bind m => m (m a) -> m a\njoin x = x >>- id',
  'Recover `m >>- k = join (fmap k m)`.',
  ['Associativity~join . join = join . fmap join','Naturality~fmap f . join = join . fmap (fmap f)'],
  [maybe,list,intMap],'join [[1,2], [3]]\n-- [1,2,3]','import Data.Functor.Bind',
  'Use the Apply operation induced by bind. This form and product pairing describe different operations. Join removes a layer while pair combines results.');
entry('Unit & join','rose','pure · join','form/Monad','',
  'Monad is a monoid under endofunctor composition. The unit injects a value and join flattens nesting.',
  'unitM :: Monad m => a -> m a\nunitM = pure\n\njoin :: Monad m => m (m a) -> m a\njoin x = x >>= id',
  'Recover `m >>= k = join (fmap k m)`.',
  ['Associativity~join . join = join . fmap join','Left unit~join . pure = id','Right unit~join . fmap pure = id','Naturality~fmap f . join = join . fmap (fmap f)'],
  [maybe,list,either,io],'join (Just (Just 4))\n-- Just 4','import Control.Monad (join)',
  'The unit transformation goes from the identity functor to m. Here unitM names the inherited pure operation. The signature of join is its derived Monad version.');
const pairI='(,) e~Visits only the second position.',idI='Identity~Contains exactly one value.';
entry('Foldable','mint','foldMap','base/Data.Foldable','',
  'Summarize a structure by combining its elements in a consistent order.',
  'class Foldable t where\n  foldMap :: Monoid m => (a -> m) -> t a -> m',
  'You can define `foldr` instead.',
  ['Right fold~foldr f z t = appEndo (foldMap (Endo . f) t) z','Left fold~foldl f z t = appEndo (getDual (foldMap (Dual . Endo . flip f) t)) z','Consistency~fold t = foldMap id t'],
  ['[]~Combines elements from left to right.','Maybe~Contributes zero or one value.',pairI,'NonEmpty~Visits at least one element.'],
  'foldMap show [1,2,3]\n-- "123"','',
  'Empty structures contribute mempty. Endo wraps an endomorphism, and Dual reverses the order of the monoid operation.');
entry('Foldable1','mint','foldMap1','base/Data.Foldable1','Foldable',
  'Fold a nonempty structure using a Semigroup. There is no empty case to handle.',
  'class Foldable t => Foldable1 t where\n  foldMap1 :: Semigroup m => (a -> m) -> t a -> m',
  'You can define `foldrMap1` instead.',
  ['Consistency for monoids~foldMap1 f t = foldMap f t','Reduction~fold1 t = foldMap1 id t','Order~foldMap1 f t = sconcat (fmap f (toNonEmpty t))'],
  [ne,idI,pairI],'foldMap1 show (1 :| [2,3])\n-- "123"','import Data.Foldable1\n'+nonEmptyImport,
  'Foldable1 is in base since 4.18. Its extra guarantee on the structure allows a weaker constraint on the accumulator.');
entry('Traversable','mint','traverse','base/Data.Traversable','Functor Foldable',
  'Run an effect at each position and rebuild the original shape inside the effect.',
  'class (Functor t, Foldable t) =>\n      Traversable t where\n  traverse :: Applicative f =>\n    (a -> f b) -> t a -> f (t b)',
  'You can define `sequenceA` instead.',
  ['Identity~traverse Identity = Identity','Composition~traverse (Compose . fmap g . f) = Compose . fmap (traverse g) . traverse f','Naturality~h . traverse f = traverse (h . f)\n-- for applicative transformations h','Coherence~fmap = fmapDefault\nfoldMap = foldMapDefault'],
  ['[]~Visits elements from left to right.','Maybe~Nothing requires no effects.',pairI,'Either e~Traverses the Right branch.'],
  'traverse (\\x -> if x > 0 then Just x else Nothing) [1,2]\n-- Just [1,2]','',
  'The Applicative constraint belongs to the effect f. The container t needs Functor and Foldable instances.');
entry('Traversable1','mint','traverse1','semigroupoids/Data.Semigroup.Traversable','Foldable1 Traversable',
  'Traverse at least one element, so the effect only needs Apply.',
  'class (Foldable1 t, Traversable t) =>\n      Traversable1 t where\n  traverse1 :: Apply f =>\n    (a -> f b) -> t a -> f (t b)',
  'You can define `sequence1` instead.',
  ['Identity~traverse1 Identity = Identity','Naturality for Apply transformations~h . traverse1 f = traverse1 (h . f)','Agreement for compatible effects~traverse1 f t = traverse f t','Composition~traverse1 (Compose . fmap g . f) = Compose . fmap (traverse1 g) . traverse1 f'],
  [ne,idI,pairI],
  'traverse1 Just (1 :| [2,3])\n-- Just (1 :| [2,3])','import Data.Semigroup.Traversable\n'+nonEmptyImport,
  'A traversal of an empty structure would have to manufacture an effect. Nonemptiness means the first element can supply it.');
const biInstances=['Either~Acts on the branch that is present.','(,)~Uses both positions of a pair.'];
entry('Bifunctor','violet','bimap','base/Data.Bifunctor','Functor',
  'Map covariantly over both parameters of a two-argument type constructor.',
  'class (forall a. Functor (p a)) =>\n      Bifunctor p where\n  bimap :: (a -> b) -> (c -> d) -> p a c -> p b d',
  'Alternatively, define both `first` and `second`.',
  ['Identity~bimap id id = id','Composition~bimap (f . g) (h . i) = bimap f h . bimap g i','Superclass coherence~second = fmap'],
  biInstances,'bimap length (+1) ("hi", 3)\n-- (2,4)','import Data.Bifunctor',
  'Since base 4.18, fixing any first argument must give a Functor. The graph shows this quantified requirement with one edge.');
entry('Bifoldable','mint','bifoldMap','base/Data.Bifoldable','',
  'Map both parameter positions to a common monoid and combine the contributions.',
  'class Bifoldable t where\n  bifoldMap :: Monoid m =>\n    (a -> m) -> (b -> m) -> t a b -> m',
  'You can define `bifoldr` instead.',
  ['Reduction~bifold = bifoldMap id id','Right fold~bifoldMap f g = bifoldr ((<>) . f) ((<>) . g) mempty','With Bifunctor~bifoldMap f g = bifold . bimap f g'],
  biInstances,'bifoldMap show id (3," apples")\n-- "3 apples"','import Data.Bifoldable');
entry('Bitraversable','mint','bitraverse','base/Data.Bitraversable','Bifunctor Bifoldable',
  'Traverse both parameters using the same applicative effect.',
  'class (Bifunctor t, Bifoldable t) =>\n      Bitraversable t where\n  bitraverse :: Applicative f =>\n    (a -> f c) -> (b -> f d) -> t a b -> f (t c d)',
  '`bisequenceA` is a derived helper.',
  ['Identity~bitraverse Identity Identity = Identity','Naturality for applicative transformations~h . bitraverse f g = bitraverse (h . f) (h . g)','Composition~bitraverse (Compose . fmap h . f) (Compose . fmap k . g) = Compose . fmap (bitraverse h k) . bitraverse f g'],
  biInstances,'bitraverse Just Just (1,True)\n-- Just (1,True)','import Data.Bitraversable');
entry('Extend','mint','extended','semigroupoids/Data.Functor.Extend','Functor',
  'Compute a new result at each position by inspecting its surrounding context.',
  'class Functor w => Extend w where\n  extended :: (w a -> b) -> w a -> w b',
  'You can define `duplicated` instead.',
  ['Coassociativity~duplicated . duplicated = fmap duplicated . duplicated','Extension~extended f . extended g = extended (f . extended g)','Coherence~extended f = fmap f . duplicated\nduplicated = extended id'],
  ['[]~Each position sees the suffix starting there.','Maybe~There is no observation position in Nothing.',idI,ne],
  'extended length [1,2,3]\n-- [3,2,1]','import Data.Functor.Extend',
  'The dual of Bind. A possibly empty list has no total way to extract its first element, but it can still expose all suffixes.');
entry('Comonad','mint','extract · extend','comonad/Control.Comonad','Functor',
  'Observe a focused value and extend a context-dependent calculation to every focus.',
  'class Functor w => Comonad w where\n  extract :: w a -> a\n  extend :: (w a -> b) -> w a -> w b',
  'You can replace `extend` with `duplicate`.',
  ['Left counit~extract . duplicate = id','Right counit~fmap extract . duplicate = id','Coassociativity~duplicate . duplicate = fmap duplicate . duplicate','Coherence~extend f = fmap f . duplicate'],
  ['NonEmpty~Observes the head and extends over nonempty suffixes.',idI,'(,) e~Observes a value paired with a fixed environment.'],
  'extract (1 :| [2,3])\n-- 1','import Control.Comonad\n'+nonEmptyImport,
  'Comonad is the categorical dual of Monad. Control.Comonad declares Functor as its superclass, with no Extend constraint.');
const arrowImp='import Control.Arrow', arrI=['(->)~Ordinary functions.','Kleisli Maybe~Functions that can return Nothing.','Kleisli []~Functions with zero or more possible results.'];
const as='Use the standard reassociation of tuples, \u0060assoc ((a,b),c) = (a,(b,c))\u0060. Its inverse is unassoc.';
entry('Semigroupoid','blue','o','semigroupoids/Data.Semigroupoid','',
  'Compose arrows with matching endpoints. No identity arrow is required.',
  'class Semigroupoid c where\n  o :: c b d -> c a b -> c a d','',
  ['Associativity~o h (o g f) = o (o h g) f'],
  [...arrI,'(,)~Composition retains the two outer endpoints.'],
  'o (+1) (*2) 3\n-- 7','import Data.Semigroupoid',
  'A semigroupoid with one object behaves like a semigroup. A Kleisli arrow only needs Bind for composition.');
entry('Category','blue','id · (.)','base/Control.Category','',
  'Compose compatible arrows and provide an identity at every object.',
  'class Category c where\n  id  :: c a a\n  (.) :: c b d -> c a b -> c a d','',
  ['Associativity~h . (g . f) = (h . g) . f','Left identity~id . f = f','Right identity~f . id = f'],
  arrI,'(C.id C.. (+1)) 4\n-- 5','import qualified Control.Category as C',
  'The actual class is kind-polymorphic. The simpler signature here suppresses the kind annotation. No Semigroupoid instance is required by base.');
entry('Arrow','blue','arr · first','base/Control.Arrow','Category',
  'Embed functions into a category and run an arrow on one component of a pair.',
  'class Category a => Arrow a where\n  arr :: (b -> c) -> a b c\n  first :: a b c -> a (b,d) (c,d)',
  'You can replace `first` with `(***)`.',
  ['Identity~arr id = id','Composition~arr (f >>> g) = arr f >>> arr g','Lifting~first (arr f) = arr (first f)','Sequencing~first (f >>> g) = first f >>> first g','Projection~first f >>> arr fst = arr fst >>> f','Independence~first f >>> arr (id *** g) = arr (id *** g) >>> first f','Reassociation~first (first f) >>> arr assoc = arr assoc >>> first f'],
  arrI,'first (+1) (3, "ok")\n-- (4,"ok")',arrowImp,as);
entry('ArrowChoice','amber','left','base/Control.Arrow','Arrow',
  'Route a sum through different arrows according to its constructor.',
  'class Arrow a => ArrowChoice a where\n  left :: a b c -> a (Either b d) (Either c d)',
  'You can define `(+++)` instead.',
  ['Lifting~left (arr f) = arr (left f)','Sequencing~left (f >>> g) = left f >>> left g','Injection~f >>> arr Left = arr Left >>> left f','Independence~left f >>> arr (id +++ g) = arr (id +++ g) >>> left f','Reassociation~left (left f) >>> arr assocSum = arr assocSum >>> left f'],
  arrI,'((+1) ||| length) (Right "hi")\n-- 2',arrowImp,
  'Here assocSum converts Either (Either a b) c into Either a (Either b c) without changing the selected case.');
entry('ArrowApply','violet','app','base/Control.Arrow','Arrow',
  'Accept an arrow as part of the input and apply it dynamically.',
  'class Arrow a => ArrowApply a where\n  app :: a (a b c, b) c','',
  ['Evaluation~first (arr (\\x -> arr (\\y -> (x,y)))) >>> app = id','Input composition~first (arr (g >>>)) >>> app = second g >>> app','Output composition~first (arr (>>> h)) >>> app = app >>> h'],
  arrI,'app ((*2), 6)\n-- 12',arrowImp,'ArrowApply supports dynamic selection. The ArrowMonad wrapper uses this power to implement bind.');
entry('ArrowLoop','rose','loop','base/Control.Arrow','Arrow',
  'Feed part of an output back as input using a lazy feedback loop.',
  'class Arrow a => ArrowLoop a where\n  loop :: a (b,d) (c,d) -> a b c','',
  ['Extension~loop (arr f) = arr (\\b -> fst (fix (\\ ~(_,d) -> f (b,d))))','Left tightening~loop (first h >>> f) = h >>> loop f','Right tightening~loop (f >>> first h) = loop f >>> h','Sliding~loop (f >>> arr (id *** k)) = loop (arr (id *** k) >>> f)','Vanishing~loop (loop f) = loop (arr unassoc >>> f >>> arr assoc)','Superposing~second (loop f) = loop (arr assoc >>> second f >>> arr unassoc)'],
  ['(->)~Ties a lazy recursive knot.','Kleisli Maybe~Uses the MonadFix instance of Maybe.'],
  'loop (\\(x,y) -> (y + 1, x * 2)) 3\n-- 7',arrowImp,as);
const zeroArr=['Kleisli Maybe~Uses Nothing for failure and first success for choice.','Kleisli []~Uses no results for failure and concatenation for choice.'];
entry('ArrowZero','amber','zeroArrow','base/Control.Arrow','Arrow',
  'Represent an arrow that produces no successful result.',
  'class Arrow a => ArrowZero a where\n  zeroArrow :: a b c','No standalone equations are specified in Control.Arrow.',
  ['When ArrowPlus is present~zeroArrow <+> f = f\nf <+> zeroArrow = f'],
  zeroArr,'runKleisli zeroArrow 3 :: Maybe Int\n-- Nothing',arrowImp);
entry('ArrowPlus','amber','<+>','base/Control.Arrow','ArrowZero',
  'Combine arrows with the same input and output types using associative choice.',
  'class ArrowZero a => ArrowPlus a where\n  (<+>) :: a b c -> a b c -> a b c','',
  ['Associativity~(f <+> g) <+> h = f <+> (g <+> h)','Identity~zeroArrow <+> f = f = f <+> zeroArrow'],
  zeroArr,'let f = Kleisli (\\x -> [x])\nrunKleisli (f <+> f) 4\n-- [4,4]',arrowImp);
const preds=['Predicate~Consumes a value to produce a Boolean.','Comparison~Compares two inputs.','Equivalence~Checks whether two inputs are equivalent.'];
const cImp='import Data.Functor.Contravariant',dImp=cImp+'\nimport Data.Functor.Contravariant.Divisible';
entry('Contravariant','violet','contramap','base/Data.Functor.Contravariant','',
  'Adapt a consumer by transforming values before it receives them.',
  'class Contravariant f where\n  contramap :: (b -> a) -> f a -> f b','',
  ['Identity~contramap id = id','Composition~contramap (g . f) = contramap f . contramap g'],
  [...preds,'Op r~Pre-composes a function whose result type is fixed.'],
  'let p = contramap length (Predicate even)\ngetPredicate p "hi"\n-- True',cImp);
const splitLaws=['Associativity of splitting~both (both x y) z = both x (both y z)'];
entry('Divise','mint','divise','semigroupoids/Data.Functor.Contravariant.Divise','Contravariant',
  'Split one input and feed both pieces to consumers. This is the contravariant counterpart of Apply.',
  'class Contravariant f => Divise f where\n  divise :: (a -> (b,c)) -> f b -> f c -> f a','',
  [...splitLaws,'With compatible Divisible~divise = divide'],
  preds,'let p = divise id (Predicate even) (Predicate odd)\ngetPredicate p (2,3)\n-- True',cImp+'\nimport Data.Functor.Contravariant.Divise',
  'In the law, `both = divise (\\x -> (x,x))` sends the same value to both consumers.');
entry('Divisible','mint','divide · conquer','contravariant/Data.Functor.Contravariant.Divisible','Contravariant',
  'Combine two consumers and provide a neutral consumer that ignores its input.',
  'class Contravariant f => Divisible f where\n  divide :: (a -> (b,c)) -> f b -> f c -> f a\n  conquer :: f a','',
  [...splitLaws,'Left unit~both conquer x = x','Right unit~both x conquer = x'],
  preds,'let p = divide id (Predicate even) conquer\ngetPredicate p (4,False)\n-- True',dImp,
  'In the laws, `both = divide (\\x -> (x,x))`. For predicates, both is conjunction and conquer always returns True.');
const decideLaws=['Reassociation~route (route x y) z = contramap assocSum (route x (route y z))'];
const decideText='Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right.';
entry('Decide','amber','decide','semigroupoids/Data.Functor.Contravariant.Decide','Contravariant',
  'Route each input to one of two consumers. This is the contravariant counterpart of Alt.',
  'class Contravariant f => Decide f where\n  decide :: (a -> Either b c) -> f b -> f c -> f a','',
  [...decideLaws,'With compatible Decidable~decide = choose'],preds,
  'let p = decide id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Right "")\n-- True',cImp+'\nimport Data.Functor.Contravariant.Decide',decideText);
const impossible=['Left unit~route none x = contramap (either absurd id) x','Right unit~route x none = contramap (either id absurd) x'];
entry('Conclude','amber','conclude','semigroupoids/Data.Functor.Contravariant.Conclude','Decide',
  'Give a consumer an impossible input as the identity for routing.',
  'class Decide f => Conclude f where\n  conclude :: (a -> Void) -> f a','',
  impossible,preds,
  'let p = decide Left (Predicate odd) (conclude id)\ngetPredicate p 5\n-- True',cImp+'\nimport Data.Functor.Contravariant.Decide\nimport Data.Functor.Contravariant.Conclude',
  'Use `route = decide id` and `none = conclude id`. A value of Void cannot be supplied, so the other consumer handles every possible input.');
entry('Decidable','amber','choose · lose','contravariant/Data.Functor.Contravariant.Divisible','Divisible',
  'Extend product consumers with a choice of branches and an impossible branch.',
  'class Divisible f => Decidable f where\n  choose :: (a -> Either b c) -> f b -> f c -> f a\n  lose :: (a -> Void) -> f a','',
  [...decideLaws,...impossible],preds,
  'let p = choose id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Left 4)\n-- True',dImp,
  'Use `route = choose id` and `none = lose id`. '+decideText);
entry('Profunctor','blue','dimap','profunctors/Data.Profunctor','',
  'Adapt the input contravariantly and the output covariantly.',
  'class Profunctor p where\n  dimap :: (a -> b) -> (c -> d) -> p b c -> p a d',
  'Alternatively, define both `lmap` and `rmap`.',
  ['Identity~dimap id id = id','Composition~dimap (f . g) (h . i) = dimap g h . dimap f i','Coherence~dimap f g = lmap f . rmap g'],
  arrI,'dimap length show (+1) "cat"\n-- "4"','import Data.Profunctor',
  'For functions, `dimap f g h = g . h . f`. A Bifunctor maps both arguments in the same direction.');
