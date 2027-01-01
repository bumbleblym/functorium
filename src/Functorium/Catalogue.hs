-- The exporter assembles these static articles once. Avoid inlining their literal text.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}

-- | Canonical definitions, laws, instances, links and comparison notes.
module Functorium.Catalogue (catalogue) where

import Data.String (fromString)
import Data.Aeson (eitherDecodeFileStrict, withObject, (.:))
import Data.Aeson.Types (parseEither)
import Language.Haskell.TH.Syntax (addDependentFile, lift, runIO)
import Functorium.Universe (localIds)
import Functorium.Laws (classSource, formVocabulary, formOwner, formLaws, ownedSets, bookRecord)
import qualified Functorium.Laws as Book
import qualified Data.Map.Strict as Map
import Functorium.Declarations (packageVersions)
import Functorium.Model
import Functorium.Hierarchy (currentEvidence)
import Functorium.LawExchange (localLanguage)
import qualified Functorium.Findings as Research
import qualified Functorium.Atlas as A
import Data.Functor.Contravariant (Op, Predicate)
import Data.IntMap (IntMap)
import Data.Functor.Identity (Identity)
import Data.List.NonEmpty (NonEmpty)
import Language.Haskell.TH (Type (..))
import Control.Applicative (ZipList, empty, (<|>))
import Control.Arrow (Kleisli)
import Control.Monad (mplus, mzero)
import Data.Functor.Const (Const)
import qualified Data.Functor.Contravariant as Contra
import Data.Monoid (Product, Sum)
import Data.Sequence (Seq)
import Text.ParserCombinators.ReadP (ReadP)
import Language.Haskell.TH (Exp (VarE))
import Functorium.ClassEntry (note, var, classEntry, Layout (..), classEntryWith)
import qualified Functorium.Functors as Functors

-- The class scope and form vocabulary are checked by the law book.
presentation :: PresentationId -> ([Law] -> Documentation) -> (ConceptId,Concept)
presentation form make =
  case [c | Equivalence c f _ <- relationships catalogue, f == form] of
    [cls] | cls == formOwner form, operations doc == formVocabulary form -> (Form form, Presentation (publication bookRecord form) doc)
    _ -> error ("unexpected class or operations for " ++ show form)
  where doc = make (formLaws form)

catalogue :: Catalogue
catalogue = Catalogue
  { atlas = A.atlas (relationships catalogue) (concepts catalogue)
  , findings = Research.research (headComparisons catalogue)
  , lawSources = Map.fromList [(Class c, classSource c) | c <- localIds]
  , proposalEvidence = currentEvidence
  , language = localLanguage Book.book
  , lawSets = map fst ownedSets
  , lawRecord = bookRecord
  , lawCases = Book.lawCases
  , trialCoverage = Map.fromListWith (flip (++)) [(r,[(h,n,failure)]) | (r,h,n,failure) <- Book.probeCoverage]
  , nixpkgs = fromString $(do
      let file = "flake.lock"
      addDependentFile file
      lockBytes <- runIO (eitherDecodeFileStrict file)
      let revision = withObject "lock" $ \o -> do
            nodes <- o .: "nodes"
            root <- o .: "root"
            inputs <- nodes .: root >>= (.: "inputs")
            packageSet <- inputs .: "nixpkgs"
            nodes .: packageSet >>= (.: "locked") >>= (.: "rev")
      either fail lift (lockBytes >>= parseEither revision :: Either String String))
  , packages = Map.fromList packageVersions
  , concepts = Map.fromList $ Functors.entries ++
    [ ( classEntry Functor
          [ note [ConT ''Maybe] "This instance maps over Just and preserves Nothing."
          , note [ListT] "This instance maps over each element."
          , note [ConT ''Either `AppT` var 'a'] "This instance transforms only Right."
          , note [ArrowT `AppT` var 'a'] "This instance post-composes the result of a function."
          , note [ConT ''IO] "This instance transforms the result of an action."
          ] (\canonical -> Documentation
          { operations = ["fmap"]
          , description = "Transform the values inside a context while preserving its structure."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "fmap length (Just \"Haskell\")\n-- Just 7" ""
          , detail = "The operator <$> is the infix spelling of fmap. A Functor alone cannot combine 2 independent contexts."
          })
      )
    , ( classEntry Apply
          [ note [ConT ''Maybe] "A missing value propagates as Nothing."
          , note [ListT] "This instance combines every possible result in list order."
          , note [ConT ''IntMap] "This instance combines values only at matching keys."
          , note [ConT ''Const `AppT` var 'a'] "This instance combines annotations using their semigroup operation. No identity is needed."
          , note [ConT ''IO] "This instance performs actions in sequence."
          ] (\canonical -> Documentation
          { operations = ["<.>"]
          , description = "Apply a function in 1 context to a value in another. Both contexts must already exist."
          , definition = ""
          , alternative = "You can define `liftF2` instead of `(<.>)`."
          , laws = canonical
          , instances = []
          , example = Example "(+) <$> Just 2 <.> Just 3\n-- Just 5" "import Data.Functor.Apply"
          , detail = "IntMap is a useful dividing line. Application intersects its key sets. A lawful pure would need to supply a value at every key, which this instance does not provide."
          })
      )
    , ( classEntryWith [AlignMethods] [] Applicative
          [ note [ConT ''Maybe] "A missing value propagates as Nothing."
          , note [ListT] "This instance combines every possible result in list order."
          , note [ConT ''Either `AppT` var 'a'] "This instance stops at the first Left."
          , note [ConT ''IO] "This instance performs actions in sequence."
          , note [ConT ''ZipList] "This instance zips functions and arguments pointwise. Its pure repeats a value indefinitely."
          , note [ConT ''Const `AppT` var 'a'] "This instance combines annotations using their monoid operation and uses mempty for pure."
          ] (\canonical -> Documentation
          { operations = ["pure", "<*>"]
          , description = "Lift pure values into a context and combine independent computations."
          , definition = ""
          , alternative = "You can define `liftA2` instead of `(<*>)`."
          , laws = canonical
          , instances = []
          , example = Example "(+) <$> Just 2 <*> Just 3\n-- Just 5\n\npure 42 :: Maybe Int\n-- Just 42" ""
          , detail = "Independence means the next computation is chosen in advance. Effects can still run in order. For a lawful instance, `fmap f x = pure f <*> x`."
          })
      )
    , ( classEntry Alt
          [ note [ConT ''Maybe] "This instance keeps the first Just. If both sides fail, the result is Nothing."
          , note [ListT] "This instance concatenates both lists in order."
          , note [ConT ''IntMap] "This instance takes a left-biased union of keys."
          , note [ConT ''NonEmpty] "Concatenation needs an empty list for an identity. NonEmpty has no such value."
          ] (\canonical -> Documentation
          { operations = ["<!>"]
          , description = "Combine 2 alternatives of the same type with an associative choice."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "Nothing <!> Just 7\n-- Just 7\n\n[1,2] <!> [3]\n-- [1,2,3]" "import Data.Functor.Alt"
          , detail = "Choice on `f a` behaves like a semigroup and is preserved by fmap. With a compatible Alternative instance, `<!>` agrees with `<|>`."
          })
      )
    , ( classEntry Plus
          [ note [ConT ''Maybe] "Nothing is the identity for choice."
          , note [ListT] "The empty list is the identity."
          , note [ConT ''IntMap] "An empty map contributes no keys."
          , note [ConT ''Seq] "The identity is the empty sequence."
          ] (\canonical -> Documentation
          { operations = ["zero"]
          , description = "Add an empty alternative that leaves either side of a choice unchanged."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "zero <!> Just 7\n-- Just 7\n\n[1,2] <!> zero\n-- [1,2]" "import Data.Functor.Plus"
          , detail = "At each result type, `zero` and `<!>` give a monoid. Plus requires no way to inject a value with pure."
          })
      )
    , ( classEntry Bind
          [ note [ConT ''Maybe] "A missing value propagates as Nothing."
          , note [ListT] "This instance combines every possible result in list order."
          , note [ConT ''IntMap] "This instance combines values only at matching keys."
          , note [ConT ''NonEmpty] "The result always has at least 1 element."
          , note [ConT ''IO] "This instance performs actions in sequence."
          ] (\canonical -> Documentation
          { operations = [">>-"]
          , description = "Choose the next computation from a previous result, without requiring pure."
          , definition = ""
          , alternative = "You can define `join :: m (m a) -> m a` instead."
          , laws = canonical
          , instances = []
          , example = Example "[1,2] >>- (\\x -> [x, -x])\n-- [1,-1,2,-2]" "import Data.Functor.Bind"
          , detail = "Like multiplication of a semigroup, join is associative. Here the operation combines 2 layers of the same functor by composition."
          })
      )
    , ( classEntry Monad
          [ note [ConT ''Maybe] "A missing value propagates as Nothing."
          , note [ListT] "This instance combines every possible result in list order."
          , note [ConT ''Either `AppT` var 'a'] "This instance stops at the first Left."
          , note [ConT ''IO] "This instance performs actions in sequence."
          , note [ArrowT `AppT` var 'a'] "This instance passes the same environment to both computations."
          ] (\canonical -> Documentation
          { operations = [">>="]
          , description = "Sequence computations where an earlier result determines what happens next."
          , definition = ""
          , alternative = "The unit is `pure`, inherited from Applicative."
          , laws = canonical
          , instances = []
          , example = Example "Just 4 >>= \\x ->\n  if even x then Just (x `div` 2) else Nothing\n-- Just 2" ""
          , detail = "A do block with a variable binding desugars to bind. You can recover `join` as `(>>= id)`. The class declaration in base does not mention Bind."
          })
      )
    , ( classEntry Alternative
          [ note [ConT ''Maybe] "This instance keeps the first Just. If both sides fail, the result is Nothing."
          , note [ListT] "This instance concatenates both lists in order."
          , note [ConT ''IO] "This instance runs the second action if the first raises an IO exception."
          , note [ConT ''ReadP] "This instance combines possible parses."
          ] (\canonical -> Documentation
          { operations = ["empty", "<|>"]
          , description = "Choose between computations and represent failure with an empty alternative."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "empty <|> Just 8 <|> Just 9\n-- Just 8\n\n[1] <|> [2]\n-- [1,2]" "import Control.Applicative"
          , detail = "Compatible Alt and Plus operations match `<|>` and `empty`. The superclass in base is Applicative. Choice need not be left-biased."
          })
      )
    , ( classEntryWith [WrapContext] [('mzero,VarE 'empty),('mplus,VarE '(<|>))] MonadPlus
          [ note [ConT ''Maybe] "This instance keeps the first Just. If both sides fail, the result is Nothing."
          , note [ListT] "This instance concatenates both lists in order."
          , note [ConT ''ReadP] "This instance backtracks across possible parses."
          ] (\canonical -> Documentation
          { operations = ["mzero", "mplus"]
          , description = "Use failure and associative choice together with dependent sequencing."
          , definition = ""
          , alternative = "No methods are required. Both have defaults."
          , laws = canonical
          , instances = []
          , example = Example "[1..5] >>= \\n ->\n  if even n then pure n else mzero\n-- [2,4]" "import Control.Monad"
          , detail = "The zero equations are the expectations in Control.Monad. Observable effects such as IO can complicate right zero. Left catch and distribution are distinct stronger conventions."
          })
      )
    , ( classEntry MonadFail
          [ note [ConT ''Maybe] "This instance returns Nothing."
          , note [ListT] "This instance produces no results."
          , note [ConT ''IO] "This instance raises an IO error with the message."
          ] (\canonical -> Documentation
          { operations = ["fail"]
          , description = "Handle a failed pattern match in do notation inside the computation."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "fail \"no match\" :: Maybe Int\n-- Nothing" ""
          , detail = "A refutable pattern such as `Just x <- action` may need MonadFail. An ordinary variable pattern always matches."
          })
      )
    , ( classEntry MonadFix
          [ note [ConT ''Maybe] "This instance can tie a knot inside Just."
          , note [ConT ''IO] "This instance executes the action once and shares its result."
          , note [ConT ''Identity] "This instance reduces to an ordinary lazy fixed point."
          ] (\canonical -> Documentation
          { operations = ["mfix"]
          , description = "Feed the eventual result back into a computation through a lazy fixed point."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "fmap (take 4) (mfix (\\xs -> Just (1:xs)))\n-- Just [1,1,1,1]" "import Control.Monad.Fix"
          , detail = "Demanding the feedback value before producing any output can cause divergence. This class supports recursive do notation."
          })
      )
    , ( classEntryWith [TightCommas] [] MonadZip
          [ note [ListT] "This instance zips to the length of the shorter list."
          , note [ConT ''Maybe] "A missing value propagates as Nothing."
          , note [ConT ''NonEmpty] "This instance zips 2 nonempty lists."
          ] (\canonical -> Documentation
          { operations = ["mzip"]
          , description = "Combine matching positions from 2 monadic structures."
          , definition = ""
          , alternative = "You can define `mzipWith` instead."
          , laws = canonical
          , instances = []
          , example = Example "mzip [1,2,3] \"ab\"\n-- [(1,'a'),(2,'b')]" "import Control.Monad.Zip"
          , detail = "The operator `***` acts on each half of a pair. For lists, mzip pairs corresponding positions while applicative pairing produces every combination."
          })
      )
    , ( classEntry Semigroup
          [ note [ListT `AppT` var 'a'] "This instance appends 2 lists."
          , note [ConT ''NonEmpty `AppT` var 'a'] "This instance appends lists that must each have an element."
          , note [ConT ''Sum `AppT` var 'a'] "Sum Int adds the wrapped numbers."
          , note [ConT ''Ordering] "This instance keeps the first non-EQ result."
          ] (\canonical -> Documentation
          { operations = ["<>"]
          , description = "Combine 2 values of the same type. Grouping the operations does not affect the result."
          , definition = ""
          , alternative = "You can define `sconcat` instead."
          , laws = canonical
          , instances = []
          , example = Example "\"type\" <> \"class\"\n-- \"typeclass\"" ""
          , detail = "A semigroup can combine a nonempty collection of values. A nonempty list has an associative append but no empty list of the same type."
          })
      )
    , ( classEntry Monoid
          [ note [ListT `AppT` var 'a'] "This instance uses the empty list."
          , note [ConT ''Sum `AppT` var 'a'] "For Sum Int, the identity for addition is 0."
          , note [ConT ''Product `AppT` var 'a'] "For Product Int, the identity for multiplication is 1."
          , note [ConT ''Ordering] "EQ lets the next comparison decide."
          ] (\canonical -> Documentation
          { operations = ["mempty"]
          , description = "Equip an associative operation with an identity, allowing even an empty collection to fold."
          , definition = ""
          , alternative = "You can define `mconcat` instead. The default `mappend` is `(<>)`."
          , laws = canonical
          , instances = []
          , example = Example "mconcat [\"type\", mempty, \"class\"]\n-- \"typeclass\"" ""
          , detail = "The same underlying type can carry several monoids. Sum and Product select different operations and identities for numbers."
          })
      )
    , ( presentation Semigroupal (\canonical -> Documentation
          { operations = ["pair"]
          , description = "Pair the results of 2 existing computations. This presents Apply using products."
          , definition = "pair :: Apply f => f a -> f b -> f (a,b)\npair = liftF2 (,)"
          , alternative = "Equivalent interface: a Functor with `pair`."
          , laws =  canonical
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "This implementation combines every possible result in list order."
            , Instance "IntMap" "This implementation combines values only at matching keys."
            ]
          , example = Example "liftF2 (,) (Just 3) (Just True)\n-- Just (3,True)" "import Data.Functor.Apply"
          , detail = "Here `assoc ((a,b),c) = (a,(b,c))` and `(f *** g) (a,b) = (f a,g b)`. Recover application with `fmap (uncurry ($)) (pair fs xs)`."
          })
      )
    , ( presentation Monoidal (\canonical -> Documentation
          { operations = ["unit", "pair"]
          , description = "Add a unit to product pairing. This is the strong lax monoidal presentation of Applicative."
          , definition = "unit :: Applicative f => f ()\nunit = pure ()\n\npair :: Applicative f => f a -> f b -> f (a,b)\npair = liftA2 (,)"
          , alternative = "Equivalent interface: a Functor with `pair` and `unit`."
          , laws =  canonical
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "This implementation combines every possible result in list order."
            , Instance "IO" "This implementation performs actions in sequence."
            , Instance "Const m" "This implementation uses the underlying monoid for the unit and product."
            ]
          , example = Example "let unit = Just ()\nfmap (const 7) unit\n-- Just 7\n\nliftA2 (,) (Just 1) (Just 2)\n-- Just (1,2)" "import Control.Applicative"
          , detail = "Recover `pure a = fmap (const a) unit`. Here `assoc (a,(b,c)) = ((a,b),c)` and `(f *** g) (a,b) = (f a,g b)`. Recover application with `fmap (uncurry ($)) (pair fs xs)`."
          })
      )
    , ( presentation SumPairing (\canonical -> Documentation
          { operations = ["branch"]
          , description = "Tag each alternative with Left or Right before combining them. This is the sum presentation of Alt."
          , definition = "branch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)"
          , alternative = "Recover choice with `fmap (either id id) (branch x y)`."
          , laws =  canonical
          , instances =
            [ Instance "Maybe" "This implementation keeps the first Just. If both sides fail, the result is Nothing."
            , Instance "[]" "This implementation concatenates both lists in order."
            , Instance "IntMap" "This implementation takes a left-biased union of keys."
            ]
          , example = Example "(Left <$> [1]) <!> (Right <$> \"ab\")\n-- [Left 1,Right 'a',Right 'b']" "import Data.Functor.Alt"
          , detail = "The laws here use recovered choice. Equivalently, branch is natural in both arguments and associative up to reassociating nested Either values."
          })
      )
    , ( presentation SumUnit (\canonical -> Documentation
          { operations = ["none", "branch"]
          , description = "Use Void as the unit of Either. This adds an impossible alternative to sum pairing."
          , definition = "none :: Plus f => f Void\nnone = zero\n\nbranch :: Alt f => f a -> f b -> f (Either a b)\nbranch x y = (Left <$> x) <!> (Right <$> y)"
          , alternative = "Recover `zero = fmap absurd none`."
          , laws =  canonical
          , instances =
            [ Instance "Maybe" "Nothing is the identity for choice."
            , Instance "[]" "The empty list is the identity."
            , Instance "IntMap" "An empty map contributes no keys."
            ]
          , example = Example "let none = zero :: Maybe Void\nfmap absurd none <!> Just 5\n-- Just 5" "import Data.Functor.Plus\nimport Data.Void"
          , detail = "Void has no defined inhabitants. The function `absurd :: Void -> a` changes the result type of the empty branch. This construction assumes natural choice and zero."
          })
      )
    , ( presentation Join (\canonical -> Documentation
          { operations = ["join"]
          , description = "Collapse 2 nested layers into 1. This is semigroup multiplication under functor composition."
          , definition = "join :: Bind m => m (m a) -> m a\njoin x = x >>- id"
          , alternative = "Recover `m >>- k = join (fmap k m)`."
          , laws = canonical
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "This implementation combines every possible result in list order."
            , Instance "IntMap" "This implementation combines values only at matching keys."
            ]
          , example = Example "join [[1,2], [3]]\n-- [1,2,3]" "import Data.Functor.Bind"
          , detail = "Use the Apply operation induced by bind. This form and product pairing describe different operations. Join removes a layer while pair combines results."
          })
      )
    , ( presentation UnitAndJoin (\canonical -> Documentation
          { operations = ["pure", "join"]
          , description = "Monad is a monoid under endofunctor composition. The unit injects a value and join flattens nesting."
          , definition = "unitM :: Monad m => a -> m a\nunitM = pure\n\njoin :: Monad m => m (m a) -> m a\njoin x = x >>= id"
          , alternative = "Recover `m >>= k = join (fmap k m)`."
          , laws = canonical
          , instances =
            [ Instance "Maybe" "A missing value propagates as Nothing."
            , Instance "[]" "This implementation combines every possible result in list order."
            , Instance "Either e" "This implementation stops at the first Left."
            , Instance "IO" "This implementation performs actions in sequence."
            ]
          , example = Example "join (Just (Just 4))\n-- Just 4" "import Control.Monad (join)"
          , detail = "The unit transformation goes from the identity functor to m. Here unitM names the inherited pure operation. The signature of join is its derived Monad version."
          })
      )
    , ( classEntry Foldable
          [ note [ListT] "This instance combines elements from left to right."
          , note [ConT ''Maybe] "This instance contributes at most 1 value."
          , note [TupleT 2 `AppT` var 'a'] "This instance visits only the second position."
          , note [ConT ''NonEmpty] "This instance visits at least 1 element."
          ] (\canonical -> Documentation
          { operations = ["foldMap"]
          , description = "Summarize a structure by combining its elements in a consistent order."
          , definition = ""
          , alternative = "You can define `foldr` instead."
          , laws = canonical
          , instances = []
          , example = Example "foldMap show [1,2,3]\n-- \"123\"" ""
          , detail = "Empty structures contribute mempty. Endo wraps an endomorphism, and Dual reverses the order of the monoid operation."
          })
      )
    , ( classEntry Foldable1
          [ note [ConT ''NonEmpty] "The result always has at least 1 element."
          , note [ConT ''Identity] "This instance contains exactly 1 value."
          , note [TupleT 2 `AppT` var 'a'] "This instance visits only the second position."
          ] (\canonical -> Documentation
          { operations = ["foldMap1"]
          , description = "Fold a nonempty structure using a Semigroup. There is no empty case to handle."
          , definition = ""
          , alternative = "You can define `foldrMap1` instead."
          , laws = canonical
          , instances = []
          , example = Example "foldMap1 show (1 :| [2,3])\n-- \"123\"" "import Data.Foldable1\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "Foldable1 is in base since 4.18. Its extra guarantee on the structure allows a weaker constraint on the accumulator."
          })
      )
    , ( classEntryWith [WrapContext,WrapMethods] [] Traversable
          [ note [ListT] "This instance visits elements from left to right."
          , note [ConT ''Maybe] "Nothing requires no effects."
          , note [TupleT 2 `AppT` var 'a'] "This instance visits only the second position."
          , note [ConT ''Either `AppT` var 'a'] "This instance traverses the Right branch."
          ] (\canonical -> Documentation
          { operations = ["traverse"]
          , description = "Run an effect at each position and rebuild the original shape inside the effect."
          , definition = ""
          , alternative = "You can define `sequenceA` instead."
          , laws = canonical
          , instances = []
          , example = Example "traverse (\\x -> if x > 0 then Just x else Nothing) [1,2]\n-- Just [1,2]" ""
          , detail = "The Applicative constraint belongs to the effect f. The container t needs Functor and Foldable instances."
          })
      )
    , ( classEntryWith [WrapContext,WrapMethods] [] Traversable1
          [ note [ConT ''NonEmpty] "The result always has at least 1 element."
          , note [ConT ''Identity] "This instance contains exactly 1 value."
          , note [TupleT 2 `AppT` var 'a'] "This instance visits only the second position."
          ] (\canonical -> Documentation
          { operations = ["traverse1"]
          , description = "Traverse at least 1 element, so the effect only needs Apply."
          , definition = ""
          , alternative = "You can define `sequence1` instead."
          , laws = canonical
          , instances = []
          , example = Example "traverse1 Just (1 :| [2,3])\n-- Just (1 :| [2,3])" "import Data.Semigroup.Traversable\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "A traversal of an empty structure would have to manufacture an effect. Nonemptiness means the first element can supply it."
          })
      )
    , ( classEntryWith [WrapContext] [] Bifunctor
          [ note [ConT ''Either] "This instance acts on the branch that is present."
          , note [TupleT 2] "This instance uses both positions of a pair."
          ] (\canonical -> Documentation
          { operations = ["bimap"]
          , description = "Map covariantly over both parameters of a binary type constructor."
          , definition = ""
          , alternative = "Alternatively, define both `first` and `second`."
          , laws = canonical
          , instances = []
          , example = Example "bimap length (+1) (\"hi\", 3)\n-- (2,4)" "import Data.Bifunctor"
          , detail = "Since base 4.18, fixing any first argument must give a Functor. Orion shows this quantified requirement with 1 edge."
          })
      )
    , ( classEntryWith [WrapMethods] [] Bifoldable
          [ note [ConT ''Either] "This instance acts on the branch that is present."
          , note [TupleT 2] "This instance uses both positions of a pair."
          ] (\canonical -> Documentation
          { operations = ["bifoldMap"]
          , description = "Map both parameter positions to a common monoid and combine the contributions."
          , definition = ""
          , alternative = "You can define `bifoldr` instead."
          , laws = canonical
          , instances = []
          , example = Example "bifoldMap show id (3,\" apples\")\n-- \"3 apples\"" "import Data.Bifoldable"
          , detail = ""
          })
      )
    , ( classEntryWith [WrapContext,WrapMethods] [] Bitraversable
          [ note [ConT ''Either] "This instance acts on the branch that is present."
          , note [TupleT 2] "This instance uses both positions of a pair."
          ] (\canonical -> Documentation
          { operations = ["bitraverse"]
          , description = "Traverse both parameters using the same applicative effect."
          , definition = ""
          , alternative = "`bisequenceA` is a derived helper."
          , laws = canonical
          , instances = []
          , example = Example "bitraverse Just Just (1,True)\n-- Just (1,True)" "import Data.Bitraversable"
          , detail = ""
          })
      )
    , ( classEntry Extend
          [ note [ListT] "Each position sees the suffix starting there."
          , note [ConT ''Maybe] "There is no observation position in Nothing."
          , note [ConT ''Identity] "This instance contains exactly 1 value."
          , note [ConT ''NonEmpty] "The result always has at least 1 element."
          ] (\canonical -> Documentation
          { operations = ["extended"]
          , description = "Compute a new result at each position by inspecting its surrounding context."
          , definition = ""
          , alternative = "You can define `duplicated` instead."
          , laws = canonical
          , instances = []
          , example = Example "extended length [1,2,3]\n-- [3,2,1]" "import Data.Functor.Extend"
          , detail = "The dual of Bind. A possibly empty list has no total way to extract its first element, but it can still expose all suffixes."
          })
      )
    , ( classEntry Comonad
          [ note [ConT ''NonEmpty] "This instance observes the head and extends over nonempty suffixes."
          , note [ConT ''Identity] "This instance contains exactly 1 value."
          , note [TupleT 2 `AppT` var 'a'] "This instance observes a value paired with a fixed environment."
          ] (\canonical -> Documentation
          { operations = ["extract", "extend"]
          , description = "Observe a focused value and extend a context-dependent calculation to every focus."
          , definition = ""
          , alternative = "You can replace `extend` with `duplicate`."
          , laws = canonical
          , instances = []
          , example = Example "extract (1 :| [2,3])\n-- 1" "import Control.Comonad\nimport Data.List.NonEmpty (NonEmpty(..))"
          , detail = "Comonad is the categorical dual of Monad. Control.Comonad declares Functor as its superclass, with no Extend constraint."
          })
      )
    , ( classEntry Semigroupoid
          [ note [ArrowT] "This instance works on ordinary functions."
          , note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe can return Nothing."
          , note [ConT ''Kleisli `AppT` var 'a'] "Over lists they can return any number of results."
          , note [TupleT 2] "Composition retains the 2 outer endpoints."
          ] (\canonical -> Documentation
          { operations = ["o"]
          , description = "Compose arrows with matching endpoints. No identity arrow is required."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "o (+1) (*2) 3\n-- 7" "import Data.Semigroupoid"
          , detail = "A semigroupoid with 1 object behaves like a semigroup. A Kleisli arrow only needs Bind for composition."
          })
      )
    , ( classEntryWith [AlignMethods] [] Category
          [ note [ArrowT] "This instance works on ordinary functions."
          , note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe can return Nothing."
          , note [ConT ''Kleisli `AppT` var 'a'] "Over lists they can return any number of results."
          ] (\canonical -> Documentation
          { operations = ["id", "(.)"]
          , description = "Compose compatible arrows and provide an identity at every object."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "(C.id C.. (+1)) 4\n-- 5" "import qualified Control.Category as C"
          , detail = "The actual class is kind-polymorphic. The simpler signature here suppresses the kind annotation. No Semigroupoid instance is required by base."
          })
      )
    , ( classEntryWith [TightCommas] [] Arrow
          [ note [ArrowT] "This instance works on ordinary functions."
          , note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe can return Nothing."
          , note [ConT ''Kleisli `AppT` var 'a'] "Over lists they can return any number of results."
          ] (\canonical -> Documentation
          { operations = ["arr", "first"]
          , description = "Embed functions into a category and run an arrow on 1 component of a pair."
          , definition = ""
          , alternative = "You can replace `first` with `(***)`."
          , laws = canonical
          , instances = []
          , example = Example "first (+1) (3, \"ok\")\n-- (4,\"ok\")" "import Control.Arrow"
          , detail = "Use the standard reassociation of tuples, `assoc ((a,b),c) = (a,(b,c))`. Its inverse is unassoc."
          })
      )
    , ( classEntry ArrowChoice
          [ note [ArrowT] "This instance works on ordinary functions."
          , note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe can return Nothing."
          , note [ConT ''Kleisli `AppT` var 'a'] "Over lists they can return any number of results."
          ] (\canonical -> Documentation
          { operations = ["left"]
          , description = "Route a sum through different arrows according to its constructor."
          , definition = ""
          , alternative = "You can define `(+++)` instead."
          , laws = canonical
          , instances = []
          , example = Example "((+1) ||| length) (Right \"hi\")\n-- 2" "import Control.Arrow"
          , detail = "Here assocSum converts Either (Either a b) c into Either a (Either b c) without changing the selected case."
          })
      )
    , ( classEntry ArrowApply
          [ note [ArrowT] "This instance works on ordinary functions."
          , note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe can return Nothing."
          , note [ConT ''Kleisli `AppT` var 'a'] "Over lists they can return any number of results."
          ] (\canonical -> Documentation
          { operations = ["app"]
          , description = "Accept an arrow as part of the input and apply it dynamically."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "app ((*2), 6)\n-- 12" "import Control.Arrow"
          , detail = "ArrowApply supports dynamic selection. The ArrowMonad wrapper uses this power to implement bind."
          })
      )
    , ( classEntryWith [TightCommas] [] ArrowLoop
          [ note [ArrowT] "This instance ties a lazy recursive knot."
          , note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe use the MonadFix instance of Maybe."
          ] (\canonical -> Documentation
          { operations = ["loop"]
          , description = "Feed part of an output back as input using a lazy feedback loop."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "loop (\\(x,y) -> (y + 1, x * 2)) 3\n-- 7" "import Control.Arrow"
          , detail = "Use the standard reassociation of tuples, `assoc ((a,b),c) = (a,(b,c))`. Its inverse is unassoc."
          })
      )
    , ( classEntry ArrowZero
          [ note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe use Nothing for failure and keep the first Just."
          , note [ConT ''Kleisli `AppT` var 'a'] "Over lists, failure gives no results and choice concatenates both lists."
          ] (\canonical -> Documentation
          { operations = ["zeroArrow"]
          , description = "Represent an arrow that produces no successful result."
          , definition = ""
          , alternative = "No standalone equations are specified in Control.Arrow."
          , laws = canonical
          , instances = []
          , example = Example "runKleisli zeroArrow 3 :: Maybe Int\n-- Nothing" "import Control.Arrow"
          , detail = ""
          })
      )
    , ( classEntry ArrowPlus
          [ note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe use Nothing for failure and keep the first Just."
          , note [ConT ''Kleisli `AppT` var 'a'] "Over lists, failure gives no results and choice concatenates both lists."
          ] (\canonical -> Documentation
          { operations = ["<+>"]
          , description = "Combine arrows with the same input and output types using associative choice."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "let f = Kleisli (\\x -> [x])\nrunKleisli (f <+> f) 4\n-- [4,4]" "import Control.Arrow"
          , detail = ""
          })
      )
    , ( classEntry Contravariant
          [ note [ConT ''Predicate] "This instance consumes a value to produce a Boolean."
          , note [ConT ''Contra.Comparison] "This instance compares 2 inputs."
          , note [ConT ''Contra.Equivalence] "This instance checks whether 2 inputs are equivalent."
          , note [ConT ''Op `AppT` var 'a'] "This instance pre-composes a function whose result type is fixed."
          ] (\canonical -> Documentation
          { operations = ["contramap"]
          , description = "Adapt a consumer by transforming values before it receives them."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "let p = contramap length (Predicate even)\ngetPredicate p \"hi\"\n-- True" "import Data.Functor.Contravariant"
          , detail = ""
          })
      )
    , ( classEntryWith [TightCommas] [] Divise
          [ note [ConT ''Predicate] "This instance consumes a value to produce a Boolean."
          , note [ConT ''Contra.Comparison] "This instance compares 2 inputs."
          , note [ConT ''Contra.Equivalence] "This instance checks whether 2 inputs are equivalent."
          ] (\canonical -> Documentation
          { operations = ["divise"]
          , description = "Split 1 input and feed both pieces to consumers. This is the contravariant counterpart of Apply."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "let p = divise id (Predicate even) (Predicate odd)\ngetPredicate p (2,3)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divise"
          , detail = "In the law, `both = divise (\\x -> (x,x))` sends the same value to both consumers."
          })
      )
    , ( classEntryWith [TightCommas] [] Divisible
          [ note [ConT ''Predicate] "This instance consumes a value to produce a Boolean."
          , note [ConT ''Contra.Comparison] "This instance compares 2 inputs."
          , note [ConT ''Contra.Equivalence] "This instance checks whether 2 inputs are equivalent."
          ] (\canonical -> Documentation
          { operations = ["divide", "conquer"]
          , description = "Combine 2 consumers and provide a neutral consumer that ignores its input."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "let p = divide id (Predicate even) conquer\ngetPredicate p (4,False)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divisible"
          , detail = "In the laws, `both = divide (\\x -> (x,x))`. For predicates, both is conjunction and conquer always returns True."
          })
      )
    , ( classEntry Decide
          [ note [ConT ''Predicate] "This instance consumes a value to produce a Boolean."
          , note [ConT ''Contra.Comparison] "This instance compares 2 inputs."
          , note [ConT ''Contra.Equivalence] "This instance checks whether 2 inputs are equivalent."
          ] (\canonical -> Documentation
          { operations = ["decide"]
          , description = "Route each input to 1 of 2 consumers. This is the contravariant counterpart of Alt."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "let p = decide id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Right \"\")\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Decide"
          , detail = "Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right."
          })
      )
    , ( classEntry Conclude
          [ note [ConT ''Predicate] "This instance consumes a value to produce a Boolean."
          , note [ConT ''Contra.Comparison] "This instance compares 2 inputs."
          , note [ConT ''Contra.Equivalence] "This instance checks whether 2 inputs are equivalent."
          ] (\canonical -> Documentation
          { operations = ["conclude"]
          , description = "Give a consumer an impossible input as the identity for routing."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "let p = decide Left (Predicate odd) (conclude id)\ngetPredicate p 5\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Decide\nimport Data.Functor.Contravariant.Conclude"
          , detail = "Use `route = decide id` and `none = conclude id`. A value of Void cannot be supplied, so the other consumer handles every possible input."
          })
      )
    , ( classEntry Decidable
          [ note [ConT ''Predicate] "This instance consumes a value to produce a Boolean."
          , note [ConT ''Contra.Comparison] "This instance compares 2 inputs."
          , note [ConT ''Contra.Equivalence] "This instance checks whether 2 inputs are equivalent."
          ] (\canonical -> Documentation
          { operations = ["choose", "lose"]
          , description = "Extend product consumers with a choice of branches and an impossible branch."
          , definition = ""
          , alternative = ""
          , laws = canonical
          , instances = []
          , example = Example "let p = choose id (Predicate even) (Predicate (null :: String -> Bool))\ngetPredicate p (Left 4)\n-- True" "import Data.Functor.Contravariant\nimport Data.Functor.Contravariant.Divisible"
          , detail = "Use `route = choose id` and `none = lose id`. Here route combines consumers using the identity split on Either. assocSum moves the parentheses in Either (Either a b) c to the right."
          })
      )
    , ( classEntry Profunctor
          [ note [ArrowT] "This instance works on ordinary functions."
          , note [ConT ''Kleisli `AppT` var 'a'] "Kleisli arrows over Maybe can return Nothing."
          , note [ConT ''Kleisli `AppT` var 'a'] "Over lists they can return any number of results."
          ] (\canonical -> Documentation
          { operations = ["dimap"]
          , description = "Adapt the input contravariantly and the output covariantly."
          , definition = ""
          , alternative = "Alternatively, define both `lmap` and `rmap`."
          , laws = canonical
          , instances = []
          , example = Example "dimap length show (+1) \"cat\"\n-- \"4\"" "import Data.Profunctor"
          , detail = "For functions, `dimap f g h = g . h . f`. A Bifunctor maps both arguments in the same direction."
          })
      )
    , classEntry Strong [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["first'"]
        , description = "Carry an extra value through a product."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "first' (+1) (3,True)\n-- (4,True)" "import Data.Profunctor.Strong"
        , detail = "The untouched component can sit on either side of the input."
        })
    , classEntry Costrong [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["unfirst"]
        , description = "Feed the second output back as the second input."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "unfirst (\\(x,y) -> (y+1,x*2)) 3\n-- 7" "import Data.Profunctor.Strong"
        , detail = "Feedback can diverge if the output demands its own input."
        })
    , classEntry Choice [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["left'"]
        , description = "Act on 1 branch of a sum."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "left' (+1) (Right True) :: Either Int Bool\n-- Right True" "import Data.Profunctor.Choice"
        , detail = "The unselected alternative passes through unchanged."
        })
    , classEntry Cochoice [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["unleft"]
        , description = "Feed an alternative back until a result arrives."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "unleft (either (Left . (+1)) Left) 2\n-- 3" "import Data.Profunctor.Choice"
        , detail = "A function returning Right forever makes no progress."
        })
    , classEntry Closed [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["closed"]
        , description = "Lift through a shared function input."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "closed (+1) (*2) 3\n-- 7" "import Data.Profunctor.Closed"
        , detail = "Both sides receive the same environment."
        })
    , classEntry Traversing [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["traverse'"]
        , description = "Lift a process over the positions of a traversal."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "traverse' (+1) [1,2]\n-- [2,3]" "import Data.Profunctor.Traversing"
        , detail = "wander accepts a traversal that can change the outer type."
        })
    , classEntry Mapping [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["map'"]
        , description = "Lift a process through any functor."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "map' (+1) (Just 3)\n-- Just 4" "import Data.Profunctor.Mapping"
        , detail = "roam takes a mapping function. Unlike wander it need not sequence effects."
        })
    , classEntry ProductProfunctor [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["***!"]
        , description = "Run 2 processes side by side on paired inputs."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "((+1) ***! even) (3,2)\n-- (4,True)" "import Data.Profunctor.Product"
        , detail = "With a shared input, purePP and **** give the familiar applicative operations."
        })
    , classEntry SumProfunctor [note [ArrowT] "This instance works on ordinary functions."] (\canonical -> Documentation
        { operations = ["+++!"]
        , description = "Route each alternative to its own process."
        , definition = "", alternative = "", laws = canonical, instances = []
        , example = Example "((+1) +++! even) (Right 2) :: Either Int Bool\n-- Right True" "import Data.Profunctor.Product"
        , detail = "The tag on the result identifies the process that ran."
        })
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
        "Natural associative choice and a natural zero on both sides, specialized to Void."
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
        "2 parameters with different variance patterns."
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
        "Apply combines 2 different results. Alt combines alternatives of the same result type. For lists this is the difference between a Cartesian product and concatenation."
    , Comparison (Class Plus) (Class Alternative)
        "Plus only needs choice and an identity. Alternative also needs the product and unit supplied by Applicative. IntMap has Plus without Alternative."
    , Comparison (Class Functor) (Class Apply)
        "Functor changes the result of 1 computation. Apply can combine 2 computations even if neither contains a pure value to start with."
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
        "The monoidal unit is pure. The multiplication is join. Binding first maps a function returning another context and then joins the 2 layers."
    , Comparison (Class Alt) (Class Alternative)
        "Alt gives choice alone over a Functor. Alternative also has an empty choice and an Applicative superclass."
    , Comparison (Form Semigroupal) (Form Monoidal)
        "Both pair results. Monoidal adds an effect containing the unit value (), from which any pure value can be constructed."
    , Comparison (Class Apply) (Class Bind)
        "Apply combines independent inputs. Bind lets the second computation depend on the first result. Neither requires pure."
    , Comparison (Class Foldable) (Class Foldable1)
        "A possibly empty structure needs a Monoid for foldMap. With at least 1 element, foldMap1 can use a Semigroup."
    , Comparison (Class Traversable) (Class Traversable1)
        "Traversable1 guarantees at least 1 position. No pure is needed to rebuild an empty shape, so Apply suffices."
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
