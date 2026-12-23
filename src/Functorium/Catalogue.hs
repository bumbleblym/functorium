{-# LANGUAGE OverloadedStrings #-}

-- | Canonical definitions, laws, instances, links and comparison notes.
module Functorium.Catalogue (catalogue) where

import qualified Data.Map.Strict as Map
import Functorium.Model
import qualified Functorium.Functors as Functors

-- | The versioned collection consumed by the web application.
catalogue :: Catalogue
catalogue = Catalogue
  { packages = Map.fromList $ Functors.versions ++
    [ (Base, "4.22.0.0")
    , (Semigroupoids, "6.0.2")
    , (ComonadPackage, "5.0.9")
    , (ContravariantPackage, "1.5.5")
    , (Profunctors, "5.6.2")
    ]
  , concepts = Map.fromList $ Functors.entries ++
    [ ( Class Functor
      , Typeclass Base "Data.Functor" Documentation
          { operations = ["fmap"]
          , description = "Transform the values inside a context while preserving its structure."
          , definition = "class Functor f where\n  fmap :: (a -> b) -> f a -> f b"
          , alternative = ""
          , laws =
            [ Law "Identity" "fmap id x = x"
            , Law "Composition" "fmap (g . f) x = fmap g (fmap f x)"
            ]
          , instances =
            [ Instance "Maybe" "Maps over Just and preserves Nothing."
            , Instance "[]" "Maps over each element."
            , Instance "Either e" "Transforms only Right."
            , Instance "(->) r" "Post-composes the result of a function."
            , Instance "IO" "Transforms the result of an action."
            ]
          , example = Example "fmap length (Just \"Haskell\")\n-- Just 7" ""
          , detail = "The operator <$> is the infix spelling of fmap. A Functor alone cannot combine two independent contexts."
          }
      )
    , ( Class Apply
      , Typeclass Semigroupoids "Data.Functor.Apply" Documentation
          { operations = ["<.>"]
          , description = "Apply a function in one context to a value in another. Both contexts must already exist."
          , definition = "class Functor f => Apply f where\n  (<.>) :: f (a -> b) -> f a -> f b"
          , alternative = "You can define `liftF2` instead of `(<.>)`."
          , laws =
            [ Law "Composition" "(.) <$> u <.> v <.> w = u <.> (v <.> w)"
            , Law "Map the argument" "x <.> (f <$> y) = (. f) <$> x <.> y"
            , Law "Map the result" "f <$> (x <.> y) = (f .) <$> x <.> y"
            ]
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "Combines every possible result in list order."
            , Instance "IntMap" "Combines values only at matching keys."
            , Instance "Const s" "Accumulates a Semigroup s. There is no need for mempty."
            , Instance "IO" "Performs actions in sequence."
            ]
          , example = Example "(+) <$> Just 2 <.> Just 3\n-- Just 5" "import Data.Functor.Apply"
          , detail = "IntMap is a useful dividing line. Application intersects its key sets. A lawful pure would need to supply a value at every key, which this instance does not provide."
          }
      )
    , ( Class Applicative
      , Typeclass Base "Control.Applicative" Documentation
          { operations = ["pure", "<*>"]
          , description = "Lift pure values into a context and combine independent computations."
          , definition = "class Functor f => Applicative f where\n  pure  :: a -> f a\n  (<*>) :: f (a -> b) -> f a -> f b"
          , alternative = "You can define `liftA2` instead of `(<*>)`."
          , laws =
            [ Law "Identity" "pure id <*> v = v"
            , Law "Composition" "pure (.) <*> u <*> v <*> w = u <*> (v <*> w)"
            , Law "Homomorphism" "pure f <*> pure x = pure (f x)"
            , Law "Interchange" "u <*> pure y = pure ($ y) <*> u"
            ]
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "Combines every possible result in list order."
            , Instance "Either e" "Stops at the first Left."
            , Instance "IO" "Performs actions in sequence."
            , Instance "ZipList" "Zips functions and arguments pointwise. Its pure repeats a value indefinitely."
            , Instance "Const m" "Accumulates a Monoid m and uses mempty for pure."
            ]
          , example = Example "(+) <$> Just 2 <*> Just 3\n-- Just 5\n\npure 42 :: Maybe Int\n-- Just 42" ""
          , detail = "Independence means the next computation is chosen in advance. Effects can still run in order. For a lawful instance, `fmap f x = pure f <*> x`."
          }
      )
    , ( Class Alt
      , Typeclass Semigroupoids "Data.Functor.Alt" Documentation
          { operations = ["<!>"]
          , description = "Combine two alternatives of the same type with an associative choice."
          , definition = "class Functor f => Alt f where\n  (<!>) :: f a -> f a -> f a"
          , alternative = ""
          , laws =
            [ Law "Associativity" "(x <!> y) <!> z = x <!> (y <!> z)"
            , Law "Mapping preserves choice" "f <$> (x <!> y) = (f <$> x) <!> (f <$> y)"
            ]
          , instances =
            [ Instance "Maybe" "Keeps the first Just. If both sides fail, the result is Nothing."
            , Instance "[]" "Concatenates both lists in order."
            , Instance "IntMap" "Takes a left-biased union of keys."
            , Instance "NonEmpty" "Concatenation has no empty nonempty list."
            ]
          , example = Example "Nothing <!> Just 7\n-- Just 7\n\n[1,2] <!> [3]\n-- [1,2,3]" "import Data.Functor.Alt"
          , detail = "Choice on `f a` behaves like a semigroup and is preserved by fmap. With a compatible Alternative instance, `<!>` agrees with `<|>`."
          }
      )
    , ( Class Plus
      , Typeclass Semigroupoids "Data.Functor.Plus" Documentation
          { operations = ["zero"]
          , description = "Add an empty alternative that leaves either side of a choice unchanged."
          , definition = "class Alt f => Plus f where\n  zero :: f a"
          , alternative = ""
          , laws =
            [ Law "Left identity" "zero <!> x = x"
            , Law "Right identity" "x <!> zero = x"
            ]
          , instances =
            [ Instance "Maybe" "Nothing is the identity for choice."
            , Instance "[]" "The empty list is the identity."
            , Instance "IntMap" "An empty map contributes no keys."
            , Instance "Seq" "The identity is the empty sequence."
            ]
          , example = Example "zero <!> Just 7\n-- Just 7\n\n[1,2] <!> zero\n-- [1,2]" "import Data.Functor.Plus"
          , detail = "At each result type, `zero` and `<!>` give a monoid. Plus requires no way to inject a value with pure."
          }
      )
    , ( Class Bind
      , Typeclass Semigroupoids "Data.Functor.Bind" Documentation
          { operations = [">>-"]
          , description = "Choose the next computation from a previous result, without requiring pure."
          , definition = "class Apply m => Bind m where\n  (>>-) :: m a -> (a -> m b) -> m b"
          , alternative = "You can define `join :: m (m a) -> m a` instead."
          , laws =
            [ Law "Associativity" "(m >>- f) >>- g = m >>- (\\x -> f x >>- g)"
            , Law "Flattening" "join . join = join . fmap join"
            , Law "Agreement with Apply" "u <.> v = u >>- (\\f -> fmap f v)"
            , Law "Agreement with join" "m >>- f = join (fmap f m)"
            ]
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "Combines every possible result in list order."
            , Instance "IntMap" "Combines values only at matching keys."
            , Instance "NonEmpty" "The result always has at least one element."
            , Instance "IO" "Performs actions in sequence."
            ]
          , example = Example "[1,2] >>- (\\x -> [x, -x])\n-- [1,-1,2,-2]" "import Data.Functor.Bind"
          , detail = "Like multiplication of a semigroup, join is associative. Here the operation combines two layers of the same functor by composition."
          }
      )
    , ( Class Monad
      , Typeclass Base "Control.Monad" Documentation
          { operations = [">>="]
          , description = "Sequence computations where an earlier result determines what happens next."
          , definition = "class Applicative m => Monad m where\n  (>>=) :: m a -> (a -> m b) -> m b"
          , alternative = "The unit is `pure`, inherited from Applicative."
          , laws =
            [ Law "Left identity" "pure a >>= k = k a"
            , Law "Right identity" "m >>= pure = m"
            , Law "Associativity" "(m >>= f) >>= g = m >>= (\\x -> f x >>= g)"
            , Law "Applicative coherence" "u <*> v = u >>= (\\f -> fmap f v)"
            ]
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "Combines every possible result in list order."
            , Instance "Either e" "Stops at the first Left."
            , Instance "IO" "Performs actions in sequence."
            , Instance "(->) r" "Passes the same environment to both computations."
            ]
          , example = Example "Just 4 >>= \\x ->\n  if even x then Just (x `div` 2) else Nothing\n-- Just 2" ""
          , detail = "A do block with a variable binding desugars to bind. You can recover `join` as `(>>= id)`. The class declaration in base does not mention Bind."
          }
      )
    , ( Class Alternative
      , Typeclass Base "Control.Applicative" Documentation
          { operations = ["empty", "<|>"]
          , description = "Choose between computations and represent failure with an empty alternative."
          , definition = "class Applicative f => Alternative f where\n  empty :: f a\n  (<|>) :: f a -> f a -> f a"
          , alternative = ""
          , laws =
            [ Law "Associativity" "(x <|> y) <|> z = x <|> (y <|> z)"
            , Law "Left identity" "empty <|> x = x"
            , Law "Right identity" "x <|> empty = x"
            , Law "Repetition (least solutions)" "some v = (:) <$> v <*> many v\nmany v = some v <|> pure []"
            ]
          , instances =
            [ Instance "Maybe" "Keeps the first Just. If both sides fail, the result is Nothing."
            , Instance "[]" "Concatenates both lists in order."
            , Instance "IO" "Runs the second action if the first raises an IO exception."
            , Instance "ReadP" "Combines possible parses."
            ]
          , example = Example "empty <|> Just 8 <|> Just 9\n-- Just 8\n\n[1] <|> [2]\n-- [1,2]" "import Control.Applicative"
          , detail = "Compatible Alt and Plus operations match `<|>` and `empty`. The superclass in base is Applicative. Choice need not be left-biased."
          }
      )
    , ( Class MonadPlus
      , Typeclass Base "Control.Monad" Documentation
          { operations = ["mzero", "mplus"]
          , description = "Use failure and associative choice together with dependent sequencing."
          , definition = "class (Alternative m, Monad m) =>\n      MonadPlus m where\n  mzero :: m a\n  mzero = empty\n  mplus :: m a -> m a -> m a\n  mplus = (<|>)"
          , alternative = "No methods are required. Both have defaults."
          , laws =
            [ Law "Left zero" "mzero >>= k = mzero"
            , Law "Right zero (documented expectation)" "v >> mzero = mzero"
            , Law "Monoid identity" "mplus mzero m = m = mplus m mzero"
            , Law "Associativity" "mplus (mplus x y) z = mplus x (mplus y z)"
            ]
          , instances =
            [ Instance "Maybe" "Keeps the first Just. If both sides fail, the result is Nothing."
            , Instance "[]" "Concatenates both lists in order."
            , Instance "ReadP" "Backtracks across possible parses."
            ]
          , example = Example "[1..5] >>= \\n ->\n  if even n then pure n else mzero\n-- [2,4]" "import Control.Monad"
          , detail = "The zero equations are the expectations in Control.Monad. Observable effects such as IO can complicate right zero. Left catch and distribution are distinct stronger conventions."
          }
      )
    , ( Class MonadFail
      , Typeclass Base "Control.Monad.Fail" Documentation
          { operations = ["fail"]
          , description = "Handle a failed pattern match in do notation inside the computation."
          , definition = "class Monad m => MonadFail m where\n  fail :: String -> m a"
          , alternative = ""
          , laws =
            [ Law "Left zero" "fail msg >>= k = fail msg"
            ]
          , instances =
            [ Instance "Maybe" "Returns Nothing."
            , Instance "[]" "Produces no results."
            , Instance "IO" "Raises an IO error with the message."
            ]
          , example = Example "fail \"no match\" :: Maybe Int\n-- Nothing" ""
          , detail = "A refutable pattern such as `Just x <- action` may need MonadFail. An ordinary variable pattern always matches."
          }
      )
    , ( Class MonadFix
      , Typeclass Base "Control.Monad.Fix" Documentation
          { operations = ["mfix"]
          , description = "Feed the eventual result back into a computation through a lazy fixed point."
          , definition = "class Monad m => MonadFix m where\n  mfix :: (a -> m a) -> m a"
          , alternative = ""
          , laws =
            [ Law "Purity" "mfix (pure . h) = pure (fix h)"
            , Law "Left shrinking" "mfix (\\x -> a >>= \\y -> f x y) = a >>= \\y -> mfix (\\x -> f x y)"
            , Law "Sliding (strict h)" "mfix (fmap h . f) = fmap h (mfix (f . h))"
            , Law "Nesting" "mfix (\\x -> mfix (\\y -> f x y)) = mfix (\\x -> f x x)"
            ]
          , instances =
            [ Instance "Maybe" "Can tie a knot inside Just."
            , Instance "IO" "Executes the action once and shares its result."
            , Instance "Identity" "Reduces to an ordinary lazy fixed point."
            ]
          , example = Example "fmap (take 4) (mfix (\\xs -> Just (1:xs)))\n-- Just [1,1,1,1]" "import Control.Monad.Fix"
          , detail = "Demanding the feedback value before producing any output can cause divergence. This class supports recursive do notation."
          }
      )
    , ( Class MonadZip
      , Typeclass Base "Control.Monad.Zip" Documentation
          { operations = ["mzip"]
          , description = "Combine matching positions from two monadic structures."
          , definition = "class Monad m => MonadZip m where\n  mzip :: m a -> m b -> m (a,b)"
          , alternative = "You can define `mzipWith` instead."
          , laws =
            [ Law "Naturality" "fmap (f *** g) (mzip x y) = mzip (fmap f x) (fmap g y)"
            , Law "Information preservation" "If (() <$ x) = (() <$ y), then\nmunzip (mzip x y) = (x,y)"
            ]
          , instances =
            [ Instance "[]" "Zips to the length of the shorter list."
            , Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "NonEmpty" "Zips two nonempty lists."
            ]
          , example = Example "mzip [1,2,3] \"ab\"\n-- [(1,'a'),(2,'b')]" "import Control.Monad.Zip"
          , detail = "The operator `***` acts on each half of a pair. For lists, mzip pairs corresponding positions while applicative pairing produces every combination."
          }
      )
    , ( Class Semigroup
      , Typeclass Base "Data.Semigroup" Documentation
          { operations = ["<>"]
          , description = "Combine two values of the same type. Grouping the operations does not affect the result."
          , definition = "class Semigroup a where\n  (<>) :: a -> a -> a"
          , alternative = "You can define `sconcat` instead."
          , laws =
            [ Law "Associativity" "(x <> y) <> z = x <> (y <> z)"
            ]
          , instances =
            [ Instance "[a]" "Appends two lists."
            , Instance "NonEmpty a" "Appends lists that must each have an element."
            , Instance "Sum Int" "Adds the wrapped numbers."
            , Instance "Ordering" "Keeps the first non-EQ result."
            ]
          , example = Example "\"type\" <> \"class\"\n-- \"typeclass\"" ""
          , detail = "A semigroup can combine one or more values. A nonempty list has an associative append but no empty list of the same type."
          }
      )
    , ( Class Monoid
      , Typeclass Base "Data.Monoid" Documentation
          { operations = ["mempty"]
          , description = "Equip an associative operation with an identity, allowing even an empty collection to fold."
          , definition = "class Semigroup a => Monoid a where\n  mempty :: a"
          , alternative = "You can define `mconcat` instead. The default `mappend` is `(<>)`."
          , laws =
            [ Law "Left identity" "mempty <> x = x"
            , Law "Right identity" "x <> mempty = x"
            , Law "Concatenation" "mconcat xs = foldr (<>) mempty xs"
            ]
          , instances =
            [ Instance "[a]" "Uses the empty list."
            , Instance "Sum Int" "The identity for addition is zero."
            , Instance "Product Int" "The identity for multiplication is one."
            , Instance "Ordering" "EQ lets the next comparison decide."
            ]
          , example = Example "mconcat [\"type\", mempty, \"class\"]\n-- \"typeclass\"" ""
          , detail = "The same underlying type can carry several monoids. Sum and Product select different operations and identities for numbers."
          }
      )
    , ( Form Semigroupal
      , Presentation (BasedOn Apply) Documentation
          { operations = ["pair"]
          , description = "Pair the results of two existing computations. This presents Apply using products."
          , definition = "pair :: Apply f => f a -> f b -> f (a,b)\npair = liftF2 (,)"
          , alternative = "Equivalent interface: a Functor with `pair`."
          , laws =
            [ Law "Naturality" "fmap (f *** g) (pair x y) = pair (fmap f x) (fmap g y)"
            , Law "Associativity" "fmap assoc (pair (pair x y) z) = pair x (pair y z)"
            ]
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "Combines every possible result in list order."
            , Instance "IntMap" "Combines values only at matching keys."
            ]
          , example = Example "liftF2 (,) (Just 3) (Just True)\n-- Just (3,True)" "import Data.Functor.Apply"
          , detail = "Here `assoc ((a,b),c) = (a,(b,c))` and `(f *** g) (a,b) = (f a,g b)`. Recover application with `fmap (uncurry ($)) (pair fs xs)`."
          }
      )
    , ( Form Monoidal
      , Presentation (Paper "Applicative programming with effects · Conor McBride & Ross Paterson (2008) · Section 7"
                            "https://www.staff.city.ac.uk/~ross/papers/Applicative.pdf#page=10") Documentation
          { operations = ["unit", "pair"]
          , description = "Add a unit to product pairing. This is the strong lax monoidal presentation of Applicative."
          , definition = "unit :: Applicative f => f ()\nunit = pure ()\n\npair :: Applicative f => f a -> f b -> f (a,b)\npair = liftA2 (,)"
          , alternative = "Equivalent interface: a Functor with `pair` and `unit`."
          , laws =
            [ Law "Naturality" "fmap (f *** g) (pair x y) = pair (fmap f x) (fmap g y)"
            , Law "Associativity" "fmap assoc (pair (pair x y) z) = pair x (pair y z)"
            , Law "Left unit" "fmap snd (pair unit x) = x"
            , Law "Right unit" "fmap fst (pair x unit) = x"
            ]
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "Combines every possible result in list order."
            , Instance "IO" "Performs actions in sequence."
            , Instance "Const m" "Uses the underlying monoid for the unit and product."
            ]
          , example = Example "let unit = Just ()\nfmap (const 7) unit\n-- Just 7\n\nliftA2 (,) (Just 1) (Just 2)\n-- Just (1,2)" "import Control.Applicative"
          , detail = "Recover `pure a = fmap (const a) unit`. Here `assoc ((a,b),c) = (a,(b,c))` and `(f *** g) (a,b) = (f a,g b)`. Recover application with `fmap (uncurry ($)) (pair fs xs)`."
          }
      )
    , ( Form SumPairing
      , Presentation (BasedOn Alt) Documentation
          { operations = ["branch"]
          , description = "Tag each alternative with Left or Right before combining them. This is the sum presentation of Alt."
          , definition = "branch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)"
          , alternative = "Recover choice with `fmap (either id id) (branch x y)`."
          , laws =
            [ Law "Associativity" "(u <!> v) <!> w = u <!> (v <!> w)"
            , Law "Naturality" "f <$> (u <!> v) = (f <$> u) <!> (f <$> v)"
            ]
          , instances =
            [ Instance "Maybe" "Keeps the first Just. If both sides fail, the result is Nothing."
            , Instance "[]" "Concatenates both lists in order."
            , Instance "IntMap" "Takes a left-biased union of keys."
            ]
          , example = Example "(Left <$> [1]) <!> (Right <$> \"ab\")\n-- [Left 1,Right 'a',Right 'b']" "import Data.Functor.Alt"
          , detail = "The laws here use recovered choice. Equivalently, branch is natural in both arguments and associative up to reassociating nested Either values."
          }
      )
    , ( Form SumUnit
      , Presentation (BasedOn Plus) Documentation
          { operations = ["none", "branch"]
          , description = "Use Void as the unit of Either. This adds an impossible alternative to sum pairing."
          , definition = "none :: Plus f => f Void\nnone = zero\n\nbranch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)"
          , alternative = "Recover `zero = fmap absurd none`."
          , laws =
            [ Law "Associativity" "(u <!> v) <!> w = u <!> (v <!> w)"
            , Law "Naturality" "f <$> (u <!> v) = (f <$> u) <!> (f <$> v)"
            , Law "Left unit" "fmap (either absurd id) (branch none v) = v"
            , Law "Right unit" "fmap (either id absurd) (branch v none) = v"
            ]
          , instances =
            [ Instance "Maybe" "Nothing is the identity for choice."
            , Instance "[]" "The empty list is the identity."
            , Instance "IntMap" "An empty map contributes no keys."
            ]
          , example = Example "let none = zero :: Maybe Void\nfmap absurd none <!> Just 5\n-- Just 5" "import Data.Functor.Plus\nimport Data.Void"
          , detail = "Void has no defined inhabitants. The function `absurd :: Void -> a` changes the result type of the empty branch. This construction assumes natural choice and zero."
          }
      )
    , ( Form Join
      , Presentation (BasedOn Bind) Documentation
          { operations = ["join"]
          , description = "Collapse two nested layers into one. This is semigroup multiplication under functor composition."
          , definition = "join :: Bind m => m (m a) -> m a\njoin x = x >>- id"
          , alternative = "Recover `m >>- k = join (fmap k m)`."
          , laws =
            [ Law "Associativity" "join . join = join . fmap join"
            , Law "Naturality" "fmap f . join = join . fmap (fmap f)"
            ]
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "Combines every possible result in list order."
            , Instance "IntMap" "Combines values only at matching keys."
            ]
          , example = Example "join [[1,2], [3]]\n-- [1,2,3]" "import Data.Functor.Bind"
          , detail = "Use the Apply operation induced by bind. This form and product pairing describe different operations. Join removes a layer while pair combines results."
          }
      )
    , ( Form UnitAndJoin
      , Presentation (BasedOn Monad) Documentation
          { operations = ["pure", "join"]
          , description = "Monad is a monoid under endofunctor composition. The unit injects a value and join flattens nesting."
          , definition = "unitM :: Monad m => a -> m a\nunitM = pure\n\njoin :: Monad m => m (m a) -> m a\njoin x = x >>= id"
          , alternative = "Recover `m >>= k = join (fmap k m)`."
          , laws =
            [ Law "Associativity" "join . join = join . fmap join"
            , Law "Left unit" "join . pure = id"
            , Law "Right unit" "join . fmap pure = id"
            , Law "Naturality" "fmap f . join = join . fmap (fmap f)"
            ]
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "Combines every possible result in list order."
            , Instance "Either e" "Stops at the first Left."
            , Instance "IO" "Performs actions in sequence."
            ]
          , example = Example "join (Just (Just 4))\n-- Just 4" "import Control.Monad (join)"
          , detail = "The unit transformation goes from the identity functor to m. Here unitM names the inherited pure operation. The signature of join is its derived Monad version."
          }
      )
    , ( Class Foldable
      , Typeclass Base "Data.Foldable" Documentation
          { operations = ["foldMap"]
          , description = "Summarize a structure by combining its elements in a consistent order."
          , definition = "class Foldable t where\n  foldMap :: Monoid m => (a -> m) -> t a -> m"
          , alternative = "You can define `foldr` instead."
          , laws =
            [ Law "Right fold" "foldr f z t = appEndo (foldMap (Endo . f) t) z"
            , Law "Left fold" "foldl f z t = appEndo (getDual (foldMap (Dual . Endo . flip f) t)) z"
            , Law "Consistency" "fold t = foldMap id t"
            ]
          , instances =
            [ Instance "[]" "Combines elements from left to right."
            , Instance "Maybe" "Contributes zero or one value."
            , Instance "(,) e" "Visits only the second position."
            , Instance "NonEmpty" "Visits at least one element."
            ]
          , example = Example "foldMap show [1,2,3]\n-- \"123\"" ""
          , detail = "Empty structures contribute mempty. Endo wraps an endomorphism, and Dual reverses the order of the monoid operation."
          }
      )
    , ( Class Foldable1
      , Typeclass Base "Data.Foldable1" Documentation
          { operations = ["foldMap1"]
          , description = "Fold a nonempty structure using a Semigroup. There is no empty case to handle."
          , definition = "class Foldable t => Foldable1 t where\n  foldMap1 :: Semigroup m => (a -> m) -> t a -> m"
          , alternative = "You can define `foldrMap1` instead."
          , laws =
            [ Law "Consistency for monoids" "foldMap1 f t = foldMap f t"
            , Law "Reduction" "fold1 t = foldMap1 id t"
            , Law "Order" "foldMap1 f t = sconcat (fmap f (toNonEmpty t))"
            ]
          , instances =
            [ Instance "NonEmpty" "The result always has at least one element."
            , Instance "Identity" "Contains exactly one value."
            , Instance "(,) e" "Visits only the second position."
            ]
          , example = Example "foldMap1 show (1 :| [2,3])\n-- \"123\"" "import Data.Foldable1\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "Foldable1 is in base since 4.18. Its extra guarantee on the structure allows a weaker constraint on the accumulator."
          }
      )
    , ( Class Traversable
      , Typeclass Base "Data.Traversable" Documentation
          { operations = ["traverse"]
          , description = "Run an effect at each position and rebuild the original shape inside the effect."
          , definition = "class (Functor t, Foldable t) =>\n      Traversable t where\n  traverse :: Applicative f =>\n    (a -> f b) -> t a -> f (t b)"
          , alternative = "You can define `sequenceA` instead."
          , laws =
            [ Law "Identity" "traverse Identity = Identity"
            , Law "Composition" "traverse (Compose . fmap g . f) = Compose . fmap (traverse g) . traverse f"
            , Law "Naturality" "h . traverse f = traverse (h . f)\n-- for applicative transformations h"
            , Law "Coherence" "fmap = fmapDefault\nfoldMap = foldMapDefault"
            ]
          , instances =
            [ Instance "[]" "Visits elements from left to right."
            , Instance "Maybe" "Nothing requires no effects."
            , Instance "(,) e" "Visits only the second position."
            , Instance "Either e" "Traverses the Right branch."
            ]
          , example = Example "traverse (\\x -> if x > 0 then Just x else Nothing) [1,2]\n-- Just [1,2]" ""
          , detail = "The Applicative constraint belongs to the effect f. The container t needs Functor and Foldable instances."
          }
      )
    , ( Class Traversable1
      , Typeclass Semigroupoids "Data.Semigroup.Traversable" Documentation
          { operations = ["traverse1"]
          , description = "Traverse at least one element, so the effect only needs Apply."
          , definition = "class (Foldable1 t, Traversable t) =>\n      Traversable1 t where\n  traverse1 :: Apply f =>\n    (a -> f b) -> t a -> f (t b)"
          , alternative = "You can define `sequence1` instead."
          , laws =
            [ Law "Identity" "traverse1 Identity = Identity"
            , Law "Naturality for Apply transformations" "h . traverse1 f = traverse1 (h . f)"
            , Law "Agreement for compatible effects" "traverse1 f t = traverse f t"
            , Law "Composition" "traverse1 (Compose . fmap g . f) = Compose . fmap (traverse1 g) . traverse1 f"
            ]
          , instances =
            [ Instance "NonEmpty" "The result always has at least one element."
            , Instance "Identity" "Contains exactly one value."
            , Instance "(,) e" "Visits only the second position."
            ]
          , example = Example "traverse1 Just (1 :| [2,3])\n-- Just (1 :| [2,3])" "import Data.Semigroup.Traversable\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "A traversal of an empty structure would have to manufacture an effect. Nonemptiness means the first element can supply it."
          }
      )
    , ( Class Bifunctor
      , Typeclass Base "Data.Bifunctor" Documentation
          { operations = ["bimap"]
          , description = "Map covariantly over both parameters of a two-argument type constructor."
          , definition = "class (forall a. Functor (p a)) =>\n      Bifunctor p where\n  bimap :: (a -> b) -> (c -> d) -> p a c -> p b d"
          , alternative = "Alternatively, define both `first` and `second`."
          , laws =
            [ Law "Identity" "bimap id id = id"
            , Law "Composition" "bimap (f . g) (h . i) = bimap f h . bimap g i"
            , Law "Superclass coherence" "second = fmap"
            ]
          , instances =
            [ Instance "Either" "Acts on the branch that is present."
            , Instance "(,)" "Uses both positions of a pair."
            ]
          , example = Example "bimap length (+1) (\"hi\", 3)\n-- (2,4)" "import Data.Bifunctor"
          , detail = "Since base 4.18, fixing any first argument must give a Functor. The graph shows this quantified requirement with one edge."
          }
      )
    , ( Class Bifoldable
      , Typeclass Base "Data.Bifoldable" Documentation
          { operations = ["bifoldMap"]
          , description = "Map both parameter positions to a common monoid and combine the contributions."
          , definition = "class Bifoldable t where\n  bifoldMap :: Monoid m =>\n    (a -> m) -> (b -> m) -> t a b -> m"
          , alternative = "You can define `bifoldr` instead."
          , laws =
            [ Law "Reduction" "bifold = bifoldMap id id"
            , Law "Right fold" "bifoldMap f g = bifoldr ((<>) . f) ((<>) . g) mempty"
            , Law "With Bifunctor" "bifoldMap f g = bifold . bimap f g"
            ]
          , instances =
            [ Instance "Either" "Acts on the branch that is present."
            , Instance "(,)" "Uses both positions of a pair."
            ]
          , example = Example "bifoldMap show id (3,\" apples\")\n-- \"3 apples\"" "import Data.Bifoldable"
          , detail = ""
          }
      )
    , ( Class Bitraversable
      , Typeclass Base "Data.Bitraversable" Documentation
          { operations = ["bitraverse"]
          , description = "Traverse both parameters using the same applicative effect."
          , definition = "class (Bifunctor t, Bifoldable t) =>\n      Bitraversable t where\n  bitraverse :: Applicative f =>\n    (a -> f c) -> (b -> f d) -> t a b -> f (t c d)"
          , alternative = "`bisequenceA` is a derived helper."
          , laws =
            [ Law "Identity" "bitraverse Identity Identity = Identity"
            , Law "Naturality for applicative transformations" "h . bitraverse f g = bitraverse (h . f) (h . g)"
            , Law "Composition" "bitraverse (Compose . fmap h . f) (Compose . fmap k . g) = Compose . fmap (bitraverse h k) . bitraverse f g"
            ]
          , instances =
            [ Instance "Either" "Acts on the branch that is present."
            , Instance "(,)" "Uses both positions of a pair."
            ]
          , example = Example "bitraverse Just Just (1,True)\n-- Just (1,True)" "import Data.Bitraversable"
          , detail = ""
          }
      )
    , ( Class Extend
      , Typeclass Semigroupoids "Data.Functor.Extend" Documentation
          { operations = ["extended"]
          , description = "Compute a new result at each position by inspecting its surrounding context."
          , definition = "class Functor w => Extend w where\n  extended :: (w a -> b) -> w a -> w b"
          , alternative = "You can define `duplicated` instead."
          , laws =
            [ Law "Coassociativity" "duplicated . duplicated = fmap duplicated . duplicated"
            , Law "Extension" "extended f . extended g = extended (f . extended g)"
            , Law "Coherence" "extended f = fmap f . duplicated\nduplicated = extended id"
            ]
          , instances =
            [ Instance "[]" "Each position sees the suffix starting there."
            , Instance "Maybe" "There is no observation position in Nothing."
            , Instance "Identity" "Contains exactly one value."
            , Instance "NonEmpty" "The result always has at least one element."
            ]
          , example = Example "extended length [1,2,3]\n-- [3,2,1]" "import Data.Functor.Extend"
          , detail = "The dual of Bind. A possibly empty list has no total way to extract its first element, but it can still expose all suffixes."
          }
      )
    , ( Class Comonad
      , Typeclass ComonadPackage "Control.Comonad" Documentation
          { operations = ["extract", "extend"]
          , description = "Observe a focused value and extend a context-dependent calculation to every focus."
          , definition = "class Functor w => Comonad w where\n  extract :: w a -> a\n  extend :: (w a -> b) -> w a -> w b"
          , alternative = "You can replace `extend` with `duplicate`."
          , laws =
            [ Law "Left counit" "extract . duplicate = id"
            , Law "Right counit" "fmap extract . duplicate = id"
            , Law "Coassociativity" "duplicate . duplicate = fmap duplicate . duplicate"
            , Law "Coherence" "extend f = fmap f . duplicate"
            ]
          , instances =
            [ Instance "NonEmpty" "Observes the head and extends over nonempty suffixes."
            , Instance "Identity" "Contains exactly one value."
            , Instance "(,) e" "Observes a value paired with a fixed environment."
            ]
          , example = Example "extract (1 :| [2,3])\n-- 1" "import Control.Comonad\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "Comonad is the categorical dual of Monad. Control.Comonad declares Functor as its superclass, with no Extend constraint."
          }
      )
    , ( Class Semigroupoid
      , Typeclass Semigroupoids "Data.Semigroupoid" Documentation
          { operations = ["o"]
          , description = "Compose arrows with matching endpoints. No identity arrow is required."
          , definition = "class Semigroupoid c where\n  o :: c b d -> c a b -> c a d"
          , alternative = ""
          , laws =
            [ Law "Associativity" "o h (o g f) = o (o h g) f"
            ]
          , instances =
            [ Instance "(->)" "Ordinary functions."
            , Instance "Kleisli Maybe" "Functions that can return Nothing."
            , Instance "Kleisli []" "Functions with zero or more possible results."
            , Instance "(,)" "Composition retains the two outer endpoints."
            ]
          , example = Example "o (+1) (*2) 3\n-- 7" "import Data.Semigroupoid"
          , detail = "A semigroupoid with one object behaves like a semigroup. A Kleisli arrow only needs Bind for composition."
          }
      )
    , ( Class Category
      , Typeclass Base "Control.Category" Documentation
          { operations = ["id", "(.)"]
          , description = "Compose compatible arrows and provide an identity at every object."
          , definition = "class Category c where\n  id  :: c a a\n  (.) :: c b d -> c a b -> c a d"
          , alternative = ""
          , laws =
            [ Law "Associativity" "h . (g . f) = (h . g) . f"
            , Law "Left identity" "id . f = f"
            , Law "Right identity" "f . id = f"
            ]
          , instances =
            [ Instance "(->)" "Ordinary functions."
            , Instance "Kleisli Maybe" "Functions that can return Nothing."
            , Instance "Kleisli []" "Functions with zero or more possible results."
            ]
          , example = Example "(C.id C.. (+1)) 4\n-- 5" "import qualified Control.Category as C"
          , detail = "The actual class is kind-polymorphic. The simpler signature here suppresses the kind annotation. No Semigroupoid instance is required by base."
          }
      )
    , ( Class Arrow
      , Typeclass Base "Control.Arrow" Documentation
          { operations = ["arr", "first"]
          , description = "Embed functions into a category and run an arrow on one component of a pair."
          , definition = "class Category a => Arrow a where\n  arr :: (b -> c) -> a b c\n  first :: a b c -> a (b,d) (c,d)"
          , alternative = "You can replace `first` with `(***)`."
          , laws =
            [ Law "Identity" "arr id = id"
            , Law "Composition" "arr (f >>> g) = arr f >>> arr g"
            , Law "Lifting" "first (arr f) = arr (first f)"
            , Law "Sequencing" "first (f >>> g) = first f >>> first g"
            , Law "Projection" "first f >>> arr fst = arr fst >>> f"
            , Law "Independence" "first f >>> arr (id *** g) = arr (id *** g) >>> first f"
            , Law "Reassociation" "first (first f) >>> arr assoc = arr assoc >>> first f"
            ]
          , instances =
            [ Instance "(->)" "Ordinary functions."
            , Instance "Kleisli Maybe" "Functions that can return Nothing."
            , Instance "Kleisli []" "Functions with zero or more possible results."
            ]
          , example = Example "first (+1) (3, \"ok\")\n-- (4,\"ok\")" "import Control.Arrow"
          , detail = "Use the standard reassociation of tuples, `assoc ((a,b),c) = (a,(b,c))`. Its inverse is unassoc."
          }
      )
    , ( Class ArrowChoice
      , Typeclass Base "Control.Arrow" Documentation
          { operations = ["left"]
          , description = "Route a sum through different arrows according to its constructor."
          , definition = "class Arrow a => ArrowChoice a where\n  left :: a b c -> a (Either b d) (Either c d)"
          , alternative = "You can define `(+++)` instead."
          , laws =
            [ Law "Lifting" "left (arr f) = arr (left f)"
            , Law "Sequencing" "left (f >>> g) = left f >>> left g"
            , Law "Injection" "f >>> arr Left = arr Left >>> left f"
            , Law "Independence" "left f >>> arr (id +++ g) = arr (id +++ g) >>> left f"
            , Law "Reassociation" "left (left f) >>> arr assocSum = arr assocSum >>> left f"
            ]
          , instances =
            [ Instance "(->)" "Ordinary functions."
            , Instance "Kleisli Maybe" "Functions that can return Nothing."
            , Instance "Kleisli []" "Functions with zero or more possible results."
            ]
          , example = Example "((+1) ||| length) (Right \"hi\")\n-- 2" "import Control.Arrow"
          , detail = "Here assocSum converts Either (Either a b) c into Either a (Either b c) without changing the selected case."
          }
      )
    , ( Class ArrowApply
      , Typeclass Base "Control.Arrow" Documentation
          { operations = ["app"]
          , description = "Accept an arrow as part of the input and apply it dynamically."
          , definition = "class Arrow a => ArrowApply a where\n  app :: a (a b c, b) c"
          , alternative = ""
          , laws =
            [ Law "Evaluation" "first (arr (\\x -> arr (\\y -> (x,y)))) >>> app = id"
            , Law "Input composition" "first (arr (g >>>)) >>> app = second g >>> app"
            , Law "Output composition" "first (arr (>>> h)) >>> app = app >>> h"
            ]
          , instances =
            [ Instance "(->)" "Ordinary functions."
            , Instance "Kleisli Maybe" "Functions that can return Nothing."
            , Instance "Kleisli []" "Functions with zero or more possible results."
            ]
          , example = Example "app ((*2), 6)\n-- 12" "import Control.Arrow"
          , detail = "ArrowApply supports dynamic selection. The ArrowMonad wrapper uses this power to implement bind."
          }
      )
    , ( Class ArrowLoop
      , Typeclass Base "Control.Arrow" Documentation
          { operations = ["loop"]
          , description = "Feed part of an output back as input using a lazy feedback loop."
          , definition = "class Arrow a => ArrowLoop a where\n  loop :: a (b,d) (c,d) -> a b c"
          , alternative = ""
          , laws =
            [ Law "Extension" "loop (arr f) = arr (\\b -> fst (fix (\\ ~(_,d) -> f (b,d))))"
            , Law "Left tightening" "loop (first h >>> f) = h >>> loop f"
            , Law "Right tightening" "loop (f >>> first h) = loop f >>> h"
            , Law "Sliding" "loop (f >>> arr (id *** k)) = loop (arr (id *** k) >>> f)"
            , Law "Vanishing" "loop (loop f) = loop (arr unassoc >>> f >>> arr assoc)"
            , Law "Superposing" "second (loop f) = loop (arr assoc >>> second f >>> arr unassoc)"
            ]
          , instances =
            [ Instance "(->)" "Ties a lazy recursive knot."
            , Instance "Kleisli Maybe" "Uses the MonadFix instance of Maybe."
            ]
          , example = Example "loop (\\(x,y) -> (y + 1, x * 2)) 3\n-- 7" "import Control.Arrow"
          , detail = "Use the standard reassociation of tuples, `assoc ((a,b),c) = (a,(b,c))`. Its inverse is unassoc."
          }
      )
    , ( Class ArrowZero
      , Typeclass Base "Control.Arrow" Documentation
          { operations = ["zeroArrow"]
          , description = "Represent an arrow that produces no successful result."
          , definition = "class Arrow a => ArrowZero a where\n  zeroArrow :: a b c"
          , alternative = "No standalone equations are specified in Control.Arrow."
          , laws =
            [ Law "When ArrowPlus is present" "zeroArrow <+> f = f\nf <+> zeroArrow = f"
            ]
          , instances =
            [ Instance "Kleisli Maybe" "Uses Nothing for failure and first success for choice."
            , Instance "Kleisli []" "Uses no results for failure and concatenation for choice."
            ]
          , example = Example "runKleisli zeroArrow 3 :: Maybe Int\n-- Nothing" "import Control.Arrow"
          , detail = ""
          }
      )
    , ( Class ArrowPlus
      , Typeclass Base "Control.Arrow" Documentation
          { operations = ["<+>"]
          , description = "Combine arrows with the same input and output types using associative choice."
          , definition = "class ArrowZero a => ArrowPlus a where\n  (<+>) :: a b c -> a b c -> a b c"
          , alternative = ""
          , laws =
            [ Law "Associativity" "(f <+> g) <+> h = f <+> (g <+> h)"
            , Law "Identity" "zeroArrow <+> f = f = f <+> zeroArrow"
            ]
          , instances =
            [ Instance "Kleisli Maybe" "Uses Nothing for failure and first success for choice."
            , Instance "Kleisli []" "Uses no results for failure and concatenation for choice."
            ]
          , example = Example "let f = Kleisli (\\x -> [x])\nrunKleisli (f <+> f) 4\n-- [4,4]" "import Control.Arrow"
          , detail = ""
          }
      )
    , ( Class Contravariant
      , Typeclass Base "Data.Functor.Contravariant" Documentation
          { operations = ["contramap"]
          , description = "Adapt a consumer by transforming values before it receives them."
          , definition = "class Contravariant f where\n  contramap :: (b -> a) -> f a -> f b"
          , alternative = ""
          , laws =
            [ Law "Identity" "contramap id = id"
            , Law "Composition" "contramap (g . f) = contramap f . contramap g"
            ]
          , instances =
            [ Instance "Predicate" "Consumes a value to produce a Boolean."
            , Instance "Comparison" "Compares two inputs."
            , Instance "Equivalence" "Checks whether two inputs are equivalent."
            , Instance "Op r" "Pre-composes a function whose result type is fixed."
            ]
          , example = Example "let p = contramap length (Predicate even)\ngetPredicate p \"hi\"\n-- True" "import Data.Functor.Contravariant"
          , detail = ""
          }
      )
    , ( Class Divise
      , Typeclass Semigroupoids "Data.Functor.Contravariant.Divise" Documentation
          { operations = ["divise"]
          , description = "Split one input and feed both pieces to consumers. This is the contravariant counterpart of Apply."
          , definition = "class Contravariant f => Divise f where\n  divise :: (a -> (b,c)) -> f b -> f c -> f a"
          , alternative = ""
          , laws =
            [ Law "Associativity of splitting" "both (both x y) z = both x (both y z)"
            , Law "With compatible Divisible" "divise = divide"
            ]
          , instances =
            [ Instance "Predicate" "Consumes a value to produce a Boolean."
            , Instance "Comparison" "Compares two inputs."
            , Instance "Equivalence" "Checks whether two inputs are equivalent."
            ]
          , example = Example "let p = divise id (Predicate even) (Predicate odd)\ngetPredicate p (2,3)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divise"
          , detail = "In the law, `both = divise (\\x -> (x,x))` sends the same value to both consumers."
          }
      )
    , ( Class Divisible
      , Typeclass ContravariantPackage "Data.Functor.Contravariant.Divisible" Documentation
          { operations = ["divide", "conquer"]
          , description = "Combine two consumers and provide a neutral consumer that ignores its input."
          , definition = "class Contravariant f => Divisible f where\n  divide :: (a -> (b,c)) -> f b -> f c -> f a\n  conquer :: f a"
          , alternative = ""
          , laws =
            [ Law "Associativity of splitting" "both (both x y) z = both x (both y z)"
            , Law "Left unit" "both conquer x = x"
            , Law "Right unit" "both x conquer = x"
            ]
          , instances =
            [ Instance "Predicate" "Consumes a value to produce a Boolean."
            , Instance "Comparison" "Compares two inputs."
            , Instance "Equivalence" "Checks whether two inputs are equivalent."
            ]
          , example = Example "let p = divide id (Predicate even) conquer\ngetPredicate p (4,False)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divisible"
          , detail = "In the laws, `both = divide (\\x -> (x,x))`. For predicates, both is conjunction and conquer always returns True."
          }
      )
    , ( Class Decide
      , Typeclass Semigroupoids "Data.Functor.Contravariant.Decide" Documentation
          { operations = ["decide"]
          , description = "Route each input to one of two consumers. This is the contravariant counterpart of Alt."
          , definition = "class Contravariant f => Decide f where\n  decide :: (a -> Either b c) -> f b -> f c -> f a"
          , alternative = ""
          , laws =
            [ Law "Reassociation" "route (route x y) z = contramap assocSum (route x (route y z))"
            , Law "With compatible Decidable" "decide = choose"
            ]
          , instances =
            [ Instance "Predicate" "Consumes a value to produce a Boolean."
            , Instance "Comparison" "Compares two inputs."
            , Instance "Equivalence" "Checks whether two inputs are equivalent."
            ]
          , example = Example "let p = decide id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Right \"\")\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Decide"
          , detail = "Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right."
          }
      )
    , ( Class Conclude
      , Typeclass Semigroupoids "Data.Functor.Contravariant.Conclude" Documentation
          { operations = ["conclude"]
          , description = "Give a consumer an impossible input as the identity for routing."
          , definition = "class Decide f => Conclude f where\n  conclude :: (a -> Void) -> f a"
          , alternative = ""
          , laws =
            [ Law "Left unit" "route none x = contramap (either absurd id) x"
            , Law "Right unit" "route x none = contramap (either id absurd) x"
            ]
          , instances =
            [ Instance "Predicate" "Consumes a value to produce a Boolean."
            , Instance "Comparison" "Compares two inputs."
            , Instance "Equivalence" "Checks whether two inputs are equivalent."
            ]
          , example = Example "let p = decide Left (Predicate odd) (conclude id)\ngetPredicate p 5\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Decide\nimport Data.Functor.Contravariant.Conclude"
          , detail = "Use `route = decide id` and `none = conclude id`. A value of Void cannot be supplied, so the other consumer handles every possible input."
          }
      )
    , ( Class Decidable
      , Typeclass ContravariantPackage "Data.Functor.Contravariant.Divisible" Documentation
          { operations = ["choose", "lose"]
          , description = "Extend product consumers with a choice of branches and an impossible branch."
          , definition = "class Divisible f => Decidable f where\n  choose :: (a -> Either b c) -> f b -> f c -> f a\n  lose :: (a -> Void) -> f a"
          , alternative = ""
          , laws =
            [ Law "Reassociation" "route (route x y) z = contramap assocSum (route x (route y z))"
            , Law "Left unit" "route none x = contramap (either absurd id) x"
            , Law "Right unit" "route x none = contramap (either id absurd) x"
            ]
          , instances =
            [ Instance "Predicate" "Consumes a value to produce a Boolean."
            , Instance "Comparison" "Compares two inputs."
            , Instance "Equivalence" "Checks whether two inputs are equivalent."
            ]
          , example = Example "let p = choose id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Left 4)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divisible"
          , detail = "Use `route = choose id` and `none = lose id`. Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right."
          }
      )
    , ( Class Profunctor
      , Typeclass Profunctors "Data.Profunctor" Documentation
          { operations = ["dimap"]
          , description = "Adapt the input contravariantly and the output covariantly."
          , definition = "class Profunctor p where\n  dimap :: (a -> b) -> (c -> d) -> p b c -> p a d"
          , alternative = "Alternatively, define both `lmap` and `rmap`."
          , laws =
            [ Law "Identity" "dimap id id = id"
            , Law "Composition" "dimap (f . g) (h . i) = dimap g h . dimap f i"
            , Law "Coherence" "dimap f g = lmap f . rmap g"
            ]
          , instances =
            [ Instance "(->)" "Ordinary functions."
            , Instance "Kleisli Maybe" "Functions that can return Nothing."
            , Instance "Kleisli []" "Functions with zero or more possible results."
            ]
          , example = Example "dimap length show (+1) \"cat\"\n-- \"4\"" "import Data.Profunctor"
          , detail = "For functions, `dimap f g h = g . h . f`. A Bifunctor maps both arguments in the same direction."
          }
      )
    ]
  , relationships =
    [ Superclass Functor Apply "Functor f"
    , Superclass Functor Applicative "Functor f"
    , Superclass Functor Alt "Functor f"
    , Superclass Alt Plus "Alt f"
    , Superclass Apply Bind "Apply m"
    , Superclass Applicative Monad "Applicative m"
    , Superclass Applicative Alternative "Applicative f"
    , Superclass Alternative MonadPlus "Alternative m"
    , Superclass Monad MonadPlus "Monad m"
    , Superclass Monad MonadFail "Monad m"
    , Superclass Monad MonadFix "Monad m"
    , Superclass Monad MonadZip "Monad m"
    , Superclass Semigroup Monoid "Semigroup a"
    , Superclass Foldable Foldable1 "Foldable t"
    , Superclass Functor Traversable "Functor t"
    , Superclass Foldable Traversable "Foldable t"
    , Superclass Foldable1 Traversable1 "Foldable1 t"
    , Superclass Traversable Traversable1 "Traversable t"
    , Superclass Functor Bifunctor "forall a. Functor (p a)"
    , Superclass Bifunctor Bitraversable "Bifunctor t"
    , Superclass Bifoldable Bitraversable "Bifoldable t"
    , Superclass Functor Extend "Functor w"
    , Superclass Functor Comonad "Functor w"
    , Superclass Category Arrow "Category a"
    , Superclass Arrow ArrowChoice "Arrow a"
    , Superclass Arrow ArrowApply "Arrow a"
    , Superclass Arrow ArrowLoop "Arrow a"
    , Superclass Arrow ArrowZero "Arrow a"
    , Superclass ArrowZero ArrowPlus "ArrowZero a"
    , Superclass Contravariant Divise "Contravariant f"
    , Superclass Contravariant Divisible "Contravariant f"
    , Superclass Contravariant Decide "Contravariant f"
    , Superclass Decide Conclude "Decide f"
    , Superclass Divisible Decidable "Divisible f"
    , Conceptual Extension (Class Apply) (Class Applicative)
        "Add pure to compatible application."
    , Conceptual Extension (Class Bind) (Class Monad)
        "Add pure to compatible bind."
    , Conceptual Extension (Class Plus) (Class Alternative)
        "Supply compatible applicative structure."
    , Conceptual Compatibility (Class Alt) (Class Alternative)
        "Choice agrees when both instances are compatible."
    , Conceptual Extension (Class Semigroupoid) (Class Category)
        "Add identity arrows."
    , Conceptual Extension (Class Extend) (Class Comonad)
        "Add extract to compatible extension."
    , Conceptual Extension (Class Divise) (Class Divisible)
        "Add the neutral consumer conquer."
    , Conceptual Extension (Class Conclude) (Class Decidable)
        "Supply compatible Divisible operations."
    , Conceptual Compatibility (Class Decide) (Class Decidable)
        "Choice agrees when both instances are compatible."
    , Conceptual Extension (Form Semigroupal) (Form Monoidal)
        "Add unit to pairing."
    , Conceptual Extension (Form SumPairing) (Form SumUnit)
        "Add the empty branch."
    , Conceptual Extension (Form Join) (Form UnitAndJoin)
        "Add the unit transformation."
    , Equivalence Apply Semigroupal
        "Natural, associative pairing with the given Functor."
    , Equivalence Applicative Monoidal
        "Natural pairing and unit satisfying associativity and both unit laws."
    , Equivalence Alt SumPairing
        "Natural associative choice, with branching obtained by tagging each side."
    , Equivalence Plus SumUnit
        "Natural associative choice and a natural two-sided zero, specialized to Void."
    , Equivalence Bind Join
        "Natural associative join, with Apply agreeing with the induced bind."
    , Equivalence Monad UnitAndJoin
        "Natural unit and associative join satisfying both unit laws, with coherent Applicative operations."
    , Conceptual Analogy (Class Semigroup) (Form Semigroupal)
        "Associativity under product."
    , Conceptual Analogy (Class Semigroup) (Class Alt)
        "Associative choice at each result type."
    , Conceptual Analogy (Class Semigroup) (Form Join)
        "Associativity under composition."
    , Conceptual Analogy (Class Monoid) (Form Monoidal)
        "A product pairing with a unit."
    , Conceptual Analogy (Class Monoid) (Class Plus)
        "Choice with an identity at each result type."
    , Conceptual Analogy (Class Monoid) (Form UnitAndJoin)
        "A monoid under functor composition."
    , Conceptual Analogy (Class Profunctor) (Class Bifunctor)
        "Two parameters with different variance patterns."
    , Conceptual Analogy (Class Profunctor) (Class Contravariant)
        "The first parameter varies contravariantly."
    ]
    ++ Functors.links
  , comparisons =
    [ Comparison (Class Applicative) (Class Monad)
        "Applicative fixes the computations in advance. With Monad, a result can determine which computation comes next."
    , Comparison (Class Apply) (Class Applicative)
        "Both combine existing effects. Applicative adds pure. IntMap has Apply and combines matching keys, but has no Applicative instance."
    , Comparison (Class Alt) (Class Plus)
        "Plus adds zero to associative choice. NonEmpty supports append, but it has no empty list to use as zero."
    , Comparison (Class Bind) (Class Monad)
        "Bind supports dependent sequencing. Monad also has pure, so a computation can return a new value without borrowing an existing context."
    , Comparison (Class Apply) (Class Alt)
        "Apply combines two different results. Alt combines alternatives of the same result type. For lists this is the difference between a Cartesian product and concatenation."
    , Comparison (Class Plus) (Class Alternative)
        "Plus only needs choice and an identity. Alternative also needs the product and unit supplied by Applicative. IntMap has Plus without Alternative."
    , Comparison (Class Functor) (Class Apply)
        "Functor changes the result of one computation. Apply can combine two computations even if neither contains a pure value to start with."
    , Comparison (Class Semigroup) (Class Monoid)
        "Monoid adds an identity to an associative operation. NonEmpty has associative append, but no identity."
    , Comparison (Class Apply) (Form Semigroupal)
        "Recover pairing with `pair = liftF2 (,)`. Recover application with `fs <.> xs = fmap (uncurry ($)) (pair fs xs)`."
    , Comparison (Class Applicative) (Form Monoidal)
        "Use `pair = liftA2 (,)` and `unit = pure ()`. In the other direction, `pure x = fmap (const x) unit` and `fs <*> xs = fmap (uncurry ($)) (pair fs xs)`."
    , Comparison (Class Alt) (Form SumPairing)
        "Tag each side before choosing. Erase the tags with `either id id` to recover ordinary choice."
    , Comparison (Class Plus) (Form SumUnit)
        "The unit of Either is Void. Specialize `zero` to `f Void` and map absurd over that empty branch to recover zero at any type."
    , Comparison (Class Bind) (Form Join)
        "Recover `join m = m >>- id`. Conversely `m >>- k = join (fmap k m)`. The multiplication here is associative under functor composition."
    , Comparison (Class Monad) (Form UnitAndJoin)
        "The monoidal unit is pure. The multiplication is join. Binding first maps a function returning another context and then joins the two layers."
    , Comparison (Class Alt) (Class Alternative)
        "Alt gives choice alone over a Functor. Alternative also has an empty choice and an Applicative superclass."
    , Comparison (Form Semigroupal) (Form Monoidal)
        "Both pair results. Monoidal adds an effect containing the unit value (), from which any pure value can be constructed."
    , Comparison (Class Apply) (Class Bind)
        "Apply combines independent inputs. Bind lets the second computation depend on the first result. Neither requires pure."
    , Comparison (Class Foldable) (Class Foldable1)
        "A possibly empty structure needs a Monoid for foldMap. With at least one element, foldMap1 can use a Semigroup."
    , Comparison (Class Traversable) (Class Traversable1)
        "Traversable1 guarantees at least one position. No pure is needed to rebuild an empty shape, so Apply suffices."
    , Comparison (Class Extend) (Class Comonad)
        "Extend permits inspection at every position. Comonad also singles out a value with extract. Lists allow extension, but only nonempty lists always have a head."
    , Comparison (Class Semigroupoid) (Class Category)
        "A category has identity arrows. Semigroupoid only requires associative composition."
    , Comparison (Class Monad) (Class Comonad)
        "Monad can flatten a nested context. Comonad can duplicate a context, giving every position its own view."
    , Comparison (Class Functor) (Class Contravariant)
        "Functor maps outputs forward. Contravariant adapts inputs by precomposition."
    , Comparison (Class Bifunctor) (Class Profunctor)
        "Bifunctor maps both positions forward. Profunctor reverses the first argument, as functions do with inputs."
    , Comparison (Class Divise) (Class Divisible)
        "Divisible supplies conquer as the neutral consumer. Divise needs only a way to split an input."
    , Comparison (Class Decide) (Class Conclude)
        "Conclude adds a neutral impossible branch to the routing operation of Decide."
    ]
  }
