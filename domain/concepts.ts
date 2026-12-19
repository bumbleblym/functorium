import type { Concept } from './model.ts'

export const packages = {
  base: '4.22.0.0',
  semigroupoids: '6.0.2',
  comonad: '5.0.9',
  contravariant: '1.5.5',
  profunctors: '5.6.2',
} as const

export const concepts = {
  Functor: {
    kind: 'class',
    package: 'base',
    module: 'Data.Functor',
    operations: ['fmap'],
    description: 'Transform the values inside a context while preserving its structure.',
    definition: 'class Functor f where\n  fmap :: (a -> b) -> f a -> f b',
    alternative: '',
    laws: [
      { name: 'Identity', equation: 'fmap id x = x' },
      { name: 'Composition', equation: 'fmap (g . f) x = fmap g (fmap f x)' },
    ],
    instances: [
      { type: 'Maybe', description: 'Maps over Just and preserves Nothing.' },
      { type: '[]', description: 'Maps over each element.' },
      { type: 'Either e', description: 'Transforms only Right.' },
      { type: '(->) r', description: 'Post-composes the result of a function.' },
      { type: 'IO', description: 'Transforms the result of an action.' },
    ],
    example: { code: 'fmap length (Just "Haskell")\n-- Just 7', imports: '' },
    detail:
      'The operator <$> is the infix spelling of fmap. A Functor alone cannot combine two independent contexts.',
  },
  Apply: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Functor.Apply',
    operations: ['<.>'],
    description: 'Apply a function in one context to a value in another. Both contexts must already exist.',
    definition: 'class Functor f => Apply f where\n  (<.>) :: f (a -> b) -> f a -> f b',
    alternative: 'You can define `liftF2` instead of `(<.>)`.',
    laws: [
      { name: 'Composition', equation: '(.) <$> u <.> v <.> w = u <.> (v <.> w)' },
      { name: 'Map the argument', equation: 'x <.> (f <$> y) = (. f) <$> x <.> y' },
      { name: 'Map the result', equation: 'f <$> (x <.> y) = (f .) <$> x <.> y' },
    ],
    instances: [
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: '[]', description: 'Combines every possible result in list order.' },
      { type: 'IntMap', description: 'Combines values only at matching keys.' },
      { type: 'Const s', description: 'Accumulates a Semigroup s. There is no need for mempty.' },
      { type: 'IO', description: 'Performs actions in sequence.' },
    ],
    example: { code: '(+) <$> Just 2 <.> Just 3\n-- Just 5', imports: 'import Data.Functor.Apply' },
    detail:
      'IntMap is a useful dividing line. Application intersects its key sets. A lawful pure would need to supply a value at every key, which this instance does not provide.',
  },
  Applicative: {
    kind: 'class',
    package: 'base',
    module: 'Control.Applicative',
    operations: ['pure', '<*>'],
    description: 'Lift pure values into a context and combine independent computations.',
    definition:
      'class Functor f => Applicative f where\n  pure  :: a -> f a\n  (<*>) :: f (a -> b) -> f a -> f b',
    alternative: 'You can define `liftA2` instead of `(<*>)`.',
    laws: [
      { name: 'Identity', equation: 'pure id <*> v = v' },
      { name: 'Composition', equation: 'pure (.) <*> u <*> v <*> w = u <*> (v <*> w)' },
      { name: 'Homomorphism', equation: 'pure f <*> pure x = pure (f x)' },
      { name: 'Interchange', equation: 'u <*> pure y = pure ($ y) <*> u' },
    ],
    instances: [
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: '[]', description: 'Combines every possible result in list order.' },
      { type: 'Either e', description: 'Stops at the first Left.' },
      { type: 'IO', description: 'Performs actions in sequence.' },
      {
        type: 'ZipList',
        description: 'Zips functions and arguments pointwise. Its pure repeats a value indefinitely.',
      },
      { type: 'Const m', description: 'Accumulates a Monoid m and uses mempty for pure.' },
    ],
    example: {
      code: '(+) <$> Just 2 <*> Just 3\n-- Just 5\n\npure 42 :: Maybe Int\n-- Just 42',
      imports: '',
    },
    detail:
      'Independence means the next computation is chosen in advance. Effects can still run in order. For a lawful instance, `fmap f x = pure f <*> x`.',
  },
  Alt: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Functor.Alt',
    operations: ['<!>'],
    description: 'Combine two alternatives of the same type with an associative choice.',
    definition: 'class Functor f => Alt f where\n  (<!>) :: f a -> f a -> f a',
    alternative: '',
    laws: [
      { name: 'Associativity', equation: '(x <!> y) <!> z = x <!> (y <!> z)' },
      { name: 'Mapping preserves choice', equation: 'f <$> (x <!> y) = (f <$> x) <!> (f <$> y)' },
    ],
    instances: [
      { type: 'Maybe', description: 'Keeps the first Just. If both sides fail, the result is Nothing.' },
      { type: '[]', description: 'Concatenates both lists in order.' },
      { type: 'IntMap', description: 'Takes a left-biased union of keys.' },
      { type: 'NonEmpty', description: 'Concatenation has no empty nonempty list.' },
    ],
    example: {
      code: 'Nothing <!> Just 7\n-- Just 7\n\n[1,2] <!> [3]\n-- [1,2,3]',
      imports: 'import Data.Functor.Alt',
    },
    detail:
      'Choice on `f a` behaves like a semigroup and is preserved by fmap. With a compatible Alternative instance, `<!>` agrees with `<|>`.',
  },
  Plus: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Functor.Plus',
    operations: ['zero'],
    description: 'Add an empty alternative that leaves either side of a choice unchanged.',
    definition: 'class Alt f => Plus f where\n  zero :: f a',
    alternative: '',
    laws: [
      { name: 'Left identity', equation: 'zero <!> x = x' },
      { name: 'Right identity', equation: 'x <!> zero = x' },
    ],
    instances: [
      { type: 'Maybe', description: 'Nothing is the identity for choice.' },
      { type: '[]', description: 'The empty list is the identity.' },
      { type: 'IntMap', description: 'An empty map contributes no keys.' },
      { type: 'Seq', description: 'The identity is the empty sequence.' },
    ],
    example: {
      code: 'zero <!> Just 7\n-- Just 7\n\n[1,2] <!> zero\n-- [1,2]',
      imports: 'import Data.Functor.Plus',
    },
    detail:
      'At each result type, `zero` and `<!>` give a monoid. Plus requires no way to inject a value with pure.',
  },
  Bind: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Functor.Bind',
    operations: ['>>-'],
    description: 'Choose the next computation from a previous result, without requiring pure.',
    definition: 'class Apply m => Bind m where\n  (>>-) :: m a -> (a -> m b) -> m b',
    alternative: 'You can define `join :: m (m a) -> m a` instead.',
    laws: [
      { name: 'Associativity', equation: '(m >>- f) >>- g = m >>- (\\x -> f x >>- g)' },
      { name: 'Flattening', equation: 'join . join = join . fmap join' },
      { name: 'Agreement with Apply', equation: 'u <.> v = u >>- (\\f -> fmap f v)' },
      { name: 'Agreement with join', equation: 'm >>- f = join (fmap f m)' },
    ],
    instances: [
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: '[]', description: 'Combines every possible result in list order.' },
      { type: 'IntMap', description: 'Combines values only at matching keys.' },
      { type: 'NonEmpty', description: 'The result always has at least one element.' },
      { type: 'IO', description: 'Performs actions in sequence.' },
    ],
    example: { code: '[1,2] >>- (\\x -> [x, -x])\n-- [1,-1,2,-2]', imports: 'import Data.Functor.Bind' },
    detail:
      'Like multiplication of a semigroup, join is associative. Here the operation combines two layers of the same functor by composition.',
  },
  Monad: {
    kind: 'class',
    package: 'base',
    module: 'Control.Monad',
    operations: ['>>='],
    description: 'Sequence computations where an earlier result determines what happens next.',
    definition: 'class Applicative m => Monad m where\n  (>>=) :: m a -> (a -> m b) -> m b',
    alternative: 'The unit is `pure`, inherited from Applicative.',
    laws: [
      { name: 'Left identity', equation: 'pure a >>= k = k a' },
      { name: 'Right identity', equation: 'm >>= pure = m' },
      { name: 'Associativity', equation: '(m >>= f) >>= g = m >>= (\\x -> f x >>= g)' },
      { name: 'Applicative coherence', equation: 'u <*> v = u >>= (\\f -> fmap f v)' },
    ],
    instances: [
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: '[]', description: 'Combines every possible result in list order.' },
      { type: 'Either e', description: 'Stops at the first Left.' },
      { type: 'IO', description: 'Performs actions in sequence.' },
      { type: '(->) r', description: 'Passes the same environment to both computations.' },
    ],
    example: {
      code: 'Just 4 >>= \\x ->\n  if even x then Just (x `div` 2) else Nothing\n-- Just 2',
      imports: '',
    },
    detail:
      'A do block with a variable binding desugars to bind. You can recover `join` as `(>>= id)`. The class declaration in base does not mention Bind.',
  },
  Alternative: {
    kind: 'class',
    package: 'base',
    module: 'Control.Applicative',
    operations: ['empty', '<|>'],
    description: 'Choose between computations and represent failure with an empty alternative.',
    definition: 'class Applicative f => Alternative f where\n  empty :: f a\n  (<|>) :: f a -> f a -> f a',
    alternative: '',
    laws: [
      { name: 'Associativity', equation: '(x <|> y) <|> z = x <|> (y <|> z)' },
      { name: 'Left identity', equation: 'empty <|> x = x' },
      { name: 'Right identity', equation: 'x <|> empty = x' },
      {
        name: 'Repetition (least solutions)',
        equation: 'some v = (:) <$> v <*> many v\nmany v = some v <|> pure []',
      },
    ],
    instances: [
      { type: 'Maybe', description: 'Keeps the first Just. If both sides fail, the result is Nothing.' },
      { type: '[]', description: 'Concatenates both lists in order.' },
      { type: 'IO', description: 'Runs the second action if the first raises an IO exception.' },
      { type: 'ReadP', description: 'Combines possible parses.' },
    ],
    example: {
      code: 'empty <|> Just 8 <|> Just 9\n-- Just 8\n\n[1] <|> [2]\n-- [1,2]',
      imports: 'import Control.Applicative',
    },
    detail:
      'Compatible Alt and Plus operations match `<|>` and `empty`. The superclass in base is Applicative. Choice need not be left-biased.',
  },
  MonadPlus: {
    kind: 'class',
    package: 'base',
    module: 'Control.Monad',
    operations: ['mzero', 'mplus'],
    description: 'Use failure and associative choice together with dependent sequencing.',
    definition:
      'class (Alternative m, Monad m) =>\n      MonadPlus m where\n  mzero :: m a\n  mzero = empty\n  mplus :: m a -> m a -> m a\n  mplus = (<|>)',
    alternative: 'No methods are required. Both have defaults.',
    laws: [
      { name: 'Left zero', equation: 'mzero >>= k = mzero' },
      { name: 'Right zero (documented expectation)', equation: 'v >> mzero = mzero' },
      { name: 'Monoid identity', equation: 'mplus mzero m = m = mplus m mzero' },
      { name: 'Associativity', equation: 'mplus (mplus x y) z = mplus x (mplus y z)' },
    ],
    instances: [
      { type: 'Maybe', description: 'Keeps the first Just. If both sides fail, the result is Nothing.' },
      { type: '[]', description: 'Concatenates both lists in order.' },
      { type: 'ReadP', description: 'Backtracks across possible parses.' },
    ],
    example: {
      code: '[1..5] >>= \\n ->\n  if even n then pure n else mzero\n-- [2,4]',
      imports: 'import Control.Monad',
    },
    detail:
      'The zero equations are the expectations in Control.Monad. Observable effects such as IO can complicate right zero. Left catch and distribution are distinct stronger conventions.',
  },
  MonadFail: {
    kind: 'class',
    package: 'base',
    module: 'Control.Monad.Fail',
    operations: ['fail'],
    description: 'Handle a failed pattern match in do notation inside the computation.',
    definition: 'class Monad m => MonadFail m where\n  fail :: String -> m a',
    alternative: '',
    laws: [{ name: 'Left zero', equation: 'fail msg >>= k = fail msg' }],
    instances: [
      { type: 'Maybe', description: 'Returns Nothing.' },
      { type: '[]', description: 'Produces no results.' },
      { type: 'IO', description: 'Raises an IO error with the message.' },
    ],
    example: { code: 'fail "no match" :: Maybe Int\n-- Nothing', imports: '' },
    detail:
      'A refutable pattern such as `Just x <- action` may need MonadFail. An ordinary variable pattern always matches.',
  },
  MonadFix: {
    kind: 'class',
    package: 'base',
    module: 'Control.Monad.Fix',
    operations: ['mfix'],
    description: 'Feed the eventual result back into a computation through a lazy fixed point.',
    definition: 'class Monad m => MonadFix m where\n  mfix :: (a -> m a) -> m a',
    alternative: '',
    laws: [
      { name: 'Purity', equation: 'mfix (pure . h) = pure (fix h)' },
      {
        name: 'Left shrinking',
        equation: 'mfix (\\x -> a >>= \\y -> f x y) = a >>= \\y -> mfix (\\x -> f x y)',
      },
      { name: 'Sliding (strict h)', equation: 'mfix (fmap h . f) = fmap h (mfix (f . h))' },
      { name: 'Nesting', equation: 'mfix (\\x -> mfix (\\y -> f x y)) = mfix (\\x -> f x x)' },
    ],
    instances: [
      { type: 'Maybe', description: 'Can tie a knot inside Just.' },
      { type: 'IO', description: 'Executes the action once and shares its result.' },
      { type: 'Identity', description: 'Reduces to an ordinary lazy fixed point.' },
    ],
    example: {
      code: 'fmap (take 4) (mfix (\\xs -> Just (1:xs)))\n-- Just [1,1,1,1]',
      imports: 'import Control.Monad.Fix',
    },
    detail:
      'Demanding the feedback value before producing any output can cause divergence. This class supports recursive do notation.',
  },
  MonadZip: {
    kind: 'class',
    package: 'base',
    module: 'Control.Monad.Zip',
    operations: ['mzip'],
    description: 'Combine matching positions from two monadic structures.',
    definition: 'class Monad m => MonadZip m where\n  mzip :: m a -> m b -> m (a,b)',
    alternative: 'You can define `mzipWith` instead.',
    laws: [
      { name: 'Naturality', equation: 'fmap (f *** g) (mzip x y) = mzip (fmap f x) (fmap g y)' },
      {
        name: 'Information preservation',
        equation: 'If (() <$ x) = (() <$ y), then\nmunzip (mzip x y) = (x,y)',
      },
    ],
    instances: [
      { type: '[]', description: 'Zips to the length of the shorter list.' },
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: 'NonEmpty', description: 'Zips two nonempty lists.' },
    ],
    example: { code: "mzip [1,2,3] \"ab\"\n-- [(1,'a'),(2,'b')]", imports: 'import Control.Monad.Zip' },
    detail:
      'The operator `***` acts on each half of a pair. For lists, mzip pairs corresponding positions while applicative pairing produces every combination.',
  },
  Semigroup: {
    kind: 'class',
    package: 'base',
    module: 'Data.Semigroup',
    operations: ['<>'],
    description: 'Combine two values of the same type. Grouping the operations does not affect the result.',
    definition: 'class Semigroup a where\n  (<>) :: a -> a -> a',
    alternative: 'You can define `sconcat` instead.',
    laws: [{ name: 'Associativity', equation: '(x <> y) <> z = x <> (y <> z)' }],
    instances: [
      { type: '[a]', description: 'Appends two lists.' },
      { type: 'NonEmpty a', description: 'Appends lists that must each have an element.' },
      { type: 'Sum Int', description: 'Adds the wrapped numbers.' },
      { type: 'Ordering', description: 'Keeps the first non-EQ result.' },
    ],
    example: { code: '"type" <> "class"\n-- "typeclass"', imports: '' },
    detail:
      'A semigroup can combine one or more values. A nonempty list has an associative append but no empty list of the same type.',
  },
  Monoid: {
    kind: 'class',
    package: 'base',
    module: 'Data.Monoid',
    operations: ['mempty'],
    description:
      'Equip an associative operation with an identity, allowing even an empty collection to fold.',
    definition: 'class Semigroup a => Monoid a where\n  mempty :: a',
    alternative: 'You can define `mconcat` instead. The default `mappend` is `(<>)`.',
    laws: [
      { name: 'Left identity', equation: 'mempty <> x = x' },
      { name: 'Right identity', equation: 'x <> mempty = x' },
      { name: 'Concatenation', equation: 'mconcat xs = foldr (<>) mempty xs' },
    ],
    instances: [
      { type: '[a]', description: 'Uses the empty list.' },
      { type: 'Sum Int', description: 'The identity for addition is zero.' },
      { type: 'Product Int', description: 'The identity for multiplication is one.' },
      { type: 'Ordering', description: 'EQ lets the next comparison decide.' },
    ],
    example: { code: 'mconcat ["type", mempty, "class"]\n-- "typeclass"', imports: '' },
    detail:
      'The same underlying type can carry several monoids. Sum and Product select different operations and identities for numbers.',
  },
  Semigroupal: {
    kind: 'presentation',
    source: { kind: 'class', id: 'Apply' },
    operations: ['pair'],
    description: 'Pair the results of two existing computations. This presents Apply using products.',
    definition: 'pair :: Apply f => f a -> f b -> f (a,b)\npair = liftF2 (,)',
    alternative: 'Equivalent interface: a Functor with `pair`.',
    laws: [
      { name: 'Naturality', equation: 'fmap (f *** g) (pair x y) = pair (fmap f x) (fmap g y)' },
      { name: 'Associativity', equation: 'fmap assoc (pair (pair x y) z) = pair x (pair y z)' },
    ],
    instances: [
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: '[]', description: 'Combines every possible result in list order.' },
      { type: 'IntMap', description: 'Combines values only at matching keys.' },
    ],
    example: {
      code: 'liftF2 (,) (Just 3) (Just True)\n-- Just (3,True)',
      imports: 'import Data.Functor.Apply',
    },
    detail:
      'Here `assoc ((a,b),c) = (a,(b,c))` and `(f *** g) (a,b) = (f a,g b)`. Recover application with `fmap (uncurry ($)) (pair fs xs)`.',
  },
  Monoidal: {
    kind: 'presentation',
    source: {
      kind: 'paper',
      title: 'McBride & Paterson',
      url: 'https://www.staff.city.ac.uk/~ross/papers/Applicative.pdf#page=10',
    },
    operations: ['unit', 'pair'],
    description:
      'Add a unit to product pairing. This is the strong lax monoidal presentation of Applicative.',
    definition:
      'unit :: Applicative f => f ()\nunit = pure ()\n\npair :: Applicative f => f a -> f b -> f (a,b)\npair = liftA2 (,)',
    alternative: 'Equivalent interface: a Functor with `pair` and `unit`.',
    laws: [
      { name: 'Naturality', equation: 'fmap (f *** g) (pair x y) = pair (fmap f x) (fmap g y)' },
      { name: 'Associativity', equation: 'fmap assoc (pair (pair x y) z) = pair x (pair y z)' },
      { name: 'Left unit', equation: 'fmap snd (pair unit x) = x' },
      { name: 'Right unit', equation: 'fmap fst (pair x unit) = x' },
    ],
    instances: [
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: '[]', description: 'Combines every possible result in list order.' },
      { type: 'IO', description: 'Performs actions in sequence.' },
      { type: 'Const m', description: 'Uses the underlying monoid for the unit and product.' },
    ],
    example: {
      code: 'let unit = Just ()\nfmap (const 7) unit\n-- Just 7\n\nliftA2 (,) (Just 1) (Just 2)\n-- Just (1,2)',
      imports: 'import Control.Applicative',
    },
    detail:
      'Recover `pure a = fmap (const a) unit`. Here `assoc ((a,b),c) = (a,(b,c))` and `(f *** g) (a,b) = (f a,g b)`. Recover application with `fmap (uncurry ($)) (pair fs xs)`.',
  },
  'Sum pairing': {
    kind: 'presentation',
    source: { kind: 'class', id: 'Alt' },
    operations: ['branch'],
    description:
      'Tag each alternative with Left or Right before combining them. This is the sum presentation of Alt.',
    definition:
      'branch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)',
    alternative: 'Recover choice with `fmap (either id id) (branch x y)`.',
    laws: [
      { name: 'Associativity', equation: '(u <!> v) <!> w = u <!> (v <!> w)' },
      { name: 'Naturality', equation: 'f <$> (u <!> v) = (f <$> u) <!> (f <$> v)' },
    ],
    instances: [
      { type: 'Maybe', description: 'Keeps the first Just. If both sides fail, the result is Nothing.' },
      { type: '[]', description: 'Concatenates both lists in order.' },
      { type: 'IntMap', description: 'Takes a left-biased union of keys.' },
    ],
    example: {
      code: "(Left <$> [1]) <!> (Right <$> \"ab\")\n-- [Left 1,Right 'a',Right 'b']",
      imports: 'import Data.Functor.Alt',
    },
    detail:
      'The laws here use recovered choice. Equivalently, branch is natural in both arguments and associative up to reassociating nested Either values.',
  },
  'Sum unit': {
    kind: 'presentation',
    source: { kind: 'class', id: 'Plus' },
    operations: ['none', 'branch'],
    description: 'Use Void as the unit of Either. This adds an impossible alternative to sum pairing.',
    definition:
      'none :: Plus f => f Void\nnone = zero\n\nbranch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)',
    alternative: 'Recover `zero = fmap absurd none`.',
    laws: [
      { name: 'Associativity', equation: '(u <!> v) <!> w = u <!> (v <!> w)' },
      { name: 'Naturality', equation: 'f <$> (u <!> v) = (f <$> u) <!> (f <$> v)' },
      { name: 'Left unit', equation: 'fmap (either absurd id) (branch none v) = v' },
      { name: 'Right unit', equation: 'fmap (either id absurd) (branch v none) = v' },
    ],
    instances: [
      { type: 'Maybe', description: 'Nothing is the identity for choice.' },
      { type: '[]', description: 'The empty list is the identity.' },
      { type: 'IntMap', description: 'An empty map contributes no keys.' },
    ],
    example: {
      code: 'let none = zero :: Maybe Void\nfmap absurd none <!> Just 5\n-- Just 5',
      imports: 'import Data.Functor.Plus\nimport Data.Void',
    },
    detail:
      'Void has no defined inhabitants. The function `absurd :: Void -> a` changes the result type of the empty branch. This construction assumes natural choice and zero.',
  },
  Join: {
    kind: 'presentation',
    source: { kind: 'class', id: 'Bind' },
    operations: ['join'],
    description:
      'Collapse two nested layers into one. This is semigroup multiplication under functor composition.',
    definition: 'join :: Bind m => m (m a) -> m a\njoin x = x >>- id',
    alternative: 'Recover `m >>- k = join (fmap k m)`.',
    laws: [
      { name: 'Associativity', equation: 'join . join = join . fmap join' },
      { name: 'Naturality', equation: 'fmap f . join = join . fmap (fmap f)' },
    ],
    instances: [
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: '[]', description: 'Combines every possible result in list order.' },
      { type: 'IntMap', description: 'Combines values only at matching keys.' },
    ],
    example: { code: 'join [[1,2], [3]]\n-- [1,2,3]', imports: 'import Data.Functor.Bind' },
    detail:
      'Use the Apply operation induced by bind. This form and product pairing describe different operations. Join removes a layer while pair combines results.',
  },
  'Unit & join': {
    kind: 'presentation',
    source: { kind: 'class', id: 'Monad' },
    operations: ['pure', 'join'],
    description:
      'Monad is a monoid under endofunctor composition. The unit injects a value and join flattens nesting.',
    definition:
      'unitM :: Monad m => a -> m a\nunitM = pure\n\njoin :: Monad m => m (m a) -> m a\njoin x = x >>= id',
    alternative: 'Recover `m >>= k = join (fmap k m)`.',
    laws: [
      { name: 'Associativity', equation: 'join . join = join . fmap join' },
      { name: 'Left unit', equation: 'join . pure = id' },
      { name: 'Right unit', equation: 'join . fmap pure = id' },
      { name: 'Naturality', equation: 'fmap f . join = join . fmap (fmap f)' },
    ],
    instances: [
      { type: 'Maybe', description: 'A missing value propagates as Nothing.' },
      { type: '[]', description: 'Combines every possible result in list order.' },
      { type: 'Either e', description: 'Stops at the first Left.' },
      { type: 'IO', description: 'Performs actions in sequence.' },
    ],
    example: { code: 'join (Just (Just 4))\n-- Just 4', imports: 'import Control.Monad (join)' },
    detail:
      'The unit transformation goes from the identity functor to m. Here unitM names the inherited pure operation. The signature of join is its derived Monad version.',
  },
  Foldable: {
    kind: 'class',
    package: 'base',
    module: 'Data.Foldable',
    operations: ['foldMap'],
    description: 'Summarize a structure by combining its elements in a consistent order.',
    definition: 'class Foldable t where\n  foldMap :: Monoid m => (a -> m) -> t a -> m',
    alternative: 'You can define `foldr` instead.',
    laws: [
      { name: 'Right fold', equation: 'foldr f z t = appEndo (foldMap (Endo . f) t) z' },
      { name: 'Left fold', equation: 'foldl f z t = appEndo (getDual (foldMap (Dual . Endo . flip f) t)) z' },
      { name: 'Consistency', equation: 'fold t = foldMap id t' },
    ],
    instances: [
      { type: '[]', description: 'Combines elements from left to right.' },
      { type: 'Maybe', description: 'Contributes zero or one value.' },
      { type: '(,) e', description: 'Visits only the second position.' },
      { type: 'NonEmpty', description: 'Visits at least one element.' },
    ],
    example: { code: 'foldMap show [1,2,3]\n-- "123"', imports: '' },
    detail:
      'Empty structures contribute mempty. Endo wraps an endomorphism, and Dual reverses the order of the monoid operation.',
  },
  Foldable1: {
    kind: 'class',
    package: 'base',
    module: 'Data.Foldable1',
    operations: ['foldMap1'],
    description: 'Fold a nonempty structure using a Semigroup. There is no empty case to handle.',
    definition: 'class Foldable t => Foldable1 t where\n  foldMap1 :: Semigroup m => (a -> m) -> t a -> m',
    alternative: 'You can define `foldrMap1` instead.',
    laws: [
      { name: 'Consistency for monoids', equation: 'foldMap1 f t = foldMap f t' },
      { name: 'Reduction', equation: 'fold1 t = foldMap1 id t' },
      { name: 'Order', equation: 'foldMap1 f t = sconcat (fmap f (toNonEmpty t))' },
    ],
    instances: [
      { type: 'NonEmpty', description: 'The result always has at least one element.' },
      { type: 'Identity', description: 'Contains exactly one value.' },
      { type: '(,) e', description: 'Visits only the second position.' },
    ],
    example: {
      code: 'foldMap1 show (1 :| [2,3])\n-- "123"',
      imports: 'import Data.Foldable1\nimport Data.List.NonEmpty (NonEmpty(..))',
    },
    detail:
      'Foldable1 is in base since 4.18. Its extra guarantee on the structure allows a weaker constraint on the accumulator.',
  },
  Traversable: {
    kind: 'class',
    package: 'base',
    module: 'Data.Traversable',
    operations: ['traverse'],
    description: 'Run an effect at each position and rebuild the original shape inside the effect.',
    definition:
      'class (Functor t, Foldable t) =>\n      Traversable t where\n  traverse :: Applicative f =>\n    (a -> f b) -> t a -> f (t b)',
    alternative: 'You can define `sequenceA` instead.',
    laws: [
      { name: 'Identity', equation: 'traverse Identity = Identity' },
      {
        name: 'Composition',
        equation: 'traverse (Compose . fmap g . f) = Compose . fmap (traverse g) . traverse f',
      },
      {
        name: 'Naturality',
        equation: 'h . traverse f = traverse (h . f)\n-- for applicative transformations h',
      },
      { name: 'Coherence', equation: 'fmap = fmapDefault\nfoldMap = foldMapDefault' },
    ],
    instances: [
      { type: '[]', description: 'Visits elements from left to right.' },
      { type: 'Maybe', description: 'Nothing requires no effects.' },
      { type: '(,) e', description: 'Visits only the second position.' },
      { type: 'Either e', description: 'Traverses the Right branch.' },
    ],
    example: {
      code: 'traverse (\\x -> if x > 0 then Just x else Nothing) [1,2]\n-- Just [1,2]',
      imports: '',
    },
    detail:
      'The Applicative constraint belongs to the effect f. The container t needs Functor and Foldable instances.',
  },
  Traversable1: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Semigroup.Traversable',
    operations: ['traverse1'],
    description: 'Traverse at least one element, so the effect only needs Apply.',
    definition:
      'class (Foldable1 t, Traversable t) =>\n      Traversable1 t where\n  traverse1 :: Apply f =>\n    (a -> f b) -> t a -> f (t b)',
    alternative: 'You can define `sequence1` instead.',
    laws: [
      { name: 'Identity', equation: 'traverse1 Identity = Identity' },
      { name: 'Naturality for Apply transformations', equation: 'h . traverse1 f = traverse1 (h . f)' },
      { name: 'Agreement for compatible effects', equation: 'traverse1 f t = traverse f t' },
      {
        name: 'Composition',
        equation: 'traverse1 (Compose . fmap g . f) = Compose . fmap (traverse1 g) . traverse1 f',
      },
    ],
    instances: [
      { type: 'NonEmpty', description: 'The result always has at least one element.' },
      { type: 'Identity', description: 'Contains exactly one value.' },
      { type: '(,) e', description: 'Visits only the second position.' },
    ],
    example: {
      code: 'traverse1 Just (1 :| [2,3])\n-- Just (1 :| [2,3])',
      imports: 'import Data.Semigroup.Traversable\nimport Data.List.NonEmpty (NonEmpty(..))',
    },
    detail:
      'A traversal of an empty structure would have to manufacture an effect. Nonemptiness means the first element can supply it.',
  },
  Bifunctor: {
    kind: 'class',
    package: 'base',
    module: 'Data.Bifunctor',
    operations: ['bimap'],
    description: 'Map covariantly over both parameters of a two-argument type constructor.',
    definition:
      'class (forall a. Functor (p a)) =>\n      Bifunctor p where\n  bimap :: (a -> b) -> (c -> d) -> p a c -> p b d',
    alternative: 'Alternatively, define both `first` and `second`.',
    laws: [
      { name: 'Identity', equation: 'bimap id id = id' },
      { name: 'Composition', equation: 'bimap (f . g) (h . i) = bimap f h . bimap g i' },
      { name: 'Superclass coherence', equation: 'second = fmap' },
    ],
    instances: [
      { type: 'Either', description: 'Acts on the branch that is present.' },
      { type: '(,)', description: 'Uses both positions of a pair.' },
    ],
    example: { code: 'bimap length (+1) ("hi", 3)\n-- (2,4)', imports: 'import Data.Bifunctor' },
    detail:
      'Since base 4.18, fixing any first argument must give a Functor. The graph shows this quantified requirement with one edge.',
  },
  Bifoldable: {
    kind: 'class',
    package: 'base',
    module: 'Data.Bifoldable',
    operations: ['bifoldMap'],
    description: 'Map both parameter positions to a common monoid and combine the contributions.',
    definition:
      'class Bifoldable t where\n  bifoldMap :: Monoid m =>\n    (a -> m) -> (b -> m) -> t a b -> m',
    alternative: 'You can define `bifoldr` instead.',
    laws: [
      { name: 'Reduction', equation: 'bifold = bifoldMap id id' },
      { name: 'Right fold', equation: 'bifoldMap f g = bifoldr ((<>) . f) ((<>) . g) mempty' },
      { name: 'With Bifunctor', equation: 'bifoldMap f g = bifold . bimap f g' },
    ],
    instances: [
      { type: 'Either', description: 'Acts on the branch that is present.' },
      { type: '(,)', description: 'Uses both positions of a pair.' },
    ],
    example: { code: 'bifoldMap show id (3," apples")\n-- "3 apples"', imports: 'import Data.Bifoldable' },
    detail: '',
  },
  Bitraversable: {
    kind: 'class',
    package: 'base',
    module: 'Data.Bitraversable',
    operations: ['bitraverse'],
    description: 'Traverse both parameters using the same applicative effect.',
    definition:
      'class (Bifunctor t, Bifoldable t) =>\n      Bitraversable t where\n  bitraverse :: Applicative f =>\n    (a -> f c) -> (b -> f d) -> t a b -> f (t c d)',
    alternative: '`bisequenceA` is a derived helper.',
    laws: [
      { name: 'Identity', equation: 'bitraverse Identity Identity = Identity' },
      {
        name: 'Naturality for applicative transformations',
        equation: 'h . bitraverse f g = bitraverse (h . f) (h . g)',
      },
      {
        name: 'Composition',
        equation:
          'bitraverse (Compose . fmap h . f) (Compose . fmap k . g) = Compose . fmap (bitraverse h k) . bitraverse f g',
      },
    ],
    instances: [
      { type: 'Either', description: 'Acts on the branch that is present.' },
      { type: '(,)', description: 'Uses both positions of a pair.' },
    ],
    example: {
      code: 'bitraverse Just Just (1,True)\n-- Just (1,True)',
      imports: 'import Data.Bitraversable',
    },
    detail: '',
  },
  Extend: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Functor.Extend',
    operations: ['extended'],
    description: 'Compute a new result at each position by inspecting its surrounding context.',
    definition: 'class Functor w => Extend w where\n  extended :: (w a -> b) -> w a -> w b',
    alternative: 'You can define `duplicated` instead.',
    laws: [
      { name: 'Coassociativity', equation: 'duplicated . duplicated = fmap duplicated . duplicated' },
      { name: 'Extension', equation: 'extended f . extended g = extended (f . extended g)' },
      { name: 'Coherence', equation: 'extended f = fmap f . duplicated\nduplicated = extended id' },
    ],
    instances: [
      { type: '[]', description: 'Each position sees the suffix starting there.' },
      { type: 'Maybe', description: 'There is no observation position in Nothing.' },
      { type: 'Identity', description: 'Contains exactly one value.' },
      { type: 'NonEmpty', description: 'The result always has at least one element.' },
    ],
    example: { code: 'extended length [1,2,3]\n-- [3,2,1]', imports: 'import Data.Functor.Extend' },
    detail:
      'The dual of Bind. A possibly empty list has no total way to extract its first element, but it can still expose all suffixes.',
  },
  Comonad: {
    kind: 'class',
    package: 'comonad',
    module: 'Control.Comonad',
    operations: ['extract', 'extend'],
    description: 'Observe a focused value and extend a context-dependent calculation to every focus.',
    definition:
      'class Functor w => Comonad w where\n  extract :: w a -> a\n  extend :: (w a -> b) -> w a -> w b',
    alternative: 'You can replace `extend` with `duplicate`.',
    laws: [
      { name: 'Left counit', equation: 'extract . duplicate = id' },
      { name: 'Right counit', equation: 'fmap extract . duplicate = id' },
      { name: 'Coassociativity', equation: 'duplicate . duplicate = fmap duplicate . duplicate' },
      { name: 'Coherence', equation: 'extend f = fmap f . duplicate' },
    ],
    instances: [
      { type: 'NonEmpty', description: 'Observes the head and extends over nonempty suffixes.' },
      { type: 'Identity', description: 'Contains exactly one value.' },
      { type: '(,) e', description: 'Observes a value paired with a fixed environment.' },
    ],
    example: {
      code: 'extract (1 :| [2,3])\n-- 1',
      imports: 'import Control.Comonad\nimport Data.List.NonEmpty (NonEmpty(..))',
    },
    detail:
      'Comonad is the categorical dual of Monad. Control.Comonad declares Functor as its superclass, with no Extend constraint.',
  },
  Semigroupoid: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Semigroupoid',
    operations: ['o'],
    description: 'Compose arrows with matching endpoints. No identity arrow is required.',
    definition: 'class Semigroupoid c where\n  o :: c b d -> c a b -> c a d',
    alternative: '',
    laws: [{ name: 'Associativity', equation: 'o h (o g f) = o (o h g) f' }],
    instances: [
      { type: '(->)', description: 'Ordinary functions.' },
      { type: 'Kleisli Maybe', description: 'Functions that can return Nothing.' },
      { type: 'Kleisli []', description: 'Functions with zero or more possible results.' },
      { type: '(,)', description: 'Composition retains the two outer endpoints.' },
    ],
    example: { code: 'o (+1) (*2) 3\n-- 7', imports: 'import Data.Semigroupoid' },
    detail:
      'A semigroupoid with one object behaves like a semigroup. A Kleisli arrow only needs Bind for composition.',
  },
  Category: {
    kind: 'class',
    package: 'base',
    module: 'Control.Category',
    operations: ['id', '(.)'],
    description: 'Compose compatible arrows and provide an identity at every object.',
    definition: 'class Category c where\n  id  :: c a a\n  (.) :: c b d -> c a b -> c a d',
    alternative: '',
    laws: [
      { name: 'Associativity', equation: 'h . (g . f) = (h . g) . f' },
      { name: 'Left identity', equation: 'id . f = f' },
      { name: 'Right identity', equation: 'f . id = f' },
    ],
    instances: [
      { type: '(->)', description: 'Ordinary functions.' },
      { type: 'Kleisli Maybe', description: 'Functions that can return Nothing.' },
      { type: 'Kleisli []', description: 'Functions with zero or more possible results.' },
    ],
    example: { code: '(C.id C.. (+1)) 4\n-- 5', imports: 'import qualified Control.Category as C' },
    detail:
      'The actual class is kind-polymorphic. The simpler signature here suppresses the kind annotation. No Semigroupoid instance is required by base.',
  },
  Arrow: {
    kind: 'class',
    package: 'base',
    module: 'Control.Arrow',
    operations: ['arr', 'first'],
    description: 'Embed functions into a category and run an arrow on one component of a pair.',
    definition:
      'class Category a => Arrow a where\n  arr :: (b -> c) -> a b c\n  first :: a b c -> a (b,d) (c,d)',
    alternative: 'You can replace `first` with `(***)`.',
    laws: [
      { name: 'Identity', equation: 'arr id = id' },
      { name: 'Composition', equation: 'arr (f >>> g) = arr f >>> arr g' },
      { name: 'Lifting', equation: 'first (arr f) = arr (first f)' },
      { name: 'Sequencing', equation: 'first (f >>> g) = first f >>> first g' },
      { name: 'Projection', equation: 'first f >>> arr fst = arr fst >>> f' },
      { name: 'Independence', equation: 'first f >>> arr (id *** g) = arr (id *** g) >>> first f' },
      { name: 'Reassociation', equation: 'first (first f) >>> arr assoc = arr assoc >>> first f' },
    ],
    instances: [
      { type: '(->)', description: 'Ordinary functions.' },
      { type: 'Kleisli Maybe', description: 'Functions that can return Nothing.' },
      { type: 'Kleisli []', description: 'Functions with zero or more possible results.' },
    ],
    example: { code: 'first (+1) (3, "ok")\n-- (4,"ok")', imports: 'import Control.Arrow' },
    detail:
      'Use the standard reassociation of tuples, `assoc ((a,b),c) = (a,(b,c))`. Its inverse is unassoc.',
  },
  ArrowChoice: {
    kind: 'class',
    package: 'base',
    module: 'Control.Arrow',
    operations: ['left'],
    description: 'Route a sum through different arrows according to its constructor.',
    definition: 'class Arrow a => ArrowChoice a where\n  left :: a b c -> a (Either b d) (Either c d)',
    alternative: 'You can define `(+++)` instead.',
    laws: [
      { name: 'Lifting', equation: 'left (arr f) = arr (left f)' },
      { name: 'Sequencing', equation: 'left (f >>> g) = left f >>> left g' },
      { name: 'Injection', equation: 'f >>> arr Left = arr Left >>> left f' },
      { name: 'Independence', equation: 'left f >>> arr (id +++ g) = arr (id +++ g) >>> left f' },
      { name: 'Reassociation', equation: 'left (left f) >>> arr assocSum = arr assocSum >>> left f' },
    ],
    instances: [
      { type: '(->)', description: 'Ordinary functions.' },
      { type: 'Kleisli Maybe', description: 'Functions that can return Nothing.' },
      { type: 'Kleisli []', description: 'Functions with zero or more possible results.' },
    ],
    example: { code: '((+1) ||| length) (Right "hi")\n-- 2', imports: 'import Control.Arrow' },
    detail:
      'Here assocSum converts Either (Either a b) c into Either a (Either b c) without changing the selected case.',
  },
  ArrowApply: {
    kind: 'class',
    package: 'base',
    module: 'Control.Arrow',
    operations: ['app'],
    description: 'Accept an arrow as part of the input and apply it dynamically.',
    definition: 'class Arrow a => ArrowApply a where\n  app :: a (a b c, b) c',
    alternative: '',
    laws: [
      { name: 'Evaluation', equation: 'first (arr (\\x -> arr (\\y -> (x,y)))) >>> app = id' },
      { name: 'Input composition', equation: 'first (arr (g >>>)) >>> app = second g >>> app' },
      { name: 'Output composition', equation: 'first (arr (>>> h)) >>> app = app >>> h' },
    ],
    instances: [
      { type: '(->)', description: 'Ordinary functions.' },
      { type: 'Kleisli Maybe', description: 'Functions that can return Nothing.' },
      { type: 'Kleisli []', description: 'Functions with zero or more possible results.' },
    ],
    example: { code: 'app ((*2), 6)\n-- 12', imports: 'import Control.Arrow' },
    detail:
      'ArrowApply supports dynamic selection. The ArrowMonad wrapper uses this power to implement bind.',
  },
  ArrowLoop: {
    kind: 'class',
    package: 'base',
    module: 'Control.Arrow',
    operations: ['loop'],
    description: 'Feed part of an output back as input using a lazy feedback loop.',
    definition: 'class Arrow a => ArrowLoop a where\n  loop :: a (b,d) (c,d) -> a b c',
    alternative: '',
    laws: [
      { name: 'Extension', equation: 'loop (arr f) = arr (\\b -> fst (fix (\\ ~(_,d) -> f (b,d))))' },
      { name: 'Left tightening', equation: 'loop (first h >>> f) = h >>> loop f' },
      { name: 'Right tightening', equation: 'loop (f >>> first h) = loop f >>> h' },
      { name: 'Sliding', equation: 'loop (f >>> arr (id *** k)) = loop (arr (id *** k) >>> f)' },
      { name: 'Vanishing', equation: 'loop (loop f) = loop (arr unassoc >>> f >>> arr assoc)' },
      { name: 'Superposing', equation: 'second (loop f) = loop (arr assoc >>> second f >>> arr unassoc)' },
    ],
    instances: [
      { type: '(->)', description: 'Ties a lazy recursive knot.' },
      { type: 'Kleisli Maybe', description: 'Uses the MonadFix instance of Maybe.' },
    ],
    example: { code: 'loop (\\(x,y) -> (y + 1, x * 2)) 3\n-- 7', imports: 'import Control.Arrow' },
    detail:
      'Use the standard reassociation of tuples, `assoc ((a,b),c) = (a,(b,c))`. Its inverse is unassoc.',
  },
  ArrowZero: {
    kind: 'class',
    package: 'base',
    module: 'Control.Arrow',
    operations: ['zeroArrow'],
    description: 'Represent an arrow that produces no successful result.',
    definition: 'class Arrow a => ArrowZero a where\n  zeroArrow :: a b c',
    alternative: 'No standalone equations are specified in Control.Arrow.',
    laws: [{ name: 'When ArrowPlus is present', equation: 'zeroArrow <+> f = f\nf <+> zeroArrow = f' }],
    instances: [
      { type: 'Kleisli Maybe', description: 'Uses Nothing for failure and first success for choice.' },
      { type: 'Kleisli []', description: 'Uses no results for failure and concatenation for choice.' },
    ],
    example: { code: 'runKleisli zeroArrow 3 :: Maybe Int\n-- Nothing', imports: 'import Control.Arrow' },
    detail: '',
  },
  ArrowPlus: {
    kind: 'class',
    package: 'base',
    module: 'Control.Arrow',
    operations: ['<+>'],
    description: 'Combine arrows with the same input and output types using associative choice.',
    definition: 'class ArrowZero a => ArrowPlus a where\n  (<+>) :: a b c -> a b c -> a b c',
    alternative: '',
    laws: [
      { name: 'Associativity', equation: '(f <+> g) <+> h = f <+> (g <+> h)' },
      { name: 'Identity', equation: 'zeroArrow <+> f = f = f <+> zeroArrow' },
    ],
    instances: [
      { type: 'Kleisli Maybe', description: 'Uses Nothing for failure and first success for choice.' },
      { type: 'Kleisli []', description: 'Uses no results for failure and concatenation for choice.' },
    ],
    example: {
      code: 'let f = Kleisli (\\x -> [x])\nrunKleisli (f <+> f) 4\n-- [4,4]',
      imports: 'import Control.Arrow',
    },
    detail: '',
  },
  Contravariant: {
    kind: 'class',
    package: 'base',
    module: 'Data.Functor.Contravariant',
    operations: ['contramap'],
    description: 'Adapt a consumer by transforming values before it receives them.',
    definition: 'class Contravariant f where\n  contramap :: (b -> a) -> f a -> f b',
    alternative: '',
    laws: [
      { name: 'Identity', equation: 'contramap id = id' },
      { name: 'Composition', equation: 'contramap (g . f) = contramap f . contramap g' },
    ],
    instances: [
      { type: 'Predicate', description: 'Consumes a value to produce a Boolean.' },
      { type: 'Comparison', description: 'Compares two inputs.' },
      { type: 'Equivalence', description: 'Checks whether two inputs are equivalent.' },
      { type: 'Op r', description: 'Pre-composes a function whose result type is fixed.' },
    ],
    example: {
      code: 'let p = contramap length (Predicate even)\ngetPredicate p "hi"\n-- True',
      imports: 'import Data.Functor.Contravariant',
    },
    detail: '',
  },
  Divise: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Functor.Contravariant.Divise',
    operations: ['divise'],
    description:
      'Split one input and feed both pieces to consumers. This is the contravariant counterpart of Apply.',
    definition: 'class Contravariant f => Divise f where\n  divise :: (a -> (b,c)) -> f b -> f c -> f a',
    alternative: '',
    laws: [
      { name: 'Associativity of splitting', equation: 'both (both x y) z = both x (both y z)' },
      { name: 'With compatible Divisible', equation: 'divise = divide' },
    ],
    instances: [
      { type: 'Predicate', description: 'Consumes a value to produce a Boolean.' },
      { type: 'Comparison', description: 'Compares two inputs.' },
      { type: 'Equivalence', description: 'Checks whether two inputs are equivalent.' },
    ],
    example: {
      code: 'let p = divise id (Predicate even) (Predicate odd)\ngetPredicate p (2,3)\n-- True',
      imports: 'import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divise',
    },
    detail: 'In the law, `both = divise (\\x -> (x,x))` sends the same value to both consumers.',
  },
  Divisible: {
    kind: 'class',
    package: 'contravariant',
    module: 'Data.Functor.Contravariant.Divisible',
    operations: ['divide', 'conquer'],
    description: 'Combine two consumers and provide a neutral consumer that ignores its input.',
    definition:
      'class Contravariant f => Divisible f where\n  divide :: (a -> (b,c)) -> f b -> f c -> f a\n  conquer :: f a',
    alternative: '',
    laws: [
      { name: 'Associativity of splitting', equation: 'both (both x y) z = both x (both y z)' },
      { name: 'Left unit', equation: 'both conquer x = x' },
      { name: 'Right unit', equation: 'both x conquer = x' },
    ],
    instances: [
      { type: 'Predicate', description: 'Consumes a value to produce a Boolean.' },
      { type: 'Comparison', description: 'Compares two inputs.' },
      { type: 'Equivalence', description: 'Checks whether two inputs are equivalent.' },
    ],
    example: {
      code: 'let p = divide id (Predicate even) conquer\ngetPredicate p (4,False)\n-- True',
      imports: 'import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divisible',
    },
    detail:
      'In the laws, `both = divide (\\x -> (x,x))`. For predicates, both is conjunction and conquer always returns True.',
  },
  Decide: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Functor.Contravariant.Decide',
    operations: ['decide'],
    description: 'Route each input to one of two consumers. This is the contravariant counterpart of Alt.',
    definition: 'class Contravariant f => Decide f where\n  decide :: (a -> Either b c) -> f b -> f c -> f a',
    alternative: '',
    laws: [
      { name: 'Reassociation', equation: 'route (route x y) z = contramap assocSum (route x (route y z))' },
      { name: 'With compatible Decidable', equation: 'decide = choose' },
    ],
    instances: [
      { type: 'Predicate', description: 'Consumes a value to produce a Boolean.' },
      { type: 'Comparison', description: 'Compares two inputs.' },
      { type: 'Equivalence', description: 'Checks whether two inputs are equivalent.' },
    ],
    example: {
      code: 'let p = decide id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Right "")\n-- True',
      imports: 'import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Decide',
    },
    detail:
      'Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right.',
  },
  Conclude: {
    kind: 'class',
    package: 'semigroupoids',
    module: 'Data.Functor.Contravariant.Conclude',
    operations: ['conclude'],
    description: 'Give a consumer an impossible input as the identity for routing.',
    definition: 'class Decide f => Conclude f where\n  conclude :: (a -> Void) -> f a',
    alternative: '',
    laws: [
      { name: 'Left unit', equation: 'route none x = contramap (either absurd id) x' },
      { name: 'Right unit', equation: 'route x none = contramap (either id absurd) x' },
    ],
    instances: [
      { type: 'Predicate', description: 'Consumes a value to produce a Boolean.' },
      { type: 'Comparison', description: 'Compares two inputs.' },
      { type: 'Equivalence', description: 'Checks whether two inputs are equivalent.' },
    ],
    example: {
      code: 'let p = decide Left (Predicate odd) (conclude id)\ngetPredicate p 5\n-- True',
      imports:
        'import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Decide\nimport Data.Functor.Contravariant.Conclude',
    },
    detail:
      'Use `route = decide id` and `none = conclude id`. A value of Void cannot be supplied, so the other consumer handles every possible input.',
  },
  Decidable: {
    kind: 'class',
    package: 'contravariant',
    module: 'Data.Functor.Contravariant.Divisible',
    operations: ['choose', 'lose'],
    description: 'Extend product consumers with a choice of branches and an impossible branch.',
    definition:
      'class Divisible f => Decidable f where\n  choose :: (a -> Either b c) -> f b -> f c -> f a\n  lose :: (a -> Void) -> f a',
    alternative: '',
    laws: [
      { name: 'Reassociation', equation: 'route (route x y) z = contramap assocSum (route x (route y z))' },
      { name: 'Left unit', equation: 'route none x = contramap (either absurd id) x' },
      { name: 'Right unit', equation: 'route x none = contramap (either id absurd) x' },
    ],
    instances: [
      { type: 'Predicate', description: 'Consumes a value to produce a Boolean.' },
      { type: 'Comparison', description: 'Compares two inputs.' },
      { type: 'Equivalence', description: 'Checks whether two inputs are equivalent.' },
    ],
    example: {
      code: 'let p = choose id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Left 4)\n-- True',
      imports: 'import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divisible',
    },
    detail:
      'Use `route = choose id` and `none = lose id`. Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right.',
  },
  Profunctor: {
    kind: 'class',
    package: 'profunctors',
    module: 'Data.Profunctor',
    operations: ['dimap'],
    description: 'Adapt the input contravariantly and the output covariantly.',
    definition: 'class Profunctor p where\n  dimap :: (a -> b) -> (c -> d) -> p b c -> p a d',
    alternative: 'Alternatively, define both `lmap` and `rmap`.',
    laws: [
      { name: 'Identity', equation: 'dimap id id = id' },
      { name: 'Composition', equation: 'dimap (f . g) (h . i) = dimap g h . dimap f i' },
      { name: 'Coherence', equation: 'dimap f g = lmap f . rmap g' },
    ],
    instances: [
      { type: '(->)', description: 'Ordinary functions.' },
      { type: 'Kleisli Maybe', description: 'Functions that can return Nothing.' },
      { type: 'Kleisli []', description: 'Functions with zero or more possible results.' },
    ],
    example: { code: 'dimap length show (+1) "cat"\n-- "4"', imports: 'import Data.Profunctor' },
    detail:
      'For functions, `dimap f g h = g . h . f`. A Bifunctor maps both arguments in the same direction.',
  },
} satisfies Record<string, Concept<keyof typeof packages>>
