{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Canonical definitions, laws, instances, links and comparison notes.
module Functorium.Catalogue (catalogue) where

import qualified Data.Map.Strict as Map
import Functorium.Declarations (packageVersions)
import Functorium.Model
import qualified Functorium.Atlas as A
import Functorium.ClassEntry (Note (..), classEntry, Statement (..), Part (..), resolveLaws)
import qualified Functorium.Functors as Functors

-- A presentation has no GHC methods of its own. Its correspondence
-- supplies the class scope even if the source is a paper.
presentation :: PresentationId -> Source -> DocumentationFor Statement -> (ConceptId,Concept)
presentation form src doc =
  case [c | Equivalence c f _ <- relationships catalogue, f == form] of
    [cls] -> (Form form, Presentation src (resolveLaws cls (operations doc) doc))
    _ -> error ("expected one class for " ++ show form)

-- | The versioned collection consumed by the web application.
catalogue :: Catalogue
catalogue = Catalogue
  { atlas = A.atlas (concepts catalogue)
  , packages = Map.fromList packageVersions
  , concepts = Map.fromList $ Functors.entries ++
    [ ( classEntry Functor
          [ Note ["Maybe"] "Maps over Just and preserves Nothing."
          , Note ["[]"] "Maps over each element."
          , Note ["Either a"] "Transforms only Right."
          , Note ["(->) a"] "Post-composes the result of a function."
          , Note ["IO"] "Transforms the result of an action."
          ] Documentation
          { operations = ["fmap"]
          , description = "Transform the values inside a context while preserving its structure."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Identity" [Method "fmap", " ", Function "id", " x = x"]
            , Law "Composition"
                [Method "fmap", " (g ", Function ".", " f) x = ", Method "fmap", " g (", Method "fmap"
                , " f x)"]
            ]
          , instances = []
          , example = Example "fmap length (Just \"Haskell\")\n-- Just 7" ""
          , detail = "The operator <$> is the infix spelling of fmap. A Functor alone cannot combine two independent contexts."
          }
      )
    , ( classEntry Apply
          [ Note ["Maybe"] "A missing value propagates as Nothing."
          , Note ["[]"] "Combines every possible result in list order."
          , Note ["IntMap"] "Combines values only at matching keys."
          , Note ["Const a"] "Accumulates a Semigroup s. There is no need for mempty."
          , Note ["IO"] "Performs actions in sequence."
          ] Documentation
          { operations = ["<.>"]
          , description = "Apply a function in one context to a value in another. Both contexts must already exist."
          , definition = ""
          , alternative = "You can define `liftF2` instead of `(<.>)`."
          , laws =
            [ Law "Composition"
                ["(", Function ".", ") ", Function "<$>", " u ", Method "<.>", " v ", Method "<.>"
                , " w = u ", Method "<.>", " (v ", Method "<.>", " w)"]
            , Law "Map the argument"
                ["x ", Method "<.>", " (f ", Function "<$>", " y) = (", Function ".", " f) "
                , Function "<$>", " x ", Method "<.>", " y"]
            , Law "Map the result"
                ["f ", Function "<$>", " (x ", Method "<.>", " y) = (f ", Function ".", ") "
                , Function "<$>", " x ", Method "<.>", " y"]
            ]
          , instances = []
          , example = Example "(+) <$> Just 2 <.> Just 3\n-- Just 5" "import Data.Functor.Apply"
          , detail = "IntMap is a useful dividing line. Application intersects its key sets. A lawful pure would need to supply a value at every key, which this instance does not provide."
          }
      )
    , ( classEntry Applicative
          [ Note ["Maybe"] "A missing value propagates as Nothing."
          , Note ["[]"] "Combines every possible result in list order."
          , Note ["Either a"] "Stops at the first Left."
          , Note ["IO"] "Performs actions in sequence."
          , Note ["ZipList"] "Zips functions and arguments pointwise. Its pure repeats a value indefinitely."
          , Note ["Const a"] "Accumulates a Monoid m and uses mempty for pure."
          ] Documentation
          { operations = ["pure", "<*>"]
          , description = "Lift pure values into a context and combine independent computations."
          , definition = ""
          , alternative = "You can define `liftA2` instead of `(<*>)`."
          , laws =
            [ Law "Identity" [Method "pure", " ", Function "id", " ", Method "<*>", " v = v"]
            , Law "Composition"
                [Method "pure", " (", Function ".", ") ", Method "<*>", " u ", Method "<*>", " v "
                , Method "<*>", " w = u ", Method "<*>", " (v ", Method "<*>", " w)"]
            , Law "Homomorphism"
                [Method "pure", " f ", Method "<*>", " ", Method "pure", " x = ", Method "pure"
                , " (f x)"]
            , Law "Interchange"
                ["u ", Method "<*>", " ", Method "pure", " y = ", Method "pure", " ($ y) ", Method "<*>"
                , " u"]
            ]
          , instances = []
          , example = Example "(+) <$> Just 2 <*> Just 3\n-- Just 5\n\npure 42 :: Maybe Int\n-- Just 42" ""
          , detail = "Independence means the next computation is chosen in advance. Effects can still run in order. For a lawful instance, `fmap f x = pure f <*> x`."
          }
      )
    , ( classEntry Alt
          [ Note ["Maybe"] "Keeps the first Just. If both sides fail, the result is Nothing."
          , Note ["[]"] "Concatenates both lists in order."
          , Note ["IntMap"] "Takes a left-biased union of keys."
          , Note ["NonEmpty"] "Concatenation has no empty nonempty list."
          ] Documentation
          { operations = ["<!>"]
          , description = "Combine two alternatives of the same type with an associative choice."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Associativity"
                ["(x ", Method "<!>", " y) ", Method "<!>", " z = x ", Method "<!>", " (y "
                , Method "<!>", " z)"]
            , Law "Mapping preserves choice"
                ["f ", Function "<$>", " (x ", Method "<!>", " y) = (f ", Function "<$>", " x) "
                , Method "<!>", " (f ", Function "<$>", " y)"]
            ]
          , instances = []
          , example = Example "Nothing <!> Just 7\n-- Just 7\n\n[1,2] <!> [3]\n-- [1,2,3]" "import Data.Functor.Alt"
          , detail = "Choice on `f a` behaves like a semigroup and is preserved by fmap. With a compatible Alternative instance, `<!>` agrees with `<|>`."
          }
      )
    , ( classEntry Plus
          [ Note ["Maybe"] "Nothing is the identity for choice."
          , Note ["[]"] "The empty list is the identity."
          , Note ["IntMap"] "An empty map contributes no keys."
          , Note ["Seq"] "The identity is the empty sequence."
          ] Documentation
          { operations = ["zero"]
          , description = "Add an empty alternative that leaves either side of a choice unchanged."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Left identity" [Method "zero", " ", Method "<!>", " x = x"]
            , Law "Right identity" ["x ", Method "<!>", " ", Method "zero", " = x"]
            ]
          , instances = []
          , example = Example "zero <!> Just 7\n-- Just 7\n\n[1,2] <!> zero\n-- [1,2]" "import Data.Functor.Plus"
          , detail = "At each result type, `zero` and `<!>` give a monoid. Plus requires no way to inject a value with pure."
          }
      )
    , ( classEntry Bind
          [ Note ["Maybe"] "A missing value propagates as Nothing."
          , Note ["[]"] "Combines every possible result in list order."
          , Note ["IntMap"] "Combines values only at matching keys."
          , Note ["NonEmpty"] "The result always has at least one element."
          , Note ["IO"] "Performs actions in sequence."
          ] Documentation
          { operations = [">>-"]
          , description = "Choose the next computation from a previous result, without requiring pure."
          , definition = ""
          , alternative = "You can define `join :: m (m a) -> m a` instead."
          , laws =
            [ Law "Associativity"
                ["(m ", Method ">>-", " f) ", Method ">>-", " g = m ", Method ">>-", " (\\x -> f x "
                , Method ">>-", " g)"]
            , Law "Flattening"
                [Method "join", " ", Function ".", " ", Method "join", " = ", Method "join", " "
                , Function ".", " ", Method "fmap", " ", Method "join"]
            , Law "Agreement with Apply"
                ["u ", Method "<.>", " v = u ", Method ">>-", " (\\f -> ", Method "fmap", " f v)"]
            , Law "Agreement with join"
                ["m ", Method ">>-", " f = ", Method "join", " (", Method "fmap", " f m)"]
            ]
          , instances = []
          , example = Example "[1,2] >>- (\\x -> [x, -x])\n-- [1,-1,2,-2]" "import Data.Functor.Bind"
          , detail = "Like multiplication of a semigroup, join is associative. Here the operation combines two layers of the same functor by composition."
          }
      )
    , ( classEntry Monad
          [ Note ["Maybe"] "A missing value propagates as Nothing."
          , Note ["[]"] "Combines every possible result in list order."
          , Note ["Either a"] "Stops at the first Left."
          , Note ["IO"] "Performs actions in sequence."
          , Note ["(->) a"] "Passes the same environment to both computations."
          ] Documentation
          { operations = [">>="]
          , description = "Sequence computations where an earlier result determines what happens next."
          , definition = ""
          , alternative = "The unit is `pure`, inherited from Applicative."
          , laws =
            [ Law "Left identity" [Method "pure", " a ", Method ">>=", " k = k a"]
            , Law "Right identity" ["m ", Method ">>=", " ", Method "pure", " = m"]
            , Law "Associativity"
                ["(m ", Method ">>=", " f) ", Method ">>=", " g = m ", Method ">>=", " (\\x -> f x "
                , Method ">>=", " g)"]
            , Law "Applicative coherence"
                ["u ", Method "<*>", " v = u ", Method ">>=", " (\\f -> ", Method "fmap", " f v)"]
            ]
          , instances = []
          , example = Example "Just 4 >>= \\x ->\n  if even x then Just (x `div` 2) else Nothing\n-- Just 2" ""
          , detail = "A do block with a variable binding desugars to bind. You can recover `join` as `(>>= id)`. The class declaration in base does not mention Bind."
          }
      )
    , ( classEntry Alternative
          [ Note ["Maybe"] "Keeps the first Just. If both sides fail, the result is Nothing."
          , Note ["[]"] "Concatenates both lists in order."
          , Note ["IO"] "Runs the second action if the first raises an IO exception."
          , Note ["ReadP"] "Combines possible parses."
          ] Documentation
          { operations = ["empty", "<|>"]
          , description = "Choose between computations and represent failure with an empty alternative."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Associativity"
                ["(x ", Method "<|>", " y) ", Method "<|>", " z = x ", Method "<|>", " (y "
                , Method "<|>", " z)"]
            , Law "Left identity" [Method "empty", " ", Method "<|>", " x = x"]
            , Law "Right identity" ["x ", Method "<|>", " ", Method "empty", " = x"]
            , Law "Repetition (least solutions)"
                [Method "some", " v = (:) ", Function "<$>", " v ", Method "<*>", " ", Method "many"
                , " v\n", Method "many", " v = ", Method "some", " v ", Method "<|>", " ", Method "pure"
                , " []"]
            ]
          , instances = []
          , example = Example "empty <|> Just 8 <|> Just 9\n-- Just 8\n\n[1] <|> [2]\n-- [1,2]" "import Control.Applicative"
          , detail = "Compatible Alt and Plus operations match `<|>` and `empty`. The superclass in base is Applicative. Choice need not be left-biased."
          }
      )
    , ( classEntry MonadPlus
          [ Note ["Maybe"] "Keeps the first Just. If both sides fail, the result is Nothing."
          , Note ["[]"] "Concatenates both lists in order."
          , Note ["ReadP"] "Backtracks across possible parses."
          ] Documentation
          { operations = ["mzero", "mplus"]
          , description = "Use failure and associative choice together with dependent sequencing."
          , definition = "  mzero = empty\n  mplus = (<|>)"
          , alternative = "No methods are required. Both have defaults."
          , laws =
            [ Law "Left zero" [Method "mzero", " ", Method ">>=", " k = ", Method "mzero"]
            , Law "Right zero (documented expectation)"
                ["v ", Method ">>", " ", Method "mzero", " = ", Method "mzero"]
            , Law "Monoid identity"
                [Method "mplus", " ", Method "mzero", " m = m = ", Method "mplus", " m ", Method "mzero"]
            , Law "Associativity"
                [Method "mplus", " (", Method "mplus", " x y) z = ", Method "mplus", " x ("
                , Method "mplus", " y z)"]
            ]
          , instances = []
          , example = Example "[1..5] >>= \\n ->\n  if even n then pure n else mzero\n-- [2,4]" "import Control.Monad"
          , detail = "The zero equations are the expectations in Control.Monad. Observable effects such as IO can complicate right zero. Left catch and distribution are distinct stronger conventions."
          }
      )
    , ( classEntry MonadFail
          [ Note ["Maybe"] "Returns Nothing."
          , Note ["[]"] "Produces no results."
          , Note ["IO"] "Raises an IO error with the message."
          ] Documentation
          { operations = ["fail"]
          , description = "Handle a failed pattern match in do notation inside the computation."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Left zero" [Method "fail", " msg ", Method ">>=", " k = ", Method "fail", " msg"]
            ]
          , instances = []
          , example = Example "fail \"no match\" :: Maybe Int\n-- Nothing" ""
          , detail = "A refutable pattern such as `Just x <- action` may need MonadFail. An ordinary variable pattern always matches."
          }
      )
    , ( classEntry MonadFix
          [ Note ["Maybe"] "Can tie a knot inside Just."
          , Note ["IO"] "Executes the action once and shares its result."
          , Note ["Identity"] "Reduces to an ordinary lazy fixed point."
          ] Documentation
          { operations = ["mfix"]
          , description = "Feed the eventual result back into a computation through a lazy fixed point."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Purity"
                [Method "mfix", " (", Method "pure", " ", Function ".", " h) = ", Method "pure"
                , " (fix h)"]
            , Law "Left shrinking"
                [Method "mfix", " (\\x -> a ", Method ">>=", " \\y -> f x y) = a ", Method ">>="
                , " \\y -> ", Method "mfix", " (\\x -> f x y)"]
            , Law "Sliding (strict h)"
                [Method "mfix", " (", Method "fmap", " h ", Function ".", " f) = ", Method "fmap"
                , " h (", Method "mfix", " (f ", Function ".", " h))"]
            , Law "Nesting"
                [Method "mfix", " (\\x -> ", Method "mfix", " (\\y -> f x y)) = ", Method "mfix"
                , " (\\x -> f x x)"]
            ]
          , instances = []
          , example = Example "fmap (take 4) (mfix (\\xs -> Just (1:xs)))\n-- Just [1,1,1,1]" "import Control.Monad.Fix"
          , detail = "Demanding the feedback value before producing any output can cause divergence. This class supports recursive do notation."
          }
      )
    , ( classEntry MonadZip
          [ Note ["[]"] "Zips to the length of the shorter list."
          , Note ["Maybe"] "A missing value propagates as Nothing."
          , Note ["NonEmpty"] "Zips two nonempty lists."
          ] Documentation
          { operations = ["mzip"]
          , description = "Combine matching positions from two monadic structures."
          , definition = ""
          , alternative = "You can define `mzipWith` instead."
          , laws =
            [ Law "Naturality"
                [Method "fmap", " (f ", Qualified Arrow "***", " g) (", Method "mzip", " x y) = "
                , Method "mzip", " (", Method "fmap", " f x) (", Method "fmap", " g y)"]
            , Law "Information preservation"
                ["If (() ", Method "<$", " x) = (() ", Method "<$", " y), then\n", Method "munzip", " ("
                , Method "mzip", " x y) = (x,y)"]
            ]
          , instances = []
          , example = Example "mzip [1,2,3] \"ab\"\n-- [(1,'a'),(2,'b')]" "import Control.Monad.Zip"
          , detail = "The operator `***` acts on each half of a pair. For lists, mzip pairs corresponding positions while applicative pairing produces every combination."
          }
      )
    , ( classEntry Semigroup
          [ Note ["[a]"] "Appends two lists."
          , Note ["NonEmpty a"] "Appends lists that must each have an element."
          , Note ["Sum a"] "Sum Int — Adds the wrapped numbers."
          , Note ["Ordering"] "Keeps the first non-EQ result."
          ] Documentation
          { operations = ["<>"]
          , description = "Combine two values of the same type. Grouping the operations does not affect the result."
          , definition = ""
          , alternative = "You can define `sconcat` instead."
          , laws =
            [ Law "Associativity"
                ["(x ", Method "<>", " y) ", Method "<>", " z = x ", Method "<>", " (y ", Method "<>"
                , " z)"]
            ]
          , instances = []
          , example = Example "\"type\" <> \"class\"\n-- \"typeclass\"" ""
          , detail = "A semigroup can combine one or more values. A nonempty list has an associative append but no empty list of the same type."
          }
      )
    , ( classEntry Monoid
          [ Note ["[a]"] "Uses the empty list."
          , Note ["Sum a"] "Sum Int — The identity for addition is zero."
          , Note ["Product a"] "Product Int — The identity for multiplication is one."
          , Note ["Ordering"] "EQ lets the next comparison decide."
          ] Documentation
          { operations = ["mempty"]
          , description = "Equip an associative operation with an identity, allowing even an empty collection to fold."
          , definition = ""
          , alternative = "You can define `mconcat` instead. The default `mappend` is `(<>)`."
          , laws =
            [ Law "Left identity" [Method "mempty", " ", Method "<>", " x = x"]
            , Law "Right identity" ["x ", Method "<>", " ", Method "mempty", " = x"]
            , Law "Concatenation"
                [Method "mconcat", " xs = ", Qualified Foldable "foldr", " (", Method "<>", ") "
                , Method "mempty", " xs"]
            ]
          , instances = []
          , example = Example "mconcat [\"type\", mempty, \"class\"]\n-- \"typeclass\"" ""
          , detail = "The same underlying type can carry several monoids. Sum and Product select different operations and identities for numbers."
          }
      )
    , ( presentation Semigroupal (BasedOn Apply) Documentation
          { operations = ["pair"]
          , description = "Pair the results of two existing computations. This presents Apply using products."
          , definition = "pair :: Apply f => f a -> f b -> f (a,b)\npair = liftF2 (,)"
          , alternative = "Equivalent interface: a Functor with `pair`."
          , laws =
            [ Law "Naturality"
                [Method "fmap", " (f ", Qualified Arrow "***", " g) (", Presented "pair", " x y) = "
                , Presented "pair", " (", Method "fmap", " f x) (", Method "fmap", " g y)"]
            , Law "Associativity"
                [Method "fmap", " assoc (", Presented "pair", " (", Presented "pair", " x y) z) = "
                , Presented "pair", " x (", Presented "pair", " y z)"]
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
    , ( presentation Monoidal (Paper "Applicative programming with effects · Conor McBride & Ross Paterson (2008) · Section 7"
                            "https://www.staff.city.ac.uk/~ross/papers/Applicative.pdf#page=10") Documentation
          { operations = ["unit", "pair"]
          , description = "Add a unit to product pairing. This is the strong lax monoidal presentation of Applicative."
          , definition = "unit :: Applicative f => f ()\nunit = pure ()\n\npair :: Applicative f => f a -> f b -> f (a,b)\npair = liftA2 (,)"
          , alternative = "Equivalent interface: a Functor with `pair` and `unit`."
          , laws =
            [ Law "Naturality"
                [Method "fmap", " (f ", Qualified Arrow "***", " g) (", Presented "pair", " x y) = "
                , Presented "pair", " (", Method "fmap", " f x) (", Method "fmap", " g y)"]
            , Law "Associativity"
                [Method "fmap", " assoc (", Presented "pair", " (", Presented "pair", " x y) z) = "
                , Presented "pair", " x (", Presented "pair", " y z)"]
            , Law "Left unit"
                [Method "fmap", " snd (", Presented "pair", " ", Presented "unit", " x) = x"]
            , Law "Right unit"
                [Method "fmap", " fst (", Presented "pair", " x ", Presented "unit", ") = x"]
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
    , ( presentation SumPairing (BasedOn Alt) Documentation
          { operations = ["branch"]
          , description = "Tag each alternative with Left or Right before combining them. This is the sum presentation of Alt."
          , definition = "branch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)"
          , alternative = "Recover choice with `fmap (either id id) (branch x y)`."
          , laws =
            [ Law "Associativity"
                ["(u ", Method "<!>", " v) ", Method "<!>", " w = u ", Method "<!>", " (v "
                , Method "<!>", " w)"]
            , Law "Naturality"
                ["f ", Function "<$>", " (u ", Method "<!>", " v) = (f ", Function "<$>", " u) "
                , Method "<!>", " (f ", Function "<$>", " v)"]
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
    , ( presentation SumUnit (BasedOn Plus) Documentation
          { operations = ["none", "branch"]
          , description = "Use Void as the unit of Either. This adds an impossible alternative to sum pairing."
          , definition = "none :: Plus f => f Void\nnone = zero\n\nbranch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)"
          , alternative = "Recover `zero = fmap absurd none`."
          , laws =
            [ Law "Associativity"
                ["(u ", Method "<!>", " v) ", Method "<!>", " w = u ", Method "<!>", " (v "
                , Method "<!>", " w)"]
            , Law "Naturality"
                ["f ", Function "<$>", " (u ", Method "<!>", " v) = (f ", Function "<$>", " u) "
                , Method "<!>", " (f ", Function "<$>", " v)"]
            , Law "Left unit"
                [Method "fmap", " (either absurd ", Function "id", ") (", Presented "branch", " "
                , Presented "none", " v) = v"]
            , Law "Right unit"
                [Method "fmap", " (either ", Function "id", " absurd) (", Presented "branch", " v "
                , Presented "none", ") = v"]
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
    , ( presentation Join (BasedOn Bind) Documentation
          { operations = ["join"]
          , description = "Collapse two nested layers into one. This is semigroup multiplication under functor composition."
          , definition = "join :: Bind m => m (m a) -> m a\njoin x = x >>- id"
          , alternative = "Recover `m >>- k = join (fmap k m)`."
          , laws =
            [ Law "Associativity"
                [Method "join", " ", Function ".", " ", Method "join", " = ", Method "join", " "
                , Function ".", " ", Method "fmap", " ", Method "join"]
            , Law "Naturality"
                [Method "fmap", " f ", Function ".", " ", Method "join", " = ", Method "join", " "
                , Function ".", " ", Method "fmap", " (", Method "fmap", " f)"]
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
    , ( presentation UnitAndJoin (BasedOn Monad) Documentation
          { operations = ["pure", "join"]
          , description = "Monad is a monoid under endofunctor composition. The unit injects a value and join flattens nesting."
          , definition = "unitM :: Monad m => a -> m a\nunitM = pure\n\njoin :: Monad m => m (m a) -> m a\njoin x = x >>= id"
          , alternative = "Recover `m >>= k = join (fmap k m)`."
          , laws =
            [ Law "Associativity"
                [Presented "join", " ", Function ".", " ", Presented "join", " = ", Presented "join"
                , " ", Function ".", " ", Method "fmap", " ", Presented "join"]
            , Inverse "Left unit" (Presented "join") (Method "pure")
            , Law "Right unit"
                [Presented "join", " ", Function ".", " ", Method "fmap", " ", Method "pure", " = "
                , Function "id"]
            , Law "Naturality"
                [Method "fmap", " f ", Function ".", " ", Presented "join", " = ", Presented "join", " "
                , Function ".", " ", Method "fmap", " (", Method "fmap", " f)"]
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
    , ( classEntry Foldable
          [ Note ["[]"] "Combines elements from left to right."
          , Note ["Maybe"] "Contributes zero or one value."
          , Note ["(,) a"] "Visits only the second position."
          , Note ["NonEmpty"] "Visits at least one element."
          ] Documentation
          { operations = ["foldMap"]
          , description = "Summarize a structure by combining its elements in a consistent order."
          , definition = ""
          , alternative = "You can define `foldr` instead."
          , laws =
            [ Law "Right fold"
                [Method "foldr", " f z t = appEndo (", Method "foldMap", " (Endo ", Function "."
                , " f) t) z"]
            , Law "Left fold"
                [Method "foldl", " f z t = appEndo (getDual (", Method "foldMap", " (Dual "
                , Function ".", " Endo ", Function ".", " flip f) t)) z"]
            , Law "Consistency" [Method "fold", " t = ", Method "foldMap", " ", Function "id", " t"]
            ]
          , instances = []
          , example = Example "foldMap show [1,2,3]\n-- \"123\"" ""
          , detail = "Empty structures contribute mempty. Endo wraps an endomorphism, and Dual reverses the order of the monoid operation."
          }
      )
    , ( classEntry Foldable1
          [ Note ["NonEmpty"] "The result always has at least one element."
          , Note ["Identity"] "Contains exactly one value."
          , Note ["(,) a"] "Visits only the second position."
          ] Documentation
          { operations = ["foldMap1"]
          , description = "Fold a nonempty structure using a Semigroup. There is no empty case to handle."
          , definition = ""
          , alternative = "You can define `foldrMap1` instead."
          , laws =
            [ Law "Consistency for monoids" [Method "foldMap1", " f t = ", Method "foldMap", " f t"]
            , Law "Reduction" [Method "fold1", " t = ", Method "foldMap1", " ", Function "id", " t"]
            , Law "Order"
                [Method "foldMap1", " f t = ", Qualified Semigroup "sconcat", " ("
                , Qualified Functor "fmap", " f (", Method "toNonEmpty", " t))"]
            ]
          , instances = []
          , example = Example "foldMap1 show (1 :| [2,3])\n-- \"123\"" "import Data.Foldable1\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "Foldable1 is in base since 4.18. Its extra guarantee on the structure allows a weaker constraint on the accumulator."
          }
      )
    , ( classEntry Traversable
          [ Note ["[]"] "Visits elements from left to right."
          , Note ["Maybe"] "Nothing requires no effects."
          , Note ["(,) a"] "Visits only the second position."
          , Note ["Either a"] "Traverses the Right branch."
          ] Documentation
          { operations = ["traverse"]
          , description = "Run an effect at each position and rebuild the original shape inside the effect."
          , definition = ""
          , alternative = "You can define `sequenceA` instead."
          , laws =
            [ Law "Identity" [Method "traverse", " Identity = Identity"]
            , Law "Composition"
                [Method "traverse", " (Compose ", Function ".", " ", Method "fmap", " g ", Function "."
                , " f) = Compose ", Function ".", " ", Method "fmap", " (", Method "traverse", " g) "
                , Function ".", " ", Method "traverse", " f"]
            , Law "Naturality"
                ["h ", Function ".", " ", Method "traverse", " f = ", Method "traverse", " (h "
                , Function ".", " f)\n-- for applicative transformations h"]
            , Law "Coherence" [Method "fmap", " = fmapDefault\n", Method "foldMap", " = foldMapDefault"]
            ]
          , instances = []
          , example = Example "traverse (\\x -> if x > 0 then Just x else Nothing) [1,2]\n-- Just [1,2]" ""
          , detail = "The Applicative constraint belongs to the effect f. The container t needs Functor and Foldable instances."
          }
      )
    , ( classEntry Traversable1
          [ Note ["NonEmpty"] "The result always has at least one element."
          , Note ["Identity"] "Contains exactly one value."
          , Note ["(,) a"] "Visits only the second position."
          ] Documentation
          { operations = ["traverse1"]
          , description = "Traverse at least one element, so the effect only needs Apply."
          , definition = ""
          , alternative = "You can define `sequence1` instead."
          , laws =
            [ Law "Identity" [Method "traverse1", " Identity = Identity"]
            , Law "Naturality for Apply transformations"
                ["h ", Function ".", " ", Method "traverse1", " f = ", Method "traverse1", " (h "
                , Function ".", " f)"]
            , Law "Agreement for compatible effects"
                [Method "traverse1", " f t = ", Method "traverse", " f t"]
            , Law "Composition"
                [Method "traverse1", " (Compose ", Function ".", " ", Method "fmap", " g ", Function "."
                , " f) = Compose ", Function ".", " ", Method "fmap", " (", Method "traverse1", " g) "
                , Function ".", " ", Method "traverse1", " f"]
            ]
          , instances = []
          , example = Example "traverse1 Just (1 :| [2,3])\n-- Just (1 :| [2,3])" "import Data.Semigroup.Traversable\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "A traversal of an empty structure would have to manufacture an effect. Nonemptiness means the first element can supply it."
          }
      )
    , ( classEntry Bifunctor
          [ Note ["Either"] "Acts on the branch that is present."
          , Note ["(,)"] "Uses both positions of a pair."
          ] Documentation
          { operations = ["bimap"]
          , description = "Map covariantly over both parameters of a two-argument type constructor."
          , definition = ""
          , alternative = "Alternatively, define both `first` and `second`."
          , laws =
            [ Law "Identity"
                [Method "bimap", " ", Function "id", " ", Function "id", " = ", Function "id"]
            , Law "Composition"
                [Method "bimap", " (f ", Function ".", " g) (h ", Function ".", " i) = ", Method "bimap"
                , " f h ", Function ".", " ", Method "bimap", " g i"]
            , Law "Superclass coherence" [Method "second", " = ", Qualified Functor "fmap"]
            ]
          , instances = []
          , example = Example "bimap length (+1) (\"hi\", 3)\n-- (2,4)" "import Data.Bifunctor"
          , detail = "Since base 4.18, fixing any first argument must give a Functor. The graph shows this quantified requirement with one edge."
          }
      )
    , ( classEntry Bifoldable
          [ Note ["Either"] "Acts on the branch that is present."
          , Note ["(,)"] "Uses both positions of a pair."
          ] Documentation
          { operations = ["bifoldMap"]
          , description = "Map both parameter positions to a common monoid and combine the contributions."
          , definition = ""
          , alternative = "You can define `bifoldr` instead."
          , laws =
            [ Law "Reduction"
                [Method "bifold", " = ", Method "bifoldMap", " ", Function "id", " ", Function "id"]
            , Law "Right fold"
                [Method "bifoldMap", " f g = ", Method "bifoldr", " ((", Qualified Semigroup "<>", ") "
                , Function ".", " f) ((", Qualified Semigroup "<>", ") ", Function ".", " g) "
                , Qualified Monoid "mempty"]
            , Law "With Bifunctor"
                [Method "bifoldMap", " f g = ", Method "bifold", " ", Function ".", " "
                , Qualified Bifunctor "bimap", " f g"]
            ]
          , instances = []
          , example = Example "bifoldMap show id (3,\" apples\")\n-- \"3 apples\"" "import Data.Bifoldable"
          , detail = ""
          }
      )
    , ( classEntry Bitraversable
          [ Note ["Either"] "Acts on the branch that is present."
          , Note ["(,)"] "Uses both positions of a pair."
          ] Documentation
          { operations = ["bitraverse"]
          , description = "Traverse both parameters using the same applicative effect."
          , definition = ""
          , alternative = "`bisequenceA` is a derived helper."
          , laws =
            [ Law "Identity" [Method "bitraverse", " Identity Identity = Identity"]
            , Law "Naturality for applicative transformations"
                ["h ", Function ".", " ", Method "bitraverse", " f g = ", Method "bitraverse", " (h "
                , Function ".", " f) (h ", Function ".", " g)"]
            , Law "Composition"
                [Method "bitraverse", " (Compose ", Function ".", " ", Qualified Functor "fmap", " h "
                , Function ".", " f) (Compose ", Function ".", " ", Qualified Functor "fmap", " k "
                , Function ".", " g) = Compose ", Function ".", " ", Qualified Functor "fmap", " ("
                , Method "bitraverse", " h k) ", Function ".", " ", Method "bitraverse", " f g"]
            ]
          , instances = []
          , example = Example "bitraverse Just Just (1,True)\n-- Just (1,True)" "import Data.Bitraversable"
          , detail = ""
          }
      )
    , ( classEntry Extend
          [ Note ["[]"] "Each position sees the suffix starting there."
          , Note ["Maybe"] "There is no observation position in Nothing."
          , Note ["Identity"] "Contains exactly one value."
          , Note ["NonEmpty"] "The result always has at least one element."
          ] Documentation
          { operations = ["extended"]
          , description = "Compute a new result at each position by inspecting its surrounding context."
          , definition = ""
          , alternative = "You can define `duplicated` instead."
          , laws =
            [ Law "Coassociativity"
                [Method "duplicated", " ", Function ".", " ", Method "duplicated", " = ", Method "fmap"
                , " ", Method "duplicated", " ", Function ".", " ", Method "duplicated"]
            , Law "Extension"
                [Method "extended", " f ", Function ".", " ", Method "extended", " g = "
                , Method "extended", " (f ", Function ".", " ", Method "extended", " g)"]
            , Law "Coherence"
                [Method "extended", " f = ", Method "fmap", " f ", Function ".", " "
                , Method "duplicated", "\n", Method "duplicated", " = ", Method "extended", " "
                , Function "id"]
            ]
          , instances = []
          , example = Example "extended length [1,2,3]\n-- [3,2,1]" "import Data.Functor.Extend"
          , detail = "The dual of Bind. A possibly empty list has no total way to extract its first element, but it can still expose all suffixes."
          }
      )
    , ( classEntry Comonad
          [ Note ["NonEmpty"] "Observes the head and extends over nonempty suffixes."
          , Note ["Identity"] "Contains exactly one value."
          , Note ["(,) a"] "Observes a value paired with a fixed environment."
          ] Documentation
          { operations = ["extract", "extend"]
          , description = "Observe a focused value and extend a context-dependent calculation to every focus."
          , definition = ""
          , alternative = "You can replace `extend` with `duplicate`."
          , laws =
            [ Inverse "Left counit" (Method "extract") (Method "duplicate")
            , Law "Right counit"
                [Method "fmap", " ", Method "extract", " ", Function ".", " ", Method "duplicate", " = "
                , Function "id"]
            , Law "Coassociativity"
                [Method "duplicate", " ", Function ".", " ", Method "duplicate", " = ", Method "fmap"
                , " ", Method "duplicate", " ", Function ".", " ", Method "duplicate"]
            , Law "Coherence"
                [Method "extend", " f = ", Method "fmap", " f ", Function ".", " ", Method "duplicate"]
            ]
          , instances = []
          , example = Example "extract (1 :| [2,3])\n-- 1" "import Control.Comonad\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "Comonad is the categorical dual of Monad. Control.Comonad declares Functor as its superclass, with no Extend constraint."
          }
      )
    , ( classEntry Semigroupoid
          [ Note ["(->)"] "Ordinary functions."
          , Note ["Kleisli a"] "Kleisli Maybe — Functions that can return Nothing."
          , Note ["Kleisli a"] "Kleisli [] — Functions with zero or more possible results."
          , Note ["(,)"] "Composition retains the two outer endpoints."
          ] Documentation
          { operations = ["o"]
          , description = "Compose arrows with matching endpoints. No identity arrow is required."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Associativity"
                [Method "o", " h (", Method "o", " g f) = ", Method "o", " (", Method "o", " h g) f"]
            ]
          , instances = []
          , example = Example "o (+1) (*2) 3\n-- 7" "import Data.Semigroupoid"
          , detail = "A semigroupoid with one object behaves like a semigroup. A Kleisli arrow only needs Bind for composition."
          }
      )
    , ( classEntry Category
          [ Note ["(->)"] "Ordinary functions."
          , Note ["Kleisli a"] "Kleisli Maybe — Functions that can return Nothing."
          , Note ["Kleisli a"] "Kleisli [] — Functions with zero or more possible results."
          ] Documentation
          { operations = ["id", "(.)"]
          , description = "Compose compatible arrows and provide an identity at every object."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Associativity"
                ["h ", Method ".", " (g ", Method ".", " f) = (h ", Method ".", " g) ", Method ".", " f"]
            , Law "Left identity" [Method "id", " ", Method ".", " f = f"]
            , Law "Right identity" ["f ", Method ".", " ", Method "id", " = f"]
            ]
          , instances = []
          , example = Example "(C.id C.. (+1)) 4\n-- 5" "import qualified Control.Category as C"
          , detail = "The actual class is kind-polymorphic. The simpler signature here suppresses the kind annotation. No Semigroupoid instance is required by base."
          }
      )
    , ( classEntry Arrow
          [ Note ["(->)"] "Ordinary functions."
          , Note ["Kleisli a"] "Kleisli Maybe — Functions that can return Nothing."
          , Note ["Kleisli a"] "Kleisli [] — Functions with zero or more possible results."
          ] Documentation
          { operations = ["arr", "first"]
          , description = "Embed functions into a category and run an arrow on one component of a pair."
          , definition = ""
          , alternative = "You can replace `first` with `(***)`."
          , laws =
            [ Law "Identity" [Method "arr", " ", Function "id", " = ", Method "id"]
            , Law "Composition"
                [Method "arr", " (f >>> g) = ", Method "arr", " f >>> ", Method "arr", " g"]
            , Law "Lifting"
                [Method "first", " (", Method "arr", " f) = ", Method "arr", " (", Method "first", " f)"]
            , Law "Sequencing"
                [Method "first", " (f >>> g) = ", Method "first", " f >>> ", Method "first", " g"]
            , Law "Projection"
                [Method "first", " f >>> ", Method "arr", " fst = ", Method "arr", " fst >>> f"]
            , Law "Independence"
                [Method "first", " f >>> ", Method "arr", " (", Function "id", " ", Method "***"
                , " g) = ", Method "arr", " (", Function "id", " ", Method "***", " g) >>> "
                , Method "first", " f"]
            , Law "Reassociation"
                [Method "first", " (", Method "first", " f) >>> ", Method "arr", " assoc = "
                , Method "arr", " assoc >>> ", Method "first", " f"]
            ]
          , instances = []
          , example = Example "first (+1) (3, \"ok\")\n-- (4,\"ok\")" "import Control.Arrow"
          , detail = "Use the standard reassociation of tuples, `assoc ((a,b),c) = (a,(b,c))`. Its inverse is unassoc."
          }
      )
    , ( classEntry ArrowChoice
          [ Note ["(->)"] "Ordinary functions."
          , Note ["Kleisli a"] "Kleisli Maybe — Functions that can return Nothing."
          , Note ["Kleisli a"] "Kleisli [] — Functions with zero or more possible results."
          ] Documentation
          { operations = ["left"]
          , description = "Route a sum through different arrows according to its constructor."
          , definition = ""
          , alternative = "You can define `(+++)` instead."
          , laws =
            [ Law "Lifting"
                [Method "left", " (", Method "arr", " f) = ", Method "arr", " (", Method "left", " f)"]
            , Law "Sequencing"
                [Method "left", " (f >>> g) = ", Method "left", " f >>> ", Method "left", " g"]
            , Law "Injection"
                ["f >>> ", Method "arr", " Left = ", Method "arr", " Left >>> ", Method "left", " f"]
            , Law "Independence"
                [Method "left", " f >>> ", Method "arr", " (", Function "id", " ", Method "+++"
                , " g) = ", Method "arr", " (", Function "id", " ", Method "+++", " g) >>> "
                , Method "left", " f"]
            , Law "Reassociation"
                [Method "left", " (", Method "left", " f) >>> ", Method "arr", " assocSum = "
                , Method "arr", " assocSum >>> ", Method "left", " f"]
            ]
          , instances = []
          , example = Example "((+1) ||| length) (Right \"hi\")\n-- 2" "import Control.Arrow"
          , detail = "Here assocSum converts Either (Either a b) c into Either a (Either b c) without changing the selected case."
          }
      )
    , ( classEntry ArrowApply
          [ Note ["(->)"] "Ordinary functions."
          , Note ["Kleisli a"] "Kleisli Maybe — Functions that can return Nothing."
          , Note ["Kleisli a"] "Kleisli [] — Functions with zero or more possible results."
          ] Documentation
          { operations = ["app"]
          , description = "Accept an arrow as part of the input and apply it dynamically."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Evaluation"
                [Method "first", " (", Method "arr", " (\\x -> ", Method "arr", " (\\y -> (x,y)))) >>> "
                , Method "app", " = ", Method "id"]
            , Law "Input composition"
                [Method "first", " (", Method "arr", " (g >>>)) >>> ", Method "app", " = "
                , Method "second", " g >>> ", Method "app"]
            , Law "Output composition"
                [Method "first", " (", Method "arr", " (>>> h)) >>> ", Method "app", " = ", Method "app"
                , " >>> h"]
            ]
          , instances = []
          , example = Example "app ((*2), 6)\n-- 12" "import Control.Arrow"
          , detail = "ArrowApply supports dynamic selection. The ArrowMonad wrapper uses this power to implement bind."
          }
      )
    , ( classEntry ArrowLoop
          [ Note ["(->)"] "Ties a lazy recursive knot."
          , Note ["Kleisli a"] "Kleisli Maybe — Uses the MonadFix instance of Maybe."
          ] Documentation
          { operations = ["loop"]
          , description = "Feed part of an output back as input using a lazy feedback loop."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Extension"
                [Method "loop", " (", Method "arr", " f) = ", Method "arr"
                , " (\\b -> fst (fix (\\ ~(_,d) -> f (b,d))))"]
            , Law "Left tightening"
                [Method "loop", " (", Method "first", " h >>> f) = h >>> ", Method "loop", " f"]
            , Law "Right tightening"
                [Method "loop", " (f >>> ", Method "first", " h) = ", Method "loop", " f >>> h"]
            , Law "Sliding"
                [Method "loop", " (f >>> ", Method "arr", " (", Function "id", " ", Method "***"
                , " k)) = ", Method "loop", " (", Method "arr", " (", Function "id", " ", Method "***"
                , " k) >>> f)"]
            , Law "Vanishing"
                [Method "loop", " (", Method "loop", " f) = ", Method "loop", " (", Method "arr"
                , " unassoc >>> f >>> ", Method "arr", " assoc)"]
            , Law "Superposing"
                [Method "second", " (", Method "loop", " f) = ", Method "loop", " (", Method "arr"
                , " assoc >>> ", Method "second", " f >>> ", Method "arr", " unassoc)"]
            ]
          , instances = []
          , example = Example "loop (\\(x,y) -> (y + 1, x * 2)) 3\n-- 7" "import Control.Arrow"
          , detail = "Use the standard reassociation of tuples, `assoc ((a,b),c) = (a,(b,c))`. Its inverse is unassoc."
          }
      )
    , ( classEntry ArrowZero
          [ Note ["Kleisli a"] "Kleisli Maybe — Uses Nothing for failure and first success for choice."
          , Note ["Kleisli a"] "Kleisli [] — Uses no results for failure and concatenation for choice."
          ] Documentation
          { operations = ["zeroArrow"]
          , description = "Represent an arrow that produces no successful result."
          , definition = ""
          , alternative = "No standalone equations are specified in Control.Arrow."
          , laws =
            [ Law "When ArrowPlus is present"
                [Method "zeroArrow", " ", Qualified ArrowPlus "<+>", " f = f\nf "
                , Qualified ArrowPlus "<+>", " ", Method "zeroArrow", " = f"]
            ]
          , instances = []
          , example = Example "runKleisli zeroArrow 3 :: Maybe Int\n-- Nothing" "import Control.Arrow"
          , detail = ""
          }
      )
    , ( classEntry ArrowPlus
          [ Note ["Kleisli a"] "Kleisli Maybe — Uses Nothing for failure and first success for choice."
          , Note ["Kleisli a"] "Kleisli [] — Uses no results for failure and concatenation for choice."
          ] Documentation
          { operations = ["<+>"]
          , description = "Combine arrows with the same input and output types using associative choice."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Associativity"
                ["(f ", Method "<+>", " g) ", Method "<+>", " h = f ", Method "<+>", " (g "
                , Method "<+>", " h)"]
            , Law "Identity"
                [Method "zeroArrow", " ", Method "<+>", " f = f = f ", Method "<+>", " "
                , Method "zeroArrow"]
            ]
          , instances = []
          , example = Example "let f = Kleisli (\\x -> [x])\nrunKleisli (f <+> f) 4\n-- [4,4]" "import Control.Arrow"
          , detail = ""
          }
      )
    , ( classEntry Contravariant
          [ Note ["Predicate"] "Consumes a value to produce a Boolean."
          , Note ["Comparison"] "Compares two inputs."
          , Note ["Equivalence"] "Checks whether two inputs are equivalent."
          , Note ["Op a"] "Pre-composes a function whose result type is fixed."
          ] Documentation
          { operations = ["contramap"]
          , description = "Adapt a consumer by transforming values before it receives them."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Identity" [Method "contramap", " ", Function "id", " = ", Function "id"]
            , Law "Composition"
                [Method "contramap", " (g ", Function ".", " f) = ", Method "contramap", " f "
                , Function ".", " ", Method "contramap", " g"]
            ]
          , instances = []
          , example = Example "let p = contramap length (Predicate even)\ngetPredicate p \"hi\"\n-- True" "import Data.Functor.Contravariant"
          , detail = ""
          }
      )
    , ( classEntry Divise
          [ Note ["Predicate"] "Consumes a value to produce a Boolean."
          , Note ["Comparison"] "Compares two inputs."
          , Note ["Equivalence"] "Checks whether two inputs are equivalent."
          ] Documentation
          { operations = ["divise"]
          , description = "Split one input and feed both pieces to consumers. This is the contravariant counterpart of Apply."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Associativity of splitting"
                [Alias "both" "divise", " (", Alias "both" "divise", " x y) z = ", Alias "both" "divise"
                , " x (", Alias "both" "divise", " y z)"]
            , Law "With compatible Divisible" [Method "divise", " = ", Qualified Divisible "divide"]
            ]
          , instances = []
          , example = Example "let p = divise id (Predicate even) (Predicate odd)\ngetPredicate p (2,3)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divise"
          , detail = "In the law, `both = divise (\\x -> (x,x))` sends the same value to both consumers."
          }
      )
    , ( classEntry Divisible
          [ Note ["Predicate"] "Consumes a value to produce a Boolean."
          , Note ["Comparison"] "Compares two inputs."
          , Note ["Equivalence"] "Checks whether two inputs are equivalent."
          ] Documentation
          { operations = ["divide", "conquer"]
          , description = "Combine two consumers and provide a neutral consumer that ignores its input."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Associativity of splitting"
                [Alias "both" "divide", " (", Alias "both" "divide", " x y) z = ", Alias "both" "divide"
                , " x (", Alias "both" "divide", " y z)"]
            , Law "Left unit" [Alias "both" "divide", " ", Method "conquer", " x = x"]
            , Law "Right unit" [Alias "both" "divide", " x ", Method "conquer", " = x"]
            ]
          , instances = []
          , example = Example "let p = divide id (Predicate even) conquer\ngetPredicate p (4,False)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divisible"
          , detail = "In the laws, `both = divide (\\x -> (x,x))`. For predicates, both is conjunction and conquer always returns True."
          }
      )
    , ( classEntry Decide
          [ Note ["Predicate"] "Consumes a value to produce a Boolean."
          , Note ["Comparison"] "Compares two inputs."
          , Note ["Equivalence"] "Checks whether two inputs are equivalent."
          ] Documentation
          { operations = ["decide"]
          , description = "Route each input to one of two consumers. This is the contravariant counterpart of Alt."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Reassociation"
                [Alias "route" "decide", " (", Alias "route" "decide", " x y) z = ", Method "contramap"
                , " assocSum (", Alias "route" "decide", " x (", Alias "route" "decide", " y z))"]
            , Law "With compatible Decidable" [Method "decide", " = ", Qualified Decidable "choose"]
            ]
          , instances = []
          , example = Example "let p = decide id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Right \"\")\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Decide"
          , detail = "Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right."
          }
      )
    , ( classEntry Conclude
          [ Note ["Predicate"] "Consumes a value to produce a Boolean."
          , Note ["Comparison"] "Compares two inputs."
          , Note ["Equivalence"] "Checks whether two inputs are equivalent."
          ] Documentation
          { operations = ["conclude"]
          , description = "Give a consumer an impossible input as the identity for routing."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Left unit"
                [Alias "route" "decide", " ", Alias "none" "conclude", " x = ", Method "contramap"
                , " (either absurd ", Function "id", ") x"]
            , Law "Right unit"
                [Alias "route" "decide", " x ", Alias "none" "conclude", " = ", Method "contramap"
                , " (either ", Function "id", " absurd) x"]
            ]
          , instances = []
          , example = Example "let p = decide Left (Predicate odd) (conclude id)\ngetPredicate p 5\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Decide\nimport Data.Functor.Contravariant.Conclude"
          , detail = "Use `route = decide id` and `none = conclude id`. A value of Void cannot be supplied, so the other consumer handles every possible input."
          }
      )
    , ( classEntry Decidable
          [ Note ["Predicate"] "Consumes a value to produce a Boolean."
          , Note ["Comparison"] "Compares two inputs."
          , Note ["Equivalence"] "Checks whether two inputs are equivalent."
          ] Documentation
          { operations = ["choose", "lose"]
          , description = "Extend product consumers with a choice of branches and an impossible branch."
          , definition = ""
          , alternative = ""
          , laws =
            [ Law "Reassociation"
                [Alias "route" "choose", " (", Alias "route" "choose", " x y) z = ", Method "contramap"
                , " assocSum (", Alias "route" "choose", " x (", Alias "route" "choose", " y z))"]
            , Law "Left unit"
                [Alias "route" "choose", " ", Alias "none" "lose", " x = ", Method "contramap"
                , " (either absurd ", Function "id", ") x"]
            , Law "Right unit"
                [Alias "route" "choose", " x ", Alias "none" "lose", " = ", Method "contramap"
                , " (either ", Function "id", " absurd) x"]
            ]
          , instances = []
          , example = Example "let p = choose id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Left 4)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divisible"
          , detail = "Use `route = choose id` and `none = lose id`. Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right."
          }
      )
    , ( classEntry Profunctor
          [ Note ["(->)"] "Ordinary functions."
          , Note ["Kleisli a"] "Kleisli Maybe — Functions that can return Nothing."
          , Note ["Kleisli a"] "Kleisli [] — Functions with zero or more possible results."
          ] Documentation
          { operations = ["dimap"]
          , description = "Adapt the input contravariantly and the output covariantly."
          , definition = ""
          , alternative = "Alternatively, define both `lmap` and `rmap`."
          , laws =
            [ Law "Identity"
                [Method "dimap", " ", Function "id", " ", Function "id", " = ", Function "id"]
            , Law "Composition"
                [Method "dimap", " (f ", Function ".", " g) (h ", Function ".", " i) = ", Method "dimap"
                , " g h ", Function ".", " ", Method "dimap", " f i"]
            , Law "Coherence"
                [Method "dimap", " f g = ", Method "lmap", " f ", Function ".", " ", Method "rmap", " g"]
            ]
          , instances = []
          , example = Example "dimap length show (+1) \"cat\"\n-- \"4\"" "import Data.Profunctor"
          , detail = "For functions, `dimap f g h = g . h . f`. A Bifunctor maps both arguments in the same direction."
          }
      )
    ]
  , relationships =
    [ Conceptual Extension (Class Apply) (Class Applicative)
        "Add pure to compatible application."
    , Conceptual Extension (Class Bind) (Class Monad)
        "Add pure to compatible bind."
    , Conceptual Extension (Class Plus) (Class Alternative)
        "Supply compatible applicative structure."
    , Conceptual Extension (Class Semigroupoid) (Class Category)
        "Add identity arrows."
    , Conceptual Extension (Class Extend) (Class Comonad)
        "Add extract to compatible extension."
    , Conceptual Extension (Class Divise) (Class Divisible)
        "Add the neutral consumer conquer."
    , Conceptual Extension (Class Conclude) (Class Decidable)
        "Supply compatible Divisible operations."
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
