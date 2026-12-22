{-# LANGUAGE OverloadedStrings #-}

-- | Additional unary functor interfaces, their constraints and examples.
-- Package names select pinned documentation. They are not runtime imports.
module Functorium.Functors (versions, entries, links) where

import Data.Text (Text)
import Functorium.Model

versions :: [(Package, Text)]
versions =
  [ (InvariantPackage, "0.6.5")
  , (FunctorCombinators, "0.4.1.4")
  , (SemialignPackage, "1.4")
  , (Keys, "3.12.5")
  , (Adjunctions, "4.4.4")
  , (WitherablePackage, "0.5")
  , (DistributivePackage, "0.6.3")
  , (IndexedTraversable, "0.1.4")
  ]

entries :: [(ConceptId, Concept)]
entries =
  [ ( Class Invariant
    , Typeclass InvariantPackage "Data.Functor.Invariant" Documentation
        { operations = ["invmap"]
        , description = "Change a parameter that can occur in both input and output positions."
        , definition = "class Invariant f where\n  invmap :: (a -> b) -> (b -> a) -> f a -> f b"
        , alternative = ""
        , laws =
          [ Law "Identity" "invmap id id = id"
          , Law "Composition" "invmap g g' . invmap f f' = invmap (g . f) (f' . g')"
          ]
        , instances =
          [ Instance "Maybe" "Only the forward map is needed."
          , Instance "Endo" "Convert the input back and the result forward."
          ]
        , example = Example "invmap (+1) (subtract 1) (Just 4)\n-- Just 5"
                            "import Data.Functor.Invariant"
        , detail = "A Functor or a Contravariant can supply one direction and ignore the other. The corresponding wrappers witness these constructions. Neither class declares Invariant as a superclass."
        }
    )
  , ( Class Inply
    , Typeclass FunctorCombinators "Data.Functor.Invariant.Inplicative" Documentation
        { operations = ["gathered"]
        , description = "Pair two invariant structures so that the result can also be split."
        , definition = "class Invariant f => Inply f where\n  gathered :: f a -> f b -> f (a, b)"
        , alternative = "Alternatively define `gather` with both a constructor and a splitter."
        , laws =
          [ Law "Pairing" "gathered = gather (,) id"
          , Law "Reshaping" "gather f g x y = invmap (uncurry f) g (gathered x y)"
          ]
        , instances =
          [ Instance "WrappedFunctor Maybe" "The covariant wrapper uses the forward construction."
          ]
        , example = Example "unwrapFunctor (gathered (WrapFunctor (Just 2)) (WrapFunctor (Just 'x')))\n-- Just (2,'x')"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Inplicative"
        , detail = "The producer builds a pair. A consumer reads its two fields. Each map travels in the direction required by that part of the structure."
        }
    )
  , ( Class Inplicative
    , Typeclass FunctorCombinators "Data.Functor.Invariant.Inplicative" Documentation
        { operations = ["knot"]
        , description = "Supply a constant without requiring another invariant structure."
        , definition = "class Inply f => Inplicative f where\n  knot :: a -> f a"
        , alternative = ""
        , laws =
          [ Law "Left unit" "invmap snd ((,) ()) (gathered (knot ()) x) = x"
          , Law "Right unit" "invmap fst (\\a -> (a, ())) (gathered x (knot ())) = x"
          ]
        , instances =
          [ Instance "WrappedFunctor Maybe" "The covariant wrapper uses the forward construction."
          ]
        , example = Example "unwrapFunctor (knot 7 :: WrappedFunctor Maybe Int)\n-- Just 7"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Inplicative"
        , detail = "The product unit is a constant at (). For a wrapped Applicative the constant is introduced by pure."
        }
    )
  , ( Class Inalt
    , Typeclass FunctorCombinators "Data.Functor.Invariant.Internative" Documentation
        { operations = ["swerved"]
        , description = "Choose between invariant branches with an explicit tag."
        , definition = "class Invariant f => Inalt f where\n  swerved :: f a -> f b -> f (Either a b)"
        , alternative = "Alternatively define `swerve` with two injections and a case split."
        , laws =
          [ Law "Tagged choice" "swerved = swerve Left Right id"
          , Law "Reshaping" "swerve l r split x y = invmap (either l r) split (swerved x y)"
          ]
        , instances =
          [ Instance "WrappedFunctor Maybe" "The covariant wrapper uses the forward construction."
          ]
        , example = Example "unwrapFunctor (swerved (WrapFunctor (Just 1)) (WrapFunctor (Just 'x')))\n-- Just (Left 1)"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative"
        , detail = "Either records the selected branch for an output and directs an input to its branch."
        }
    )
  , ( Class Inplus
    , Typeclass FunctorCombinators "Data.Functor.Invariant.Internative" Documentation
        { operations = ["reject"]
        , description = "Describe the empty choice by ruling out every possible input."
        , definition = "class Inalt f => Inplus f where\n  reject :: (a -> Void) -> f a"
        , alternative = ""
        , laws =
          [ Law "Left unit" "invmap (either absurd id) Right (swerved (reject id) x) = x"
          ]
        , instances =
          [ Instance "WrappedFunctor Maybe" "The covariant wrapper uses the forward construction."
          ]
        , example = Example "unwrapFunctor (reject id :: WrappedFunctor Maybe Void)\n-- Nothing"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative\nimport Data.Void (Void)"
        , detail = "An impossible input supplies the nullary sum. On the producing side the wrapped Plus instance returns zero."
        }
    )
  , ( Class Internative
    , Typeclass FunctorCombinators "Data.Functor.Invariant.Internative" Documentation
        { operations = ["knot", "swerved"]
        , description = "Require invariant products and choices together with their units."
        , definition = "class (Inplus f, Inplicative f) => Internative f"
        , alternative = "Use the methods inherited from Inplus and Inplicative."
        , laws =
          [ Law "Inherited choice" "swerved = swerve Left Right id"
          , Law "Inherited product" "gathered = gather (,) id"
          ]
        , instances =
          [ Instance "WrappedFunctor Maybe" "The covariant wrapper uses the forward construction."
          ]
        , example = Example "unwrapFunctor (swerved (knot 1) (knot 'x') :: WrappedFunctor Maybe (Either Int Char))\n-- Just (Left 1)"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative\nimport Data.Functor.Invariant.Inplicative"
        , detail = "Both paths lead to Invariant. This class introduces no method or separate distributivity requirement."
        }
    )
  , ( Class Unzip
    , Typeclass SemialignPackage "Data.Zip" Documentation
        { operations = ["unzip"]
        , description = "Project the two components of each pair without changing the outer shape."
        , definition = "class Functor f => Unzip f where\n  unzip :: f (a, b) -> (f a, f b)"
        , alternative = "Alternatively define `unzipWith`. The helper `unzipDefault` uses two projections."
        , laws =
          [ Law "Projections" "unzip p = (fmap fst p, fmap snd p)"
          ]
        , instances =
          [ Instance "[]" "Project every element in list order."
          , Instance "Maybe" "Both projections have the same presence."
          ]
        , example = Example "Z.unzip [(1,'a'),(2,'b')]\n-- ([1,2],\"ab\")"
                            "import qualified Data.Zip as Z"
        , detail = "This operation makes sense for any functor. A specialised implementation can share the traversal."
        }
    )
  , ( Class Zip
    , Typeclass SemialignPackage "Data.Zip" Documentation
        { operations = ["zip"]
        , description = "Combine matching positions, keeping only their intersection."
        , definition = "class Semialign f => Zip f where\n  zip :: f a -> f b -> f (a, b)"
        , alternative = "Alternatively define `zipWith`."
        , laws =
          [ Law "Idempotence" "zip xs xs = fmap (\\x -> (x,x)) xs"
          , Law "Symmetry" "zip xs ys = fmap swap (zip ys xs)"
          ]
        , instances =
          [ Instance "[]" "Stop at the shorter list."
          , Instance "Maybe" "Require both values."
          ]
        , example = Example "Z.zip [1,2,3] \"xy\"\n-- [(1,'x'),(2,'y')]"
                            "import qualified Data.Zip as Z"
        , detail = "Data.Zip belongs to semialign. Zipping after unzipping preserves the original pairs. Unzipping after zipping can lose unmatched positions."
        }
    )
  , ( Class Repeat
    , Typeclass SemialignPackage "Data.Zip" Documentation
        { operations = ["repeat"]
        , description = "Fill every available position with the same value."
        , definition = "class Zip f => Repeat f where\n  repeat :: a -> f a"
        , alternative = ""
        , laws =
          [ Law "Left unit" "zip (repeat a) ys = fmap ((,) a) ys"
          , Law "Right unit" "zip xs (repeat b) = fmap (\\x -> (x,b)) xs"
          ]
        , instances =
          [ Instance "[]" "The repeated list is infinite."
          , Instance "Maybe" "The full shape is Just."
          ]
        , example = Example "take 3 (Z.repeat True)\n-- [True,True,True]"
                            "import qualified Data.Zip as Z"
        , detail = "The full shape acts as a unit for intersection. A finite map over an unbounded key set cannot generally construct it."
        }
    )
  , ( Class Semialign
    , Typeclass SemialignPackage "Data.Align" Documentation
        { operations = ["align"]
        , description = "Combine the union of positions, recording which inputs are present."
        , definition = "class Unzip f => Semialign f where\n  align :: f a -> f b -> f (These a b)"
        , alternative = "Alternatively define `alignWith`."
        , laws =
          [ Law "Idempotence" "align xs xs = fmap (\\a -> These a a) xs"
          , Law "Mapping" "alignWith f xs ys = fmap f (align xs ys)"
          ]
        , instances =
          [ Instance "[]" "Retain the tail of the longer list."
          , Instance "Maybe" "A single input suffices for a result."
          ]
        , example = Example "align [1,2] \"x\"\n-- [These 1 'x',This 2]"
                            "import Data.Align\nimport Data.These (These(..))"
        , detail = "This and That mark positions unique to each input. These contains both values. In semialign 1.4 the declared parent is Unzip."
        }
    )
  , ( Class Align
    , Typeclass SemialignPackage "Data.Align" Documentation
        { operations = ["nil"]
        , description = "Supply the empty shape for alignment."
        , definition = "class Semialign f => Align f where\n  nil :: f a"
        , alternative = ""
        , laws =
          [ Law "Left unit" "align nil ys = fmap That ys"
          , Law "Right unit" "align xs nil = fmap This xs"
          ]
        , instances =
          [ Instance "[]" "Use the empty list."
          , Instance "Maybe" "Use Nothing."
          ]
        , example = Example "align (nil :: [Int]) \"ab\"\n-- [That 'a',That 'b']"
                            "import Data.Align\nimport Data.These (These(..))"
        , detail = "A nonempty shape can support alignment without supporting nil."
        }
    )
  , ( Class Unalign
    , Typeclass SemialignPackage "Data.Align" Documentation
        { operations = ["unalign"]
        , description = "Recover the two contributions from tagged positions."
        , definition = "class Semialign f => Unalign f where\n  unalign :: f (These a b) -> (f a, f b)"
        , alternative = "Alternatively define `unalignWith`."
        , laws =
          [ Law "Recovery" "unalign (align xs ys) = (xs,ys)"
          ]
        , instances =
          [ Instance "Maybe" "Split This, That or These when present."
          , Instance "[]" "Collect the contributions on each side in order."
          ]
        , example = Example "unalign [This 1, These 2 'a']\n-- ([1,2],\"a\")"
                            "import Data.Align\nimport Data.These (These(..))"
        , detail = "The reverse composite can change an arbitrary list of tags. For example, two separate one-sided entries may realign to one shared position."
        }
    )
  , ( Class Crosswalk
    , Typeclass SemialignPackage "Data.Crosswalk" Documentation
        { operations = ["crosswalk"]
        , description = "Collect an aligned effect across a foldable shape, allowing gaps."
        , definition = "class (Functor t, Foldable t) => Crosswalk t where\n  crosswalk :: Align f => (a -> f b) -> t a -> f (t b)"
        , alternative = "Alternatively define `sequenceL`."
        , laws =
          [ Law "Sequencing" "sequenceL = crosswalk id"
          , Law "Mapping" "crosswalk f = sequenceL . fmap f"
          ]
        , instances =
          [ Instance "[]" "Collect available contributions in order."
          , Instance "Maybe" "An absent input contributes nil."
          ]
        , example = Example "crosswalk id [[1,2],[3]]\n-- [[1,3],[2]]"
                            "import Data.Crosswalk"
        , detail = "With lists this transposes uneven rows. Align supplies a way to combine effects even when positions are missing."
        }
    )
  , ( Class Keyed
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["mapWithKey"]
        , description = "Give a mapping function both the key and the value at each position."
        , definition = "class Functor f => Keyed f where\n  mapWithKey :: (Key f -> a -> b) -> f a -> f b"
        , alternative = ""
        , laws =
          [ Law "Forget the key" "mapWithKey (const f) = fmap f"
          , Law "Identity" "mapWithKey (const id) = id"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "K.mapWithKey (,) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K"
        , detail = "Key is a type family. A map supplies the key chosen by its author. A list supplies an ordinal."
        }
    )
  , ( Class KeyZip
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["zip"]
        , description = "Combine two containers at matching positions."
        , definition = "class Functor f => Zip f where\n  zip :: f a -> f b -> f (a, b)"
        , alternative = "Alternatively define `zipWith`."
        , laws =
          [ Law "Pairing" "zip = zipWith (,)"
          , Law "Mapping" "zipWith f xs ys = fmap (uncurry f) (zip xs ys)"
          ]
        , instances =
          [ Instance "[]" "The length is the smaller input length."
          ]
        , example = Example "K.zip \"ab\" [10,20,30]\n-- [('a',10),('b',20)]"
                            "import qualified Data.Key as K"
        , detail = "Data.Key.Zip has Functor as its direct parent. The Zip in Data.Zip has a different class identity and requires Semialign."
        }
    )
  , ( Class ZipWithKey
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["zipWithKey"]
        , description = "Use the common key while combining matching values."
        , definition = "class (Keyed f, Zip f) => ZipWithKey f where\n  zipWithKey :: (Key f -> a -> b -> c) -> f a -> f b -> f c"
        , alternative = ""
        , laws =
          [ Law "Ignore keys" "zipWithKey (const f) = zipWith f"
          , Law "Keyed pairing" "zipWithKey (\\k a b -> (k,(a,b))) xs ys = keyed (zip xs ys)"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "K.zipWithKey (\\i x y -> i + x + y) [1,2] [3,4]\n-- [4,7]"
                            "import qualified Data.Key as K"
        , detail = "This class uses the Zip from Data.Key. An indexed zip can refer to the matching position as well as both payloads."
        }
    )
  , ( Class Lookup
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["lookup"]
        , description = "Look up a key and report absence explicitly."
        , definition = "class Lookup f where\n  lookup :: Key f -> f a -> Maybe a"
        , alternative = ""
        , laws =
          [ Law "Default for total indexing" "lookupDefault k xs = Just (index xs k)"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "K.lookup 3 \"ab\"\n-- Nothing"
                            "import qualified Data.Key as K"
        , detail = "Lookup does not require Functor. It describes a read operation even when a shape has no mapping interface."
        }
    )
  , ( Class Indexable
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["index"]
        , description = "Read an element at a key known to be present."
        , definition = "class Lookup f => Indexable f where\n  index :: f a -> Key f -> a"
        , alternative = ""
        , laws =
          [ Law "Present keys" "lookup k xs = Just a  ⇒  index xs k = a"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "K.index \"abc\" 1\n-- 'b'"
                            "import qualified Data.Key as K"
        , detail = "For lists an invalid index can fail. Use lookup if membership has not been established."
        }
    )
  , ( Class Adjustable
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["adjust"]
        , description = "Change an existing value at one key."
        , definition = "class Functor f => Adjustable f where\n  adjust :: (a -> a) -> Key f -> f a -> f a"
        , alternative = ""
        , laws =
          [ Law "Identity" "adjust id k = id"
          , Law "Replace" "replace k a = adjust (const a) k"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "K.adjust (*10) 1 [2,3,4]\n-- [2,30,4]"
                            "import qualified Data.Key as K"
        , detail = "Adjustment targets a single position. It does not insert a new element in the list instance."
        }
    )
  , ( Class FoldableWithKey
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["foldMapWithKey"]
        , description = "Fold a structure with access to its keys."
        , definition = "class Foldable t => FoldableWithKey t where\n  foldMapWithKey :: Monoid m => (Key t -> a -> m) -> t a -> m"
        , alternative = "Alternatively define `foldrWithKey`."
        , laws =
          [ Law "Forget keys" "foldMapWithKey (const f) = foldMap f"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "K.foldMapWithKey (\\i x -> [(i,x)]) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K"
        , detail = "The key need not be the offset in the traversal order. For a map it is the original map key."
        }
    )
  , ( Class FoldableWithKey1
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["foldMapWithKey1"]
        , description = "Fold a nonempty keyed structure using a semigroup."
        , definition = "class (Foldable1 t, FoldableWithKey t) => FoldableWithKey1 t where\n  foldMapWithKey1 :: Semigroup m => (Key t -> a -> m) -> t a -> m"
        , alternative = ""
        , laws =
          [ Law "Forget keys" "foldMapWithKey1 (const f) = foldMap1 f"
          ]
        , instances =
          [ Instance "NonEmpty" "There is always a first position, with key 0."
          ]
        , example = Example "K.foldMapWithKey1 (\\i x -> [(i,x)]) ('a' :| \"b\")\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K\nimport Data.List.NonEmpty (NonEmpty(..))"
        , detail = "The first element supplies an initial contribution. The fold never needs mempty."
        }
    )
  , ( Class TraversableWithKey
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["traverseWithKey"]
        , description = "Traverse a shape with effects that can inspect each key."
        , definition = "class (Keyed t, FoldableWithKey t, Traversable t) => TraversableWithKey t where\n  traverseWithKey :: Applicative f => (Key t -> a -> f b) -> t a -> f (t b)"
        , alternative = ""
        , laws =
          [ Law "Forget keys" "traverseWithKey (const f) = traverse f"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "K.traverseWithKey (\\i n -> Just (i+n)) [5,5]\n-- Just [5,6]"
                            "import qualified Data.Key as K"
        , detail = "Traversal combines the effects in order and rebuilds the original keyed shape."
        }
    )
  , ( Class TraversableWithKey1
    , Typeclass Keys "Data.Key" Documentation
        { operations = ["traverseWithKey1"]
        , description = "Traverse at least one keyed position with an Apply effect."
        , definition = "class (Traversable1 t, FoldableWithKey1 t, TraversableWithKey t) => TraversableWithKey1 t where\n  traverseWithKey1 :: Apply f => (Key t -> a -> f b) -> t a -> f (t b)"
        , alternative = ""
        , laws =
          [ Law "Forget keys" "traverseWithKey1 (const f) = traverse1 f"
          ]
        , instances =
          [ Instance "NonEmpty" "There is always a first position, with key 0."
          ]
        , example = Example "K.traverseWithKey1 (\\i n -> Just (n+i)) (5 :| [6])\n-- Just (5 :| [7])"
                            "import qualified Data.Key as K\nimport Data.List.NonEmpty (NonEmpty(..))"
        , detail = "The keyed and nonempty interfaces meet here. A traversal with no empty case can combine effects without pure."
        }
    )
  , ( Class FunctorWithIndex
    , Typeclass IndexedTraversable "Data.Functor.WithIndex" Documentation
        { operations = ["imap"]
        , description = "Map values with an index determined by the container."
        , definition = "class Functor f => FunctorWithIndex i f | f -> i where\n  imap :: (i -> a -> b) -> f a -> f b"
        , alternative = ""
        , laws =
          [ Law "Forget indices" "imap (const f) = fmap f"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "imap (,) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import Data.Functor.WithIndex"
        , detail = "The functional dependency fixes one index type per functor. This is a distinct interface from Keyed in Data.Key."
        }
    )
  , ( Class FoldableWithIndex
    , Typeclass IndexedTraversable "Data.Foldable.WithIndex" Documentation
        { operations = ["ifoldMap"]
        , description = "Combine contributions that depend on each element’s index."
        , definition = "class Foldable f => FoldableWithIndex i f | f -> i where\n  ifoldMap :: Monoid m => (i -> a -> m) -> f a -> m"
        , alternative = ""
        , laws =
          [ Law "Forget indices" "ifoldMap (const f) = foldMap f"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "ifoldMap (\\i x -> [(i,x)]) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import Data.Foldable.WithIndex"
        , detail = "Indexed folds expose the original position while accumulating a result."
        }
    )
  , ( Class TraversableWithIndex
    , Typeclass IndexedTraversable "Data.Traversable.WithIndex" Documentation
        { operations = ["itraverse"]
        , description = "Traverse an indexed shape and rebuild it inside an effect."
        , definition = "class (FunctorWithIndex i t, FoldableWithIndex i t, Traversable t) => TraversableWithIndex i t | t -> i where\n  itraverse :: Applicative f => (i -> a -> f b) -> t a -> f (t b)"
        , alternative = ""
        , laws =
          [ Law "Forget indices" "itraverse (const f) = traverse f"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "itraverse (\\i a -> Just (i+a)) [8,8]\n-- Just [8,9]"
                            "import Data.Traversable.WithIndex"
        , detail = "Combining this traversal with filtering can change the shape of the result."
        }
    )
  , ( Class SemialignWithIndex
    , Typeclass SemialignPackage "Data.Semialign.Indexed" Documentation
        { operations = ["ialignWith"]
        , description = "Handle a union of shapes with access to the output position."
        , definition = "class (FunctorWithIndex i f, Semialign f) => SemialignWithIndex i f | f -> i where\n  ialignWith :: (i -> These a b -> c) -> f a -> f b -> f c"
        , alternative = ""
        , laws =
          [ Law "Index after aligning" "ialignWith f xs ys = imap f (align xs ys)"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "ialignWith (,) [1,2] \"x\"\n-- [(0,These 1 'x'),(1,This 2)]"
                            "import Data.Semialign.Indexed"
        , detail = "The callback sees an index and a tag that distinguishes a left, right or shared contribution."
        }
    )
  , ( Class ZipWithIndex
    , Typeclass SemialignPackage "Data.Semialign.Indexed" Documentation
        { operations = ["izipWith"]
        , description = "Use an index to combine values in the overlap of two structures."
        , definition = "class (SemialignWithIndex i f, Zip f) => ZipWithIndex i f | f -> i where\n  izipWith :: (i -> a -> b -> c) -> f a -> f b -> f c"
        , alternative = ""
        , laws =
          [ Law "Forget indices" "izipWith (const f) = zipWith f"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "izipWith (\\i x y -> i+x+y) [1,2] [3,4]\n-- [4,7]"
                            "import Data.Semialign.Indexed"
        , detail = "The indexed analogue of Data.Zip.zipWith uses only positions shared by the two inputs."
        }
    )
  , ( Class RepeatWithIndex
    , Typeclass SemialignPackage "Data.Semialign.Indexed" Documentation
        { operations = ["irepeat"]
        , description = "Construct a full shape by computing a value at each index."
        , definition = "class (ZipWithIndex i f, Repeat f) => RepeatWithIndex i f | f -> i where\n  irepeat :: (i -> a) -> f a"
        , alternative = ""
        , laws =
          [ Law "Constant" "irepeat (const a) = repeat a"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "take 4 (irepeat (\\i -> i*i))\n-- [0,1,4,9]"
                            "import Data.Semialign.Indexed"
        , detail = "For lists the function is evaluated at successive nonnegative integers. Consume a finite prefix."
        }
    )
  , ( Class Filterable
    , Typeclass WitherablePackage "Witherable" Documentation
        { operations = ["mapMaybe"]
        , description = "Transform elements while allowing individual results to be discarded."
        , definition = "class Functor f => Filterable f where\n  mapMaybe :: (a -> Maybe b) -> f a -> f b"
        , alternative = "Alternatively define `catMaybes`."
        , laws =
          [ Law "Identity" "mapMaybe Just = id"
          , Law "Composition" "mapMaybe g . mapMaybe f = mapMaybe (\\x -> f x >>= g)"
          ]
        , instances =
          [ Instance "[]" "Keep the successful results in order."
          , Instance "Maybe" "A successful input can still be dropped."
          ]
        , example = Example "mapMaybe (\\n -> if even n then Just n else Nothing) [1..4]\n-- [2,4]"
                            "import Witherable"
        , detail = "Mapping alone preserves shape. A Filterable instance interprets Nothing as a missing output."
        }
    )
  , ( Class Witherable
    , Typeclass WitherablePackage "Witherable" Documentation
        { operations = ["wither"]
        , description = "Traverse with effects that also decide which results survive."
        , definition = "class (Traversable t, Filterable t) => Witherable t where\n  wither :: Applicative f => (a -> f (Maybe b)) -> t a -> f (t b)"
        , alternative = ""
        , laws =
          [ Law "Traversal" "wither f = fmap catMaybes . traverse f"
          , Law "Identity" "wither (pure . Just) = pure"
          ]
        , instances =
          [ Instance "[]" "Combine effects in list order and compact the results."
          ]
        , example = Example "wither (\\n -> Just (if odd n then Just n else Nothing)) [1..4]\n-- Just [1,3]"
                            "import Witherable"
        , detail = "The outer effect governs the traversal as a whole. The inner Maybe governs the fate of one element."
        }
    )
  , ( Class FilterableWithIndex
    , Typeclass WitherablePackage "Witherable" Documentation
        { operations = ["imapMaybe"]
        , description = "Let an element’s original index influence whether it survives."
        , definition = "class (FunctorWithIndex i t, Filterable t) => FilterableWithIndex i t | t -> i where\n  imapMaybe :: (i -> a -> Maybe b) -> t a -> t b"
        , alternative = ""
        , laws =
          [ Law "Forget indices" "imapMaybe (const f) = mapMaybe f"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "imapMaybe (\\i x -> if even i then Just x else Nothing) \"abcd\"\n-- \"ac\""
                            "import Witherable"
        , detail = "Indices come from the input. Removing a list element can renumber later elements in the result."
        }
    )
  , ( Class WitherableWithIndex
    , Typeclass WitherablePackage "Witherable" Documentation
        { operations = ["iwither"]
        , description = "Filter an indexed traversal inside an applicative effect."
        , definition = "class (TraversableWithIndex i t, FilterableWithIndex i t, Witherable t) => WitherableWithIndex i t | t -> i where\n  iwither :: Applicative f => (i -> a -> f (Maybe b)) -> t a -> f (t b)"
        , alternative = ""
        , laws =
          [ Law "Traversal" "iwither f = fmap catMaybes . itraverse f"
          ]
        , instances =
          [ Instance "[]" "Keys are zero-based Int positions."
          ]
        , example = Example "iwither (\\i c -> Just (if i == 1 then Nothing else Just c)) \"abc\"\n-- Just \"ac\""
                            "import Witherable"
        , detail = "The indexed traversal supplies positions. The filter can remove a value after the effect has run."
        }
    )
  , ( Class Distributive
    , Typeclass DistributivePackage "Data.Distributive" Documentation
        { operations = ["distribute"]
        , description = "Move a functor of fixed-shape structures inside that shape."
        , definition = "class Functor g => Distributive g where\n  distribute :: Functor f => f (g a) -> g (f a)"
        , alternative = "Alternatively define `collect`."
        , laws =
          [ Law "Identity" "distribute . Identity = fmap Identity"
          , Law "Collection" "collect f = distribute . fmap f"
          ]
        , instances =
          [ Instance "(->) r" "Evaluate every function in the same environment."
          , Instance "Identity" "Move the one available slot outside."
          ]
        , example = Example "distribute [(+1), (*2)] 3\n-- [4,6]"
                            "import Data.Distributive"
        , detail = "The moving context only needs Functor. Each position in the output can request the same position from every input."
        }
    )
  , ( Class Representable
    , Typeclass Adjunctions "Data.Functor.Rep" Documentation
        { operations = ["tabulate", "index"]
        , description = "Describe a functor as a table indexed by a fixed type."
        , definition = "class Distributive f => Representable f where\n  type Rep f\n  tabulate :: (Rep f -> a) -> f a\n  index :: f a -> Rep f -> a"
        , alternative = ""
        , laws =
          [ Law "Tabulation" "tabulate . index = id"
          , Law "Indexing" "index . tabulate = id"
          ]
        , instances =
          [ Instance "(->) r" "The representation is r."
          , Instance "Identity" "There is one position, indexed by ()."
          ]
        , example = Example "index (tabulate (+1) :: Int -> Int) 4\n-- 5"
                            "import Data.Functor.Rep"
        , detail = "The index selects an output. A representable functor can distribute by asking every table for the same key."
        }
    )
  , ( Class Adjunction
    , Typeclass Adjunctions "Data.Functor.Adjunction" Documentation
        { operations = ["unit", "counit"]
        , description = "Move a left adjoint from the input of a function to its right adjoint in the output."
        , definition = "class (Functor f, Representable u) => Adjunction f u | f -> u, u -> f where\n  unit :: a -> u (f a)\n  counit :: f (u a) -> a"
        , alternative = "Alternatively define `leftAdjunct` and `rightAdjunct`."
        , laws =
          [ Law "Left triangle" "counit . fmap unit = id"
          , Law "Right triangle" "fmap counit . unit = id"
          ]
        , instances =
          [ Instance "(,) e ⊣ (->) e" "Pairing with an environment is left adjoint to reading it."
          ]
        , example = Example "leftAdjunct (\\(r,x) -> r+x) 2 3\n-- 5"
                            "import Data.Functor.Adjunction"
        , detail = "The two constraints use different functors. The adjunction for products and functions gives currying with the arguments exchanged."
        }
    )
  , ( Class ContraRepresentable
    , Typeclass Adjunctions "Data.Functor.Contravariant.Rep" Documentation
        { operations = ["tabulate", "index"]
        , description = "Represent a consumer by a function from its input to a fixed result."
        , definition = "class Contravariant f => Representable f where\n  type Rep f\n  tabulate :: (a -> Rep f) -> f a\n  index :: f a -> a -> Rep f"
        , alternative = ""
        , laws =
          [ Law "Tabulation" "tabulate . index = id"
          , Law "Indexing" "index . tabulate = id"
          ]
        , instances =
          [ Instance "Predicate" "The representation is Bool."
          , Instance "Op r" "Each input produces a result of type r."
          ]
        , example = Example "index (tabulate even :: Predicate Int) 4\n-- True"
                            "import Data.Functor.Contravariant (Predicate(..))\nimport Data.Functor.Contravariant.Rep"
        , detail = "In Data.Functor.Contravariant.Rep the varying argument is the input to the represented function. In Data.Functor.Rep it is the output."
        }
    )
  , ( Class ContraAdjunction
    , Typeclass Adjunctions "Data.Functor.Contravariant.Adjunction" Documentation
        { operations = ["unit", "counit"]
        , description = "Exchange the arguments of a relation expressed by two contravariant functors."
        , definition = "class (Contravariant f, Representable g) => Adjunction f g | f -> g, g -> f where\n  unit :: a -> g (f a)\n  counit :: a -> f (g a)"
        , alternative = "Alternatively define `leftAdjunct` and `rightAdjunct`."
        , laws =
          [ Law "Round trip" "rightAdjunct . leftAdjunct = id"
          , Law "Reverse round trip" "leftAdjunct . rightAdjunct = id"
          ]
        , instances =
          [ Instance "Predicate ⊣ Predicate" "Transposition exchanges the arguments of a Boolean relation."
          ]
        , example = Example "getPredicate (leftAdjunct (\\b -> Predicate (\\a -> a < b)) 2) 3\n-- True"
                            "import Data.Functor.Contravariant (Predicate(..))\nimport Data.Functor.Contravariant.Adjunction"
        , detail = "Both arrows introduce nested consumers. Here Representable is the contravariant class."
        }
    )
  , ( Class ComonadApply
    , Typeclass ComonadPackage "Control.Comonad" Documentation
        { operations = ["<@>"]
        , description = "Apply contextual functions to contextual arguments while respecting extraction."
        , definition = "class Comonad w => ComonadApply w where\n  (<@>) :: w (a -> b) -> w a -> w b"
        , alternative = ""
        , laws =
          [ Law "Extraction" "extract (fs <@> xs) = extract fs (extract xs)"
          ]
        , instances =
          [ Instance "Identity" "Apply the single function to the single argument."
          ]
        , example = Example "Identity (+1) <@> Identity 3\n-- Identity 4"
                            "import Control.Comonad\nimport Data.Functor.Identity (Identity(..))"
        , detail = "The direct parent is Comonad. An optional application interface is useful even without a way to construct arbitrary contexts."
        }
    )
  , ( Class ComonadEnv
    , Typeclass ComonadPackage "Control.Comonad.Env.Class" Documentation
        { operations = ["ask"]
        , description = "Read a fixed environment accompanying the current value."
        , definition = "class Comonad w => ComonadEnv e w | w -> e where\n  ask :: w a -> e"
        , alternative = ""
        , laws =
          [ Law "Stable environment" "ask (fmap f w) = ask w"
          ]
        , instances =
          [ Instance "(,) e" "The first component is the environment."
          ]
        , example = Example "ask (\"en\", 7)\n-- \"en\""
                            "import Control.Comonad.Env.Class"
        , detail = "For a pair, extract reads the second component. Mapping over a value leaves the environment in place."
        }
    )
  , ( Class ComonadStore
    , Typeclass ComonadPackage "Control.Comonad.Store.Class" Documentation
        { operations = ["pos", "peek"]
        , description = "Inspect a value at a position while retaining the current focus."
        , definition = "class Comonad w => ComonadStore s w | w -> s where\n  pos :: w a -> s\n  peek :: s -> w a -> a"
        , alternative = ""
        , laws =
          [ Law "Current position" "peek (pos w) w = extract w"
          , Law "After moving" "pos (seek s w) = s"
          ]
        , instances =
          [ Instance "Store s" "A lookup function paired with the current position."
          ]
        , example = Example "let w = store (\\n -> n*n) 2\n(pos w, peek 3 w)\n-- (2,9)"
                            "import Control.Comonad.Store (store, peek, pos)"
        , detail = "A peek leaves the focus untouched. A seek returns a context focused on the new position."
        }
    )
  , ( Class ComonadTraced
    , Typeclass ComonadPackage "Control.Comonad.Traced.Class" Documentation
        { operations = ["trace"]
        , description = "Observe a context after a relative displacement."
        , definition = "class Comonad w => ComonadTraced m w | w -> m where\n  trace :: m -> w a -> a"
        , alternative = ""
        , laws =
          [ Law "Zero displacement for a monoid" "trace mempty w = extract w"
          ]
        , instances =
          [ Instance "(->) m" "A monoid supplies the origin and combines displacements."
          ]
        , example = Example "trace \"abc\" length\n-- 3"
                            "import Control.Comonad.Traced.Class"
        , detail = "For functions out of a monoid, tracing amounts to evaluation. The monoid identity is the observation point for extract."
        }
    )
  ]

links :: [Relationship]
links =
  [ Superclass Invariant Inply "Invariant f"
  , Superclass Inply Inplicative "Inply f"
  , Superclass Invariant Inalt "Invariant f"
  , Superclass Inalt Inplus "Inalt f"
  , Superclass Inplus Internative "Inplus f"
  , Superclass Inplicative Internative "Inplicative f"
  , Superclass Functor Unzip "Functor f"
  , Superclass Semialign Zip "Semialign f"
  , Superclass Zip Repeat "Zip f"
  , Superclass Unzip Semialign "Unzip f"
  , Superclass Semialign Align "Semialign f"
  , Superclass Semialign Unalign "Semialign f"
  , Superclass Functor Crosswalk "Functor t"
  , Superclass Foldable Crosswalk "Foldable t"
  , Superclass Functor Keyed "Functor f"
  , Superclass Functor KeyZip "Functor f"
  , Superclass Keyed ZipWithKey "Keyed f"
  , Superclass KeyZip ZipWithKey "Zip f"
  , Superclass Lookup Indexable "Lookup f"
  , Superclass Functor Adjustable "Functor f"
  , Superclass Foldable FoldableWithKey "Foldable t"
  , Superclass Foldable1 FoldableWithKey1 "Foldable1 t"
  , Superclass FoldableWithKey FoldableWithKey1 "FoldableWithKey t"
  , Superclass Keyed TraversableWithKey "Keyed t"
  , Superclass FoldableWithKey TraversableWithKey "FoldableWithKey t"
  , Superclass Traversable TraversableWithKey "Traversable t"
  , Superclass Traversable1 TraversableWithKey1 "Traversable1 t"
  , Superclass FoldableWithKey1 TraversableWithKey1 "FoldableWithKey1 t"
  , Superclass TraversableWithKey TraversableWithKey1 "TraversableWithKey t"
  , Superclass Functor FunctorWithIndex "Functor f"
  , Superclass Foldable FoldableWithIndex "Foldable f"
  , Superclass FunctorWithIndex TraversableWithIndex "FunctorWithIndex i t"
  , Superclass FoldableWithIndex TraversableWithIndex "FoldableWithIndex i t"
  , Superclass Traversable TraversableWithIndex "Traversable t"
  , Superclass FunctorWithIndex SemialignWithIndex "FunctorWithIndex i f"
  , Superclass Semialign SemialignWithIndex "Semialign f"
  , Superclass SemialignWithIndex ZipWithIndex "SemialignWithIndex i f"
  , Superclass Zip ZipWithIndex "Zip f"
  , Superclass ZipWithIndex RepeatWithIndex "ZipWithIndex i f"
  , Superclass Repeat RepeatWithIndex "Repeat f"
  , Superclass Functor Filterable "Functor f"
  , Superclass Traversable Witherable "Traversable t"
  , Superclass Filterable Witherable "Filterable t"
  , Superclass FunctorWithIndex FilterableWithIndex "FunctorWithIndex i t"
  , Superclass Filterable FilterableWithIndex "Filterable t"
  , Superclass TraversableWithIndex WitherableWithIndex "TraversableWithIndex i t"
  , Superclass FilterableWithIndex WitherableWithIndex "FilterableWithIndex i t"
  , Superclass Witherable WitherableWithIndex "Witherable t"
  , Superclass Functor Distributive "Functor g"
  , Superclass Distributive Representable "Distributive f"
  , Superclass Functor Adjunction "Functor f"
  , Superclass Representable Adjunction "Representable u"
  , Superclass Contravariant ContraRepresentable "Contravariant f"
  , Superclass Contravariant ContraAdjunction "Contravariant f"
  , Superclass ContraRepresentable ContraAdjunction "Representable g"
  , Superclass Comonad ComonadApply "Comonad w"
  , Superclass Comonad ComonadEnv "Comonad w"
  , Superclass Comonad ComonadStore "Comonad w"
  , Superclass Comonad ComonadTraced "Comonad w"
  , Conceptual Analogy (Class Invariant) (Class Functor)
      "WrappedFunctor uses fmap and ignores the reverse map."
  , Conceptual Analogy (Class Invariant) (Class Contravariant)
      "WrappedContravariant uses contramap and ignores the forward map."
  , Conceptual Analogy (Class Inply) (Class Apply)
      "Gathering uses a product and keeps both directions of the change of shape."
  , Conceptual Analogy (Class Inply) (Class Divise)
      "The consumer uses the splitting argument of gather."
  , Conceptual Analogy (Class Inalt) (Class Alt)
      "A producing choice injects either branch into the result."
  , Conceptual Analogy (Class Inalt) (Class Decide)
      "A consuming choice inspects the tag to route an input."
  , Conceptual Analogy (Class Zip) (Class KeyZip)
      "Both combine matching positions. The two packages declare different parents."
  , Conceptual Analogy (Class Representable) (Class ContraRepresentable)
      "A fixed type can describe an input position or an output observation."
  , Conceptual Analogy (Class Adjunction) (Class ContraAdjunction)
      "A contravariant adjunction reverses the direction of the counit."
  , Conceptual Analogy (Class Keyed) (Class FunctorWithIndex)
      "Keyed uses a type family. FunctorWithIndex uses a functional dependency."
  , Conceptual Analogy (Class Crosswalk) (Class Traversable)
      "Crosswalk combines effects by alignment and traversal uses application."
  , Conceptual Analogy (Class Distributive) (Class Traversable)
      "They move a context across a shape in opposite directions under different constraints."
  , Conceptual Analogy (Class Apply) (Class Unzip)
      "One combines two inputs and the other projects an existing pair. No inverse law is implied."
  , Conceptual Analogy (Class Filterable) (Class Unalign)
      "Filtering each tag can recover the two contributions for suitable shapes."
  ]
