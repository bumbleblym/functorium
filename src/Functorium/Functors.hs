-- These articles are static data. Inlining the constructors enlarges the generated modules.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}

-- | Additional unary functor interfaces, their constraints and examples.
module Functorium.Functors (entries, links) where

import Functorium.Model hiding (entries)
import Data.Functor.Contravariant (Op, Predicate)
import Data.IntMap (IntMap)
import Data.Functor.Identity (Identity)
import Data.List.NonEmpty (NonEmpty)
import Language.Haskell.TH (Type (..))
import Data.Monoid (Endo)
import Functorium.Reification (StoreT, WrappedFunctor)
import Functorium.ClassEntry (note, var, classEntry, Layout (LocalFamilies), classEntryWith)

entries :: [(ConceptId, Concept)]
entries =
  [ ( classEntry Invariant
        [ note [ConT ''Maybe] "Only the forward map is needed."
        , note [ConT ''Endo] "Convert the input back and the result forward."
        ] (\canonical -> Documentation
        { operations = ["invmap"]
        , description = "Change a parameter that can occur in both input and output positions."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "invmap (+1) (subtract 1) (Just 4)\n-- Just 5"
                            "import Data.Functor.Invariant"
        , detail = "A Functor or a Contravariant can supply 1 direction and ignore the other. The corresponding wrappers witness these constructions. Neither class declares Invariant as a superclass."
        })
    )
  , ( classEntry Inply
        [ note [ConT ''WrappedFunctor `AppT` var 'a'] "WrappedFunctor over Maybe uses the forward map."
        ] (\canonical -> Documentation
        { operations = ["gathered"]
        , description = "Pair 2 invariant structures so that the result can also be split."
        , definition = ""
        , alternative = "Alternatively define `gather` with both a constructor and a splitter."
        , laws = canonical
        , instances = []
        , example = Example "unwrapFunctor (gathered (WrapFunctor (Just 2)) (WrapFunctor (Just 'x')))\n-- Just (2,'x')"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Inplicative"
        , detail = "The producer builds a pair. A consumer reads its 2 fields. Each map travels in the direction required by that part of the structure."
        })
    )
  , ( classEntry Inplicative
        [ note [ConT ''WrappedFunctor `AppT` var 'a'] "WrappedFunctor over Maybe uses the forward map."
        ] (\canonical -> Documentation
        { operations = ["knot"]
        , description = "Supply a constant without requiring another invariant structure."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "unwrapFunctor (knot 7 :: WrappedFunctor Maybe Int)\n-- Just 7"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Inplicative"
        , detail = "The product unit is a constant at (). For a wrapped Applicative the constant is introduced by pure."
        })
    )
  , ( classEntry Inalt
        [ note [ConT ''WrappedFunctor `AppT` var 'a'] "WrappedFunctor over Maybe uses the forward map."
        ] (\canonical -> Documentation
        { operations = ["swerved"]
        , description = "Choose between invariant branches with an explicit tag."
        , definition = ""
        , alternative = "Alternatively define `swerve` with 2 injections and a case split."
        , laws = canonical
        , instances = []
        , example = Example "unwrapFunctor (swerved (WrapFunctor (Just 1)) (WrapFunctor (Just 'x')))\n-- Just (Left 1)"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative"
        , detail = "Either records the selected branch for an output and directs an input to its branch."
        })
    )
  , ( classEntry Inplus
        [ note [ConT ''WrappedFunctor `AppT` var 'a'] "WrappedFunctor over Maybe uses the forward map."
        ] (\canonical -> Documentation
        { operations = ["reject"]
        , description = "Describe the empty choice by ruling out every possible input."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "unwrapFunctor (reject id :: WrappedFunctor Maybe Void)\n-- Nothing"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative\nimport Data.Void (Void)"
        , detail = "An impossible input supplies the nullary sum. On the producing side the wrapped Plus instance returns zero."
        })
    )
  , ( classEntry Internative
        [ note [ConT ''WrappedFunctor `AppT` var 'a'] "WrappedFunctor over Maybe uses the forward map."
        ] (\canonical -> Documentation
        { operations = ["knot", "swerved"]
        , description = "Require invariant products and choices together with their units."
        , definition = ""
        , alternative = "Use the methods inherited from Inplus and Inplicative."
        , laws = canonical
        , instances = []
        , example = Example "unwrapFunctor (swerved (knot 1) (knot 'x') :: WrappedFunctor Maybe (Either Int Char))\n-- Just (Left 1)"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative\nimport Data.Functor.Invariant.Inplicative"
        , detail = "Both paths lead to Invariant. This class introduces no method or separate distributivity requirement."
        })
    )
  , ( classEntry Unzip
        [ note [ListT] "Project every element in list order."
        , note [ConT ''Maybe] "Both projections have the same presence."
        ] (\canonical -> Documentation
        { operations = ["unzip"]
        , description = "Project the 2 components of each pair without changing the outer shape."
        , definition = ""
        , alternative = "Alternatively define `unzipWith`. The helper `unzipDefault` uses 2 projections."
        , laws = canonical
        , instances = []
        , example = Example "Z.unzip [(1,'a'),(2,'b')]\n-- ([1,2],\"ab\")"
                            "import qualified Data.Zip as Z"
        , detail = "This operation makes sense for any functor. A specialised implementation can share the traversal."
        })
    )
  , ( classEntry Zip
        [ note [ListT] "Stop at the shorter list."
        , note [ConT ''Maybe] "Require both values."
        ] (\canonical -> Documentation
        { operations = ["zip"]
        , description = "Combine matching positions, keeping only their intersection."
        , definition = ""
        , alternative = "Alternatively define `zipWith`."
        , laws = canonical
        , instances = []
        , example = Example "Z.zip [1,2,3] \"xy\"\n-- [(1,'x'),(2,'y')]"
                            "import qualified Data.Zip as Z"
        , detail = "Data.Zip belongs to semialign. Zipping after unzipping preserves the original pairs. Unzipping after zipping can lose unmatched positions."
        })
    )
  , ( classEntry Repeat
        [ note [ListT] "The repeated list is infinite."
        , note [ConT ''Maybe] "The full shape is Just."
        ] (\canonical -> Documentation
        { operations = ["repeat"]
        , description = "Fill every available position with the same value."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "take 3 (Z.repeat True)\n-- [True,True,True]"
                            "import qualified Data.Zip as Z"
        , detail = "The full shape acts as a unit for intersection. A finite map over an unbounded key set cannot generally construct it."
        })
    )
  , ( classEntry Semialign
        [ note [ListT] "Retain the tail of the longer list."
        , note [ConT ''Maybe] "A single input suffices for a result."
        ] (\canonical -> Documentation
        { operations = ["align"]
        , description = "Combine the union of positions, recording which inputs are present."
        , definition = ""
        , alternative = "Alternatively define `alignWith`."
        , laws = canonical
        , instances = []
        , example = Example "align [1,2] \"x\"\n-- [These 1 'x',This 2]"
                            "import Data.Align\nimport Data.These (These(..))"
        , detail = "This and That mark positions unique to each input. These contains both values."
        })
    )
  , ( classEntry Align
        [ note [ListT] "Use the empty list."
        , note [ConT ''Maybe] "Use Nothing."
        ] (\canonical -> Documentation
        { operations = ["nil"]
        , description = "Supply the empty shape for alignment."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "align (nil :: [Int]) \"ab\"\n-- [That 'a',That 'b']"
                            "import Data.Align\nimport Data.These (These(..))"
        , detail = "A nonempty shape can support alignment without supporting nil."
        })
    )
  , ( classEntry Unalign
        [ note [ConT ''Maybe] "Split This, That or These when present."
        , note [ConT ''IntMap] "Keep each key on the sides that carry a value."
        ] (\canonical -> Documentation
        { operations = ["unalign"]
        , description = "Recover the 2 contributions from tagged positions."
        , definition = ""
        , alternative = "Alternatively define `unalignWith`."
        , laws = canonical
        , instances = []
        , example = Example "unalign (IntMap.singleton 7 (These 2 'a'))\n-- (fromList [(7,2)],fromList [(7,'a')])"
                            "import Data.Align\nimport Data.These (These(..))\nimport qualified Data.IntMap as IntMap"
        , detail = "A key tagged This or That appears on 1 side. A key tagged These appears in both maps. The keys keep the contributions at their original positions."
        })
    )
  , ( classEntry Crosswalk
        [ note [ListT] "Collect available contributions in order."
        , note [ConT ''Maybe] "An absent input contributes nil."
        ] (\canonical -> Documentation
        { operations = ["crosswalk"]
        , description = "Collect an aligned effect across a foldable shape, allowing gaps."
        , definition = ""
        , alternative = "Alternatively define `sequenceL`."
        , laws = canonical
        , instances = []
        , example = Example "crosswalk id [[1,2],[3]]\n-- [[1,3],[2]]"
                            "import Data.Crosswalk"
        , detail = "With lists this transposes uneven rows. Align supplies a way to combine effects even when positions are missing."
        })
    )
  , ( classEntry Keyed
        [ note [ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["mapWithKey"]
        , description = "Give a mapping function both the key and the value at each position."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "K.mapWithKey (,) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K"
        , detail = "Key is a type family. A map supplies the key chosen by its author. A list supplies an ordinal."
        })
    )
  , ( classEntry KeyZip
        [ note [ListT] "The length is the smaller input length."
        ] (\canonical -> Documentation
        { operations = ["zip"]
        , description = "Combine 2 containers at matching positions."
        , definition = ""
        , alternative = "Alternatively define `zipWith`."
        , laws = canonical
        , instances = []
        , example = Example "K.zip \"ab\" [10,20,30]\n-- [('a',10),('b',20)]"
                            "import qualified Data.Key as K"
        , detail = "Data.Key.Zip has Functor as its direct parent. The Zip in Data.Zip has a different class identity and requires Semialign."
        })
    )
  , ( classEntry ZipWithKey
        [ note [ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["zipWithKey"]
        , description = "Use the common key while combining matching values."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "K.zipWithKey (\\i x y -> i + x + y) [1,2] [3,4]\n-- [4,7]"
                            "import qualified Data.Key as K"
        , detail = "This class uses the Zip from Data.Key. An indexed zip can refer to the matching position as well as both payloads."
        })
    )
  , ( classEntry Lookup
        [ note [ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["lookup"]
        , description = "Look up a key and report absence explicitly."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "K.lookup 3 \"ab\"\n-- Nothing"
                            "import qualified Data.Key as K"
        , detail = "Lookup does not require Functor. It describes a read operation even when a shape has no mapping interface."
        })
    )
  , ( classEntry Indexable
        [ note [ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["index"]
        , description = "Read an element at a key known to be present."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "K.index \"abc\" 1\n-- 'b'"
                            "import qualified Data.Key as K"
        , detail = "For lists an invalid index can fail. Use lookup if membership has not been established."
        })
    )
  , ( classEntry Adjustable
        [ note [ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["adjust"]
        , description = "Change an existing value at 1 key."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "K.adjust (*10) 1 [2,3,4]\n-- [2,30,4]"
                            "import qualified Data.Key as K"
        , detail = "Adjustment targets a single position. It does not insert a new element in the list instance."
        })
    )
  , ( classEntry FoldableWithKey
        [ note [ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["foldMapWithKey"]
        , description = "Fold a structure with access to its keys."
        , definition = ""
        , alternative = "Alternatively define `foldrWithKey`."
        , laws = canonical
        , instances = []
        , example = Example "K.foldMapWithKey (\\i x -> [(i,x)]) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K"
        , detail = "The key need not be the offset in the traversal order. For a map it is the original map key."
        })
    )
  , ( classEntry FoldableWithKey1
        [ note [ConT ''NonEmpty] "There is always a first position, with key 0."
        ] (\canonical -> Documentation
        { operations = ["foldMapWithKey1"]
        , description = "Fold a nonempty keyed structure using a semigroup."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "K.foldMapWithKey1 (\\i x -> [(i,x)]) ('a' :| \"b\")\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K\nimport Data.List.NonEmpty (NonEmpty(..))"
        , detail = "The first element supplies an initial contribution. The fold never needs mempty."
        })
    )
  , ( classEntry TraversableWithKey
        [ note [ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["traverseWithKey"]
        , description = "Traverse a shape with effects that can inspect each key."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "K.traverseWithKey (\\i n -> Just (i+n)) [5,5]\n-- Just [5,6]"
                            "import qualified Data.Key as K"
        , detail = "Traversal combines the effects in order and rebuilds the original keyed shape."
        })
    )
  , ( classEntry TraversableWithKey1
        [ note [ConT ''NonEmpty] "There is always a first position, with key 0."
        ] (\canonical -> Documentation
        { operations = ["traverseWithKey1"]
        , description = "Traverse at least 1 keyed position with an Apply effect."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "K.traverseWithKey1 (\\i n -> Just (n+i)) (5 :| [6])\n-- Just (5 :| [7])"
                            "import qualified Data.Key as K\nimport Data.List.NonEmpty (NonEmpty(..))"
        , detail = "The keyed and nonempty interfaces meet here. A traversal with no empty case can combine effects without pure."
        })
    )
  , ( classEntry FunctorWithIndex
        [ note [ConT ''Int, ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["imap"]
        , description = "Map values with an index determined by the container."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "imap (,) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import Data.Functor.WithIndex"
        , detail = "The functional dependency fixes 1 index type per functor. This is a distinct interface from Keyed in Data.Key."
        })
    )
  , ( classEntry FoldableWithIndex
        [ note [ConT ''Int, ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["ifoldMap"]
        , description = "Combine contributions that depend on each element’s index."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "ifoldMap (\\i x -> [(i,x)]) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import Data.Foldable.WithIndex"
        , detail = "Indexed folds expose the original position while accumulating a result."
        })
    )
  , ( classEntry TraversableWithIndex
        [ note [ConT ''Int, ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["itraverse"]
        , description = "Traverse an indexed shape and rebuild it inside an effect."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "itraverse (\\i a -> Just (i+a)) [8,8]\n-- Just [8,9]"
                            "import Data.Traversable.WithIndex"
        , detail = "Combining this traversal with filtering can change the shape of the result."
        })
    )
  , ( classEntry SemialignWithIndex
        [ note [ConT ''Int, ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["ialignWith"]
        , description = "Handle a union of shapes with access to the output position."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "ialignWith (,) [1,2] \"x\"\n-- [(0,These 1 'x'),(1,This 2)]"
                            "import Data.Semialign.Indexed"
        , detail = "The callback sees an index and a tag that distinguishes a left, right or shared contribution."
        })
    )
  , ( classEntry ZipWithIndex
        [ note [ConT ''Int, ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["izipWith"]
        , description = "Use an index to combine values in the overlap of 2 structures."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "izipWith (\\i x y -> i+x+y) [1,2] [3,4]\n-- [4,7]"
                            "import Data.Semialign.Indexed"
        , detail = "The indexed analogue of Data.Zip.zipWith uses only positions shared by the 2 inputs."
        })
    )
  , ( classEntry RepeatWithIndex
        [ note [ConT ''Int, ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["irepeat"]
        , description = "Construct a full shape by computing a value at each index."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "take 4 (irepeat (\\i -> i*i))\n-- [0,1,4,9]"
                            "import Data.Semialign.Indexed"
        , detail = "For lists the function is evaluated at successive nonnegative integers. Consume a finite prefix."
        })
    )
  , ( classEntry Filterable
        [ note [ListT] "Keep the successful results in order."
        , note [ConT ''Maybe] "A successful input can still be dropped."
        ] (\canonical -> Documentation
        { operations = ["mapMaybe"]
        , description = "Transform elements while allowing individual results to be discarded."
        , definition = ""
        , alternative = "Alternatively define `catMaybes`."
        , laws = canonical
        , instances = []
        , example = Example "mapMaybe (\\n -> if even n then Just n else Nothing) [1..4]\n-- [2,4]"
                            "import Witherable"
        , detail = "Mapping alone preserves shape. A Filterable instance interprets Nothing as a missing output."
        })
    )
  , ( classEntry Witherable
        [ note [ListT] "Combine effects in list order and compact the results."
        ] (\canonical -> Documentation
        { operations = ["wither"]
        , description = "Traverse with effects that also decide which results survive."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "wither (\\n -> Just (if odd n then Just n else Nothing)) [1..4]\n-- Just [1,3]"
                            "import Witherable"
        , detail = "The outer effect governs the traversal as a whole. The inner Maybe governs the fate of 1 element."
        })
    )
  , ( classEntry FilterableWithIndex
        [ note [ConT ''Int, ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["imapMaybe"]
        , description = "Let an element’s original index influence whether it survives."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "imapMaybe (\\i x -> if even i then Just x else Nothing) \"abcd\"\n-- \"ac\""
                            "import Witherable"
        , detail = "Indices come from the input. Removing a list element can renumber later elements in the result."
        })
    )
  , ( classEntry WitherableWithIndex
        [ note [ConT ''Int, ListT] "Keys are Int positions starting at 0."
        ] (\canonical -> Documentation
        { operations = ["iwither"]
        , description = "Filter an indexed traversal inside an applicative effect."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "iwither (\\i c -> Just (if i == 1 then Nothing else Just c)) \"abc\"\n-- Just \"ac\""
                            "import Witherable"
        , detail = "The indexed traversal supplies positions. The filter can remove a value after the effect has run."
        })
    )
  , ( classEntry Distributive
        [ note [ArrowT `AppT` var 'a'] "Evaluate every function in the same environment."
        , note [ConT ''Identity] "Move the sole available slot outside."
        ] (\canonical -> Documentation
        { operations = ["distribute"]
        , description = "Move a functor of fixed-shape structures inside that shape."
        , definition = ""
        , alternative = "Alternatively define `collect`."
        , laws = canonical
        , instances = []
        , example = Example "distribute [(+1), (*2)] 3\n-- [4,6]"
                            "import Data.Distributive"
        , detail = "The moving context only needs Functor. Each position in the output can request the same position from every input."
        })
    )
  , ( classEntry Representable
        [ note [ArrowT `AppT` var 'a'] "The function’s input type serves as its index."
        , note [ConT ''Identity] "There is 1 position, indexed by ()."
        ] (\canonical -> Documentation
        { operations = ["tabulate", "index"]
        , description = "Describe a functor as a table indexed by a fixed type."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "index (tabulate (+1) :: Int -> Int) 4\n-- 5"
                            "import Data.Functor.Rep"
        , detail = "The index selects an output. A representable functor can distribute by asking every table for the same key."
        })
    )
  , ( classEntry Adjunction
        [ note [TupleT 2 `AppT` var 'a', ArrowT `AppT` var 'a'] "Pairing with an environment is left adjoint to reading it."
        ] (\canonical -> Documentation
        { operations = ["unit", "counit"]
        , description = "Move a left adjoint from the input of a function to its right adjoint in the output."
        , definition = ""
        , alternative = "Alternatively define `leftAdjunct` and `rightAdjunct`."
        , laws = canonical
        , instances = []
        , example = Example "leftAdjunct (\\(r,x) -> r+x) 2 3\n-- 5"
                            "import Data.Functor.Adjunction"
        , detail = "The 2 constraints use different functors. The adjunction for products and functions gives currying with the arguments exchanged."
        })
    )
  , ( classEntryWith [LocalFamilies] [] ContraRepresentable
        [ note [ConT ''Predicate] "A predicate sends each input to a Boolean."
        , note [ConT ''Op `AppT` var 'a'] "Each input produces a result of type r."
        ] (\canonical -> Documentation
        { operations = ["tabulate", "index"]
        , description = "Represent a consumer by a function from its input to a fixed result."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "index (tabulate even :: Predicate Int) 4\n-- True"
                            "import Data.Functor.Contravariant (Predicate(..))\nimport Data.Functor.Contravariant.Rep"
        , detail = "In Data.Functor.Contravariant.Rep the varying argument is the input to the represented function. In Data.Functor.Rep it is the output."
        })
    )
  , ( classEntry ContraAdjunction
        [ note [ConT ''Predicate, ConT ''Predicate] "Transposition exchanges the arguments of a Boolean relation."
        ] (\canonical -> Documentation
        { operations = ["unit", "counit"]
        , description = "Exchange the arguments of a relation expressed by 2 contravariant functors."
        , definition = ""
        , alternative = "Alternatively define `leftAdjunct` and `rightAdjunct`."
        , laws = canonical
        , instances = []
        , example = Example "getPredicate (leftAdjunct (\\b -> Predicate (\\a -> a < b)) 2) 3\n-- True"
                            "import Data.Functor.Contravariant (Predicate(..))\nimport Data.Functor.Contravariant.Adjunction"
        , detail = "Both arrows introduce nested consumers. Here Representable is the contravariant class."
        })
    )
  , ( classEntry ComonadApply
        [ note [ConT ''Identity] "Apply the single function to the single argument."
        ] (\canonical -> Documentation
        { operations = ["<@>"]
        , description = "Apply contextual functions to contextual arguments while respecting extraction."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "Identity (+1) <@> Identity 3\n-- Identity 4"
                            "import Control.Comonad\nimport Data.Functor.Identity (Identity(..))"
        , detail = "The direct parent is Comonad. An optional application interface is useful even without a way to construct arbitrary contexts."
        })
    )
  , ( classEntry ComonadEnv
        [ note [var 'a', TupleT 2 `AppT` var 'a'] "The first component is the environment."
        ] (\canonical -> Documentation
        { operations = ["ask"]
        , description = "Read a fixed environment accompanying the current value."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "ask (\"en\", 7)\n-- \"en\""
                            "import Control.Comonad.Env.Class"
        , detail = "For a pair, extract reads the second component. Mapping over a value leaves the environment in place."
        })
    )
  , ( classEntry ComonadStore
        [ note [var 'a', ConT ''StoreT `AppT` var 'a' `AppT` var 'b'] "Store pairs a lookup function with the current position."
        ] (\canonical -> Documentation
        { operations = ["pos", "peek"]
        , description = "Inspect a value at a position while retaining the current focus."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "let w = store (\\n -> n*n) 2\n(pos w, peek 3 w)\n-- (2,9)"
                            "import Control.Comonad.Store (store, peek, pos)"
        , detail = "A peek leaves the focus untouched. A seek returns a context focused on the new position."
        })
    )
  , ( classEntry ComonadTraced
        [ note [var 'a', ArrowT `AppT` var 'a'] "A monoid supplies the origin and combines displacements."
        ] (\canonical -> Documentation
        { operations = ["trace"]
        , description = "Observe a context after a relative displacement."
        , definition = ""
        , alternative = ""
        , laws = canonical
        , instances = []
        , example = Example "trace \"abc\" length\n-- 3"
                            "import Control.Comonad.Traced.Class"
        , detail = "For functions out of a monoid, tracing amounts to evaluation. The monoid identity is the observation point for extract."
        })
    )
  ]

links :: [Relationship]
links =
  [ Conceptual Analogy (Class Invariant) (Class Functor)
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
      "Both combine matching positions. The 2 packages declare different parents."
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
      "The first combines 2 inputs and the other projects an existing pair. No inverse law is implied."
  , Conceptual Analogy (Class Filterable) (Class Unalign)
      "Filtering each tag can recover the 2 contributions for suitable shapes."
  ]
