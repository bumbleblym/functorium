{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Additional unary functor interfaces, their constraints and examples.
module Functorium.Functors (entries, links) where

import Data.List.NonEmpty (NonEmpty (..))
import Functorium.Model
import Functorium.ClassEntry (Note (..), classEntry, Reference (..), method, fnId, fn, lam, (.:.), (=:=))

entries :: [(ConceptId, Concept)]
entries =
  [ ( classEntry Invariant
        [ Note ["Maybe"] "Only the forward map is needed."
        , Note ["Endo"] "Convert the input back and the result forward."
        ] Documentation
        { operations = ["invmap"]
        , description = "Change a parameter that can occur in both input and output positions."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Identity" [] $ method "invmap" :@ fnId :@ fnId =:= fnId
          , Law "Composition" [ForAll ("g" :| ["g'", "f", "f'"])] $
              method "invmap" :@ "g" :@ "g'" .:. method "invmap" :@ "f" :@ "f'" =:=
                method "invmap" :@ ("g" .:. "f") :@ ("f'" .:. "g'")
          ]
        , instances = []
        , example = Example "invmap (+1) (subtract 1) (Just 4)\n-- Just 5"
                            "import Data.Functor.Invariant"
        , detail = "A Functor or a Contravariant can supply one direction and ignore the other. The corresponding wrappers witness these constructions. Neither class declares Invariant as a superclass."
        }
    )
  , ( classEntry Inply
        [ Note ["WrappedFunctor a"] "WrappedFunctor Maybe — The covariant wrapper uses the forward construction."
        ] Documentation
        { operations = ["gathered"]
        , description = "Pair two invariant structures so that the result can also be split."
        , definition = ""
        , alternative = "Alternatively define `gather` with both a constructor and a splitter."
        , laws =
          [ Law "Pairing" [] $ method "gathered" =:= method "gather" :@ fn "(,)" :@ fnId
          , Law "Reshaping" [ForAll ("f" :| ["g", "x", "y"])] $
              method "gather" :@ "f" :@ "g" :@ "x" :@ "y" =:=
                method "invmap" :@ (fn "uncurry" :@ "f") :@ "g" :@ (method "gathered" :@ "x" :@ "y")
          ]
        , instances = []
        , example = Example "unwrapFunctor (gathered (WrapFunctor (Just 2)) (WrapFunctor (Just 'x')))\n-- Just (2,'x')"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Inplicative"
        , detail = "The producer builds a pair. A consumer reads its two fields. Each map travels in the direction required by that part of the structure."
        }
    )
  , ( classEntry Inplicative
        [ Note ["WrappedFunctor a"] "WrappedFunctor Maybe — The covariant wrapper uses the forward construction."
        ] Documentation
        { operations = ["knot"]
        , description = "Supply a constant without requiring another invariant structure."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Left unit" [ForAll ("x" :| [])] $
              method "invmap" :@ fn "snd" :@ (fn "(,)" :@ fn "()") :@ (method "gathered" :@ (method "knot" :@ fn "()") :@ "x") =:=
                "x"
          , Law "Right unit" [ForAll ("x" :| [])] $
              method "invmap" :@ fn "fst" :@ lam "a" (fn "(,)" :@ "a" :@ fn "()") :@ (method "gathered" :@ "x" :@ (method "knot" :@ fn "()")) =:=
                "x"
          ]
        , instances = []
        , example = Example "unwrapFunctor (knot 7 :: WrappedFunctor Maybe Int)\n-- Just 7"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Inplicative"
        , detail = "The product unit is a constant at (). For a wrapped Applicative the constant is introduced by pure."
        }
    )
  , ( classEntry Inalt
        [ Note ["WrappedFunctor a"] "WrappedFunctor Maybe — The covariant wrapper uses the forward construction."
        ] Documentation
        { operations = ["swerved"]
        , description = "Choose between invariant branches with an explicit tag."
        , definition = ""
        , alternative = "Alternatively define `swerve` with two injections and a case split."
        , laws =
          [ Law "Tagged choice" [] $
              method "swerved" =:= method "swerve" :@ fn "Left" :@ fn "Right" :@ fnId
          , Law "Reshaping" [ForAll ("l" :| ["r", "split", "x", "y"])] $
              method "swerve" :@ "l" :@ "r" :@ "split" :@ "x" :@ "y" =:=
                method "invmap" :@ (fn "either" :@ "l" :@ "r") :@ "split" :@ (method "swerved" :@ "x" :@ "y")
          ]
        , instances = []
        , example = Example "unwrapFunctor (swerved (WrapFunctor (Just 1)) (WrapFunctor (Just 'x')))\n-- Just (Left 1)"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative"
        , detail = "Either records the selected branch for an output and directs an input to its branch."
        }
    )
  , ( classEntry Inplus
        [ Note ["WrappedFunctor a"] "WrappedFunctor Maybe — The covariant wrapper uses the forward construction."
        ] Documentation
        { operations = ["reject"]
        , description = "Describe the empty choice by ruling out every possible input."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Left unit" [ForAll ("x" :| [])] $
              method "invmap" :@ (fn "either" :@ fn "absurd" :@ fnId) :@ fn "Right" :@ (method "swerved" :@ (method "reject" :@ fnId) :@ "x") =:=
                "x"
          ]
        , instances = []
        , example = Example "unwrapFunctor (reject id :: WrappedFunctor Maybe Void)\n-- Nothing"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative\nimport Data.Void (Void)"
        , detail = "An impossible input supplies the nullary sum. On the producing side the wrapped Plus instance returns zero."
        }
    )
  , ( classEntry Internative
        [ Note ["WrappedFunctor a"] "WrappedFunctor Maybe — The covariant wrapper uses the forward construction."
        ] Documentation
        { operations = ["knot", "swerved"]
        , description = "Require invariant products and choices together with their units."
        , definition = ""
        , alternative = "Use the methods inherited from Inplus and Inplicative."
        , laws =
          [ Law "Inherited choice" [] $
              method "swerved" =:= method "swerve" :@ fn "Left" :@ fn "Right" :@ fnId
          , Law "Inherited product" [] $ method "gathered" =:= method "gather" :@ fn "(,)" :@ fnId
          ]
        , instances = []
        , example = Example "unwrapFunctor (swerved (knot 1) (knot 'x') :: WrappedFunctor Maybe (Either Int Char))\n-- Just (Left 1)"
                            "import Data.Functor.Invariant (WrappedFunctor(..))\nimport Data.Functor.Invariant.Internative\nimport Data.Functor.Invariant.Inplicative"
        , detail = "Both paths lead to Invariant. This class introduces no method or separate distributivity requirement."
        }
    )
  , ( classEntry Unzip
        [ Note ["[]"] "Project every element in list order."
        , Note ["Maybe"] "Both projections have the same presence."
        ] Documentation
        { operations = ["unzip"]
        , description = "Project the two components of each pair without changing the outer shape."
        , definition = ""
        , alternative = "Alternatively define `unzipWith`. The helper `unzipDefault` uses two projections."
        , laws =
          [ Law "Projections" [ForAll ("p" :| [])] $
              method "unzip" :@ "p" =:=
                fn "(,)" :@ (method "fmap" :@ fn "fst" :@ "p") :@ (method "fmap" :@ fn "snd" :@ "p")
          ]
        , instances = []
        , example = Example "Z.unzip [(1,'a'),(2,'b')]\n-- ([1,2],\"ab\")"
                            "import qualified Data.Zip as Z"
        , detail = "This operation makes sense for any functor. A specialised implementation can share the traversal."
        }
    )
  , ( classEntry Zip
        [ Note ["[]"] "Stop at the shorter list."
        , Note ["Maybe"] "Require both values."
        ] Documentation
        { operations = ["zip"]
        , description = "Combine matching positions, keeping only their intersection."
        , definition = ""
        , alternative = "Alternatively define `zipWith`."
        , laws =
          [ Law "Idempotence" [ForAll ("xs" :| [])] $
              method "zip" :@ "xs" :@ "xs" =:= method "fmap" :@ lam "x" (fn "(,)" :@ "x" :@ "x") :@ "xs"
          , Law "Symmetry" [ForAll ("xs" :| ["ys"])] $
              method "zip" :@ "xs" :@ "ys" =:= method "fmap" :@ fn "swap" :@ (method "zip" :@ "ys" :@ "xs")
          ]
        , instances = []
        , example = Example "Z.zip [1,2,3] \"xy\"\n-- [(1,'x'),(2,'y')]"
                            "import qualified Data.Zip as Z"
        , detail = "Data.Zip belongs to semialign. Zipping after unzipping preserves the original pairs. Unzipping after zipping can lose unmatched positions."
        }
    )
  , ( classEntry Repeat
        [ Note ["[]"] "The repeated list is infinite."
        , Note ["Maybe"] "The full shape is Just."
        ] Documentation
        { operations = ["repeat"]
        , description = "Fill every available position with the same value."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Left unit" [ForAll ("a" :| ["ys"])] $
              method "zip" :@ (method "repeat" :@ "a") :@ "ys" =:= method "fmap" :@ (fn "(,)" :@ "a") :@ "ys"
          , Law "Right unit" [ForAll ("xs" :| ["b"])] $
              method "zip" :@ "xs" :@ (method "repeat" :@ "b") =:=
                method "fmap" :@ lam "x" (fn "(,)" :@ "x" :@ "b") :@ "xs"
          ]
        , instances = []
        , example = Example "take 3 (Z.repeat True)\n-- [True,True,True]"
                            "import qualified Data.Zip as Z"
        , detail = "The full shape acts as a unit for intersection. A finite map over an unbounded key set cannot generally construct it."
        }
    )
  , ( classEntry Semialign
        [ Note ["[]"] "Retain the tail of the longer list."
        , Note ["Maybe"] "A single input suffices for a result."
        ] Documentation
        { operations = ["align"]
        , description = "Combine the union of positions, recording which inputs are present."
        , definition = ""
        , alternative = "Alternatively define `alignWith`."
        , laws =
          [ Law "Idempotence" [ForAll ("xs" :| [])] $
              method "align" :@ "xs" :@ "xs" =:= method "fmap" :@ lam "a" (fn "These" :@ "a" :@ "a") :@ "xs"
          , Law "Mapping" [ForAll ("f" :| ["xs", "ys"])] $
              method "alignWith" :@ "f" :@ "xs" :@ "ys" =:=
                method "fmap" :@ "f" :@ (method "align" :@ "xs" :@ "ys")
          ]
        , instances = []
        , example = Example "align [1,2] \"x\"\n-- [These 1 'x',This 2]"
                            "import Data.Align\nimport Data.These (These(..))"
        , detail = "This and That mark positions unique to each input. These contains both values."
        }
    )
  , ( classEntry Align
        [ Note ["[]"] "Use the empty list."
        , Note ["Maybe"] "Use Nothing."
        ] Documentation
        { operations = ["nil"]
        , description = "Supply the empty shape for alignment."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Left unit" [ForAll ("ys" :| [])] $
              method "align" :@ method "nil" :@ "ys" =:= method "fmap" :@ fn "That" :@ "ys"
          , Law "Right unit" [ForAll ("xs" :| [])] $
              method "align" :@ "xs" :@ method "nil" =:= method "fmap" :@ fn "This" :@ "xs"
          ]
        , instances = []
        , example = Example "align (nil :: [Int]) \"ab\"\n-- [That 'a',That 'b']"
                            "import Data.Align\nimport Data.These (These(..))"
        , detail = "A nonempty shape can support alignment without supporting nil."
        }
    )
  , ( classEntry Unalign
        [ Note ["Maybe"] "Split This, That or These when present."
        , Note ["IntMap"] "Keep each key on the sides that carry a value."
        ] Documentation
        { operations = ["unalign"]
        , description = "Recover the two contributions from tagged positions."
        , definition = ""
        , alternative = "Alternatively define `unalignWith`."
        , laws =
          [ Law "Recovery" [ForAll ("xs" :| ["ys"])] $
              method "unalign" :@ (method "align" :@ "xs" :@ "ys") =:= fn "(,)" :@ "xs" :@ "ys"
          ]
        , instances = []
        , example = Example "unalign (IntMap.singleton 7 (These 2 'a'))\n-- (fromList [(7,2)],fromList [(7,'a')])"
                            "import Data.Align\nimport Data.These (These(..))\nimport qualified Data.IntMap as IntMap"
        , detail = "A key tagged This or That appears on one side. A key tagged These appears in both maps. The keys keep the contributions at their original positions."
        }
    )
  , ( classEntry Crosswalk
        [ Note ["[]"] "Collect available contributions in order."
        , Note ["Maybe"] "An absent input contributes nil."
        ] Documentation
        { operations = ["crosswalk"]
        , description = "Collect an aligned effect across a foldable shape, allowing gaps."
        , definition = ""
        , alternative = "Alternatively define `sequenceL`."
        , laws =
          [ Law "Sequencing" [] $ method "sequenceL" =:= method "crosswalk" :@ fnId
          , Law "Mapping" [ForAll ("f" :| [])] $
              method "crosswalk" :@ "f" =:= method "sequenceL" .:. method "fmap" :@ "f"
          ]
        , instances = []
        , example = Example "crosswalk id [[1,2],[3]]\n-- [[1,3],[2]]"
                            "import Data.Crosswalk"
        , detail = "With lists this transposes uneven rows. Align supplies a way to combine effects even when positions are missing."
        }
    )
  , ( classEntry Keyed
        [ Note ["[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["mapWithKey"]
        , description = "Give a mapping function both the key and the value at each position."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget the key" [ForAll ("f" :| [])] $
              method "mapWithKey" :@ (fn "const" :@ "f") =:= method "fmap" :@ "f"
          , Law "Identity" [] $ method "mapWithKey" :@ (fn "const" :@ fnId) =:= fnId
          ]
        , instances = []
        , example = Example "K.mapWithKey (,) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K"
        , detail = "Key is a type family. A map supplies the key chosen by its author. A list supplies an ordinal."
        }
    )
  , ( classEntry KeyZip
        [ Note ["[]"] "The length is the smaller input length."
        ] Documentation
        { operations = ["zip"]
        , description = "Combine two containers at matching positions."
        , definition = ""
        , alternative = "Alternatively define `zipWith`."
        , laws =
          [ Law "Pairing" [] $ method "zip" =:= method "zipWith" :@ fn "(,)"
          , Law "Mapping" [ForAll ("f" :| ["xs", "ys"])] $
              method "zipWith" :@ "f" :@ "xs" :@ "ys" =:=
                method "fmap" :@ (fn "uncurry" :@ "f") :@ (method "zip" :@ "xs" :@ "ys")
          ]
        , instances = []
        , example = Example "K.zip \"ab\" [10,20,30]\n-- [('a',10),('b',20)]"
                            "import qualified Data.Key as K"
        , detail = "Data.Key.Zip has Functor as its direct parent. The Zip in Data.Zip has a different class identity and requires Semialign."
        }
    )
  , ( classEntry ZipWithKey
        [ Note ["[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["zipWithKey"]
        , description = "Use the common key while combining matching values."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Ignore keys" [ForAll ("f" :| [])] $
              method "zipWithKey" :@ (fn "const" :@ "f") =:= method "zipWith" :@ "f"
          , Law "Keyed pairing" [ForAll ("xs" :| ["ys"])] $
              method "zipWithKey" :@ Lambda ("k" :| ["a", "b"]) (fn "(,)" :@ "k" :@ (fn "(,)" :@ "a" :@ "b")) :@ "xs" :@ "ys" =:=
                fn "keyed" :@ (method "zip" :@ "xs" :@ "ys")
          ]
        , instances = []
        , example = Example "K.zipWithKey (\\i x y -> i + x + y) [1,2] [3,4]\n-- [4,7]"
                            "import qualified Data.Key as K"
        , detail = "This class uses the Zip from Data.Key. An indexed zip can refer to the matching position as well as both payloads."
        }
    )
  , ( classEntry Lookup
        [ Note ["[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["lookup"]
        , description = "Look up a key and report absence explicitly."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Default for total indexing" [ForAll ("k" :| ["xs"])] $
              fn "lookupDefault" :@ "k" :@ "xs" =:=
                fn "Just" :@ (Ref (Qualified Indexable "index") :@ "xs" :@ "k")
          ]
        , instances = []
        , example = Example "K.lookup 3 \"ab\"\n-- Nothing"
                            "import qualified Data.Key as K"
        , detail = "Lookup does not require Functor. It describes a read operation even when a shape has no mapping interface."
        }
    )
  , ( classEntry Indexable
        [ Note ["[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["index"]
        , description = "Read an element at a key known to be present."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Present keys" [ForAll ("k" :| ["xs", "a"]), Assuming (method "lookup" :@ "k" :@ "xs") (fn "Just" :@ "a")] $
              method "index" :@ "xs" :@ "k" =:= "a"
          ]
        , instances = []
        , example = Example "K.index \"abc\" 1\n-- 'b'"
                            "import qualified Data.Key as K"
        , detail = "For lists an invalid index can fail. Use lookup if membership has not been established."
        }
    )
  , ( classEntry Adjustable
        [ Note ["[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["adjust"]
        , description = "Change an existing value at one key."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Identity" [ForAll ("k" :| [])] $ method "adjust" :@ fnId :@ "k" =:= fnId
          , Law "Replace" [ForAll ("k" :| ["a"])] $
              method "replace" :@ "k" :@ "a" =:= method "adjust" :@ (fn "const" :@ "a") :@ "k"
          ]
        , instances = []
        , example = Example "K.adjust (*10) 1 [2,3,4]\n-- [2,30,4]"
                            "import qualified Data.Key as K"
        , detail = "Adjustment targets a single position. It does not insert a new element in the list instance."
        }
    )
  , ( classEntry FoldableWithKey
        [ Note ["[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["foldMapWithKey"]
        , description = "Fold a structure with access to its keys."
        , definition = ""
        , alternative = "Alternatively define `foldrWithKey`."
        , laws =
          [ Law "Forget keys" [ForAll ("f" :| [])] $
              method "foldMapWithKey" :@ (fn "const" :@ "f") =:= method "foldMap" :@ "f"
          ]
        , instances = []
        , example = Example "K.foldMapWithKey (\\i x -> [(i,x)]) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K"
        , detail = "The key need not be the offset in the traversal order. For a map it is the original map key."
        }
    )
  , ( classEntry FoldableWithKey1
        [ Note ["NonEmpty"] "There is always a first position, with key 0."
        ] Documentation
        { operations = ["foldMapWithKey1"]
        , description = "Fold a nonempty keyed structure using a semigroup."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget keys" [ForAll ("f" :| [])] $
              method "foldMapWithKey1" :@ (fn "const" :@ "f") =:= method "foldMap1" :@ "f"
          ]
        , instances = []
        , example = Example "K.foldMapWithKey1 (\\i x -> [(i,x)]) ('a' :| \"b\")\n-- [(0,'a'),(1,'b')]"
                            "import qualified Data.Key as K\nimport Data.List.NonEmpty (NonEmpty(..))"
        , detail = "The first element supplies an initial contribution. The fold never needs mempty."
        }
    )
  , ( classEntry TraversableWithKey
        [ Note ["[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["traverseWithKey"]
        , description = "Traverse a shape with effects that can inspect each key."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget keys" [ForAll ("f" :| [])] $
              method "traverseWithKey" :@ (fn "const" :@ "f") =:= method "traverse" :@ "f"
          ]
        , instances = []
        , example = Example "K.traverseWithKey (\\i n -> Just (i+n)) [5,5]\n-- Just [5,6]"
                            "import qualified Data.Key as K"
        , detail = "Traversal combines the effects in order and rebuilds the original keyed shape."
        }
    )
  , ( classEntry TraversableWithKey1
        [ Note ["NonEmpty"] "There is always a first position, with key 0."
        ] Documentation
        { operations = ["traverseWithKey1"]
        , description = "Traverse at least one keyed position with an Apply effect."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget keys" [ForAll ("f" :| [])] $
              method "traverseWithKey1" :@ (fn "const" :@ "f") =:= method "traverse1" :@ "f"
          ]
        , instances = []
        , example = Example "K.traverseWithKey1 (\\i n -> Just (n+i)) (5 :| [6])\n-- Just (5 :| [7])"
                            "import qualified Data.Key as K\nimport Data.List.NonEmpty (NonEmpty(..))"
        , detail = "The keyed and nonempty interfaces meet here. A traversal with no empty case can combine effects without pure."
        }
    )
  , ( classEntry FunctorWithIndex
        [ Note ["Int", "[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["imap"]
        , description = "Map values with an index determined by the container."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget indices" [ForAll ("f" :| [])] $
              method "imap" :@ (fn "const" :@ "f") =:= method "fmap" :@ "f"
          ]
        , instances = []
        , example = Example "imap (,) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import Data.Functor.WithIndex"
        , detail = "The functional dependency fixes one index type per functor. This is a distinct interface from Keyed in Data.Key."
        }
    )
  , ( classEntry FoldableWithIndex
        [ Note ["Int", "[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["ifoldMap"]
        , description = "Combine contributions that depend on each element’s index."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget indices" [ForAll ("f" :| [])] $
              method "ifoldMap" :@ (fn "const" :@ "f") =:= method "foldMap" :@ "f"
          ]
        , instances = []
        , example = Example "ifoldMap (\\i x -> [(i,x)]) \"ab\"\n-- [(0,'a'),(1,'b')]"
                            "import Data.Foldable.WithIndex"
        , detail = "Indexed folds expose the original position while accumulating a result."
        }
    )
  , ( classEntry TraversableWithIndex
        [ Note ["Int", "[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["itraverse"]
        , description = "Traverse an indexed shape and rebuild it inside an effect."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget indices" [ForAll ("f" :| [])] $
              method "itraverse" :@ (fn "const" :@ "f") =:= method "traverse" :@ "f"
          ]
        , instances = []
        , example = Example "itraverse (\\i a -> Just (i+a)) [8,8]\n-- Just [8,9]"
                            "import Data.Traversable.WithIndex"
        , detail = "Combining this traversal with filtering can change the shape of the result."
        }
    )
  , ( classEntry SemialignWithIndex
        [ Note ["Int", "[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["ialignWith"]
        , description = "Handle a union of shapes with access to the output position."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Index after aligning" [ForAll ("f" :| ["xs", "ys"])] $
              method "ialignWith" :@ "f" :@ "xs" :@ "ys" =:=
                method "imap" :@ "f" :@ (method "align" :@ "xs" :@ "ys")
          ]
        , instances = []
        , example = Example "ialignWith (,) [1,2] \"x\"\n-- [(0,These 1 'x'),(1,This 2)]"
                            "import Data.Semialign.Indexed"
        , detail = "The callback sees an index and a tag that distinguishes a left, right or shared contribution."
        }
    )
  , ( classEntry ZipWithIndex
        [ Note ["Int", "[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["izipWith"]
        , description = "Use an index to combine values in the overlap of two structures."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget indices" [ForAll ("f" :| [])] $
              method "izipWith" :@ (fn "const" :@ "f") =:= method "zipWith" :@ "f"
          ]
        , instances = []
        , example = Example "izipWith (\\i x y -> i+x+y) [1,2] [3,4]\n-- [4,7]"
                            "import Data.Semialign.Indexed"
        , detail = "The indexed analogue of Data.Zip.zipWith uses only positions shared by the two inputs."
        }
    )
  , ( classEntry RepeatWithIndex
        [ Note ["Int", "[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["irepeat"]
        , description = "Construct a full shape by computing a value at each index."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Constant" [ForAll ("a" :| [])] $
              method "irepeat" :@ (fn "const" :@ "a") =:= method "repeat" :@ "a"
          ]
        , instances = []
        , example = Example "take 4 (irepeat (\\i -> i*i))\n-- [0,1,4,9]"
                            "import Data.Semialign.Indexed"
        , detail = "For lists the function is evaluated at successive nonnegative integers. Consume a finite prefix."
        }
    )
  , ( classEntry Filterable
        [ Note ["[]"] "Keep the successful results in order."
        , Note ["Maybe"] "A successful input can still be dropped."
        ] Documentation
        { operations = ["mapMaybe"]
        , description = "Transform elements while allowing individual results to be discarded."
        , definition = ""
        , alternative = "Alternatively define `catMaybes`."
        , laws =
          [ Law "Identity" [] $ method "mapMaybe" :@ fn "Just" =:= fnId
          , Law "Composition" [ForAll ("g" :| ["f"])] $
              method "mapMaybe" :@ "g" .:. method "mapMaybe" :@ "f" =:=
                method "mapMaybe" :@ lam "x" (Ref (Qualified Monad ">>=") :@ ("f" :@ "x") :@ "g")
          ]
        , instances = []
        , example = Example "mapMaybe (\\n -> if even n then Just n else Nothing) [1..4]\n-- [2,4]"
                            "import Witherable"
        , detail = "Mapping alone preserves shape. A Filterable instance interprets Nothing as a missing output."
        }
    )
  , ( classEntry Witherable
        [ Note ["[]"] "Combine effects in list order and compact the results."
        ] Documentation
        { operations = ["wither"]
        , description = "Traverse with effects that also decide which results survive."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Traversal" [ForAll ("f" :| [])] $
              method "wither" :@ "f" =:= method "fmap" :@ method "catMaybes" .:. method "traverse" :@ "f"
          , Law "Identity" [] $
              method "wither" :@ (Ref (Qualified Applicative "pure") .:. fn "Just") =:=
                Ref (Qualified Applicative "pure")
          ]
        , instances = []
        , example = Example "wither (\\n -> Just (if odd n then Just n else Nothing)) [1..4]\n-- Just [1,3]"
                            "import Witherable"
        , detail = "The outer effect governs the traversal as a whole. The inner Maybe governs the fate of one element."
        }
    )
  , ( classEntry FilterableWithIndex
        [ Note ["Int", "[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["imapMaybe"]
        , description = "Let an element’s original index influence whether it survives."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Forget indices" [ForAll ("f" :| [])] $
              method "imapMaybe" :@ (fn "const" :@ "f") =:= method "mapMaybe" :@ "f"
          ]
        , instances = []
        , example = Example "imapMaybe (\\i x -> if even i then Just x else Nothing) \"abcd\"\n-- \"ac\""
                            "import Witherable"
        , detail = "Indices come from the input. Removing a list element can renumber later elements in the result."
        }
    )
  , ( classEntry WitherableWithIndex
        [ Note ["Int", "[]"] "Keys are zero-based Int positions."
        ] Documentation
        { operations = ["iwither"]
        , description = "Filter an indexed traversal inside an applicative effect."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Traversal" [ForAll ("f" :| [])] $
              method "iwither" :@ "f" =:= method "fmap" :@ method "catMaybes" .:. method "itraverse" :@ "f"
          ]
        , instances = []
        , example = Example "iwither (\\i c -> Just (if i == 1 then Nothing else Just c)) \"abc\"\n-- Just \"ac\""
                            "import Witherable"
        , detail = "The indexed traversal supplies positions. The filter can remove a value after the effect has run."
        }
    )
  , ( classEntry Distributive
        [ Note ["(->) a"] "Evaluate every function in the same environment."
        , Note ["Identity"] "Move the one available slot outside."
        ] Documentation
        { operations = ["distribute"]
        , description = "Move a functor of fixed-shape structures inside that shape."
        , definition = ""
        , alternative = "Alternatively define `collect`."
        , laws =
          [ Law "Identity" [] $
              method "distribute" .:. fn "Identity" =:= method "fmap" :@ fn "Identity"
          , Law "Collection" [ForAll ("f" :| [])] $
              method "collect" :@ "f" =:= method "distribute" .:. method "fmap" :@ "f"
          ]
        , instances = []
        , example = Example "distribute [(+1), (*2)] 3\n-- [4,6]"
                            "import Data.Distributive"
        , detail = "The moving context only needs Functor. Each position in the output can request the same position from every input."
        }
    )
  , ( classEntry Representable
        [ Note ["(->) a"] "The representation is r."
        , Note ["Identity"] "There is one position, indexed by ()."
        ] Documentation
        { operations = ["tabulate", "index"]
        , description = "Describe a functor as a table indexed by a fixed type."
        , definition = "  type Rep f"
        , alternative = ""
        , laws =
          [ Law "Tabulation" [] $ method "tabulate" .:. method "index" =:= fnId
          , Law "Indexing" [] $ method "index" .:. method "tabulate" =:= fnId
          ]
        , instances = []
        , example = Example "index (tabulate (+1) :: Int -> Int) 4\n-- 5"
                            "import Data.Functor.Rep"
        , detail = "The index selects an output. A representable functor can distribute by asking every table for the same key."
        }
    )
  , ( classEntry Adjunction
        [ Note ["(,) a", "(->) a"] "Pairing with an environment is left adjoint to reading it."
        ] Documentation
        { operations = ["unit", "counit"]
        , description = "Move a left adjoint from the input of a function to its right adjoint in the output."
        , definition = ""
        , alternative = "Alternatively define `leftAdjunct` and `rightAdjunct`."
        , laws =
          [ Law "Left triangle" [] $ method "counit" .:. method "fmap" :@ method "unit" =:= fnId
          , Law "Right triangle" [] $ method "fmap" :@ method "counit" .:. method "unit" =:= fnId
          ]
        , instances = []
        , example = Example "leftAdjunct (\\(r,x) -> r+x) 2 3\n-- 5"
                            "import Data.Functor.Adjunction"
        , detail = "The two constraints use different functors. The adjunction for products and functions gives currying with the arguments exchanged."
        }
    )
  , ( classEntry ContraRepresentable
        [ Note ["Predicate"] "The representation is Bool."
        , Note ["Op a"] "Each input produces a result of type r."
        ] Documentation
        { operations = ["tabulate", "index"]
        , description = "Represent a consumer by a function from its input to a fixed result."
        , definition = "  type Rep f"
        , alternative = ""
        , laws =
          [ Law "Tabulation" [] $ method "tabulate" .:. method "index" =:= fnId
          , Law "Indexing" [] $ method "index" .:. method "tabulate" =:= fnId
          ]
        , instances = []
        , example = Example "index (tabulate even :: Predicate Int) 4\n-- True"
                            "import Data.Functor.Contravariant (Predicate(..))\nimport Data.Functor.Contravariant.Rep"
        , detail = "In Data.Functor.Contravariant.Rep the varying argument is the input to the represented function. In Data.Functor.Rep it is the output."
        }
    )
  , ( classEntry ContraAdjunction
        [ Note ["Predicate", "Predicate"] "Transposition exchanges the arguments of a Boolean relation."
        ] Documentation
        { operations = ["unit", "counit"]
        , description = "Exchange the arguments of a relation expressed by two contravariant functors."
        , definition = ""
        , alternative = "Alternatively define `leftAdjunct` and `rightAdjunct`."
        , laws =
          [ Law "Round trip" [] $ method "rightAdjunct" .:. method "leftAdjunct" =:= fnId
          , Law "Reverse round trip" [] $ method "leftAdjunct" .:. method "rightAdjunct" =:= fnId
          ]
        , instances = []
        , example = Example "getPredicate (leftAdjunct (\\b -> Predicate (\\a -> a < b)) 2) 3\n-- True"
                            "import Data.Functor.Contravariant (Predicate(..))\nimport Data.Functor.Contravariant.Adjunction"
        , detail = "Both arrows introduce nested consumers. Here Representable is the contravariant class."
        }
    )
  , ( classEntry ComonadApply
        [ Note ["Identity"] "Apply the single function to the single argument."
        ] Documentation
        { operations = ["<@>"]
        , description = "Apply contextual functions to contextual arguments while respecting extraction."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Extraction" [ForAll ("fs" :| ["xs"])] $
              method "extract" :@ (method "<@>" :@ "fs" :@ "xs") =:=
                method "extract" :@ "fs" :@ (method "extract" :@ "xs")
          ]
        , instances = []
        , example = Example "Identity (+1) <@> Identity 3\n-- Identity 4"
                            "import Control.Comonad\nimport Data.Functor.Identity (Identity(..))"
        , detail = "The direct parent is Comonad. An optional application interface is useful even without a way to construct arbitrary contexts."
        }
    )
  , ( classEntry ComonadEnv
        [ Note ["a", "(,) a"] "The first component is the environment."
        ] Documentation
        { operations = ["ask"]
        , description = "Read a fixed environment accompanying the current value."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Stable environment" [ForAll ("f" :| ["w"])] $
              method "ask" :@ (method "fmap" :@ "f" :@ "w") =:= method "ask" :@ "w"
          ]
        , instances = []
        , example = Example "ask (\"en\", 7)\n-- \"en\""
                            "import Control.Comonad.Env.Class"
        , detail = "For a pair, extract reads the second component. Mapping over a value leaves the environment in place."
        }
    )
  , ( classEntry ComonadStore
        [ Note ["a", "Control.Comonad.Trans.Store.StoreT a b"] "Store s — A lookup function paired with the current position."
        ] Documentation
        { operations = ["pos", "peek"]
        , description = "Inspect a value at a position while retaining the current focus."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Current position" [ForAll ("w" :| [])] $
              method "peek" :@ (method "pos" :@ "w") :@ "w" =:= method "extract" :@ "w"
          , Law "After moving" [ForAll ("s" :| ["w"])] $
              method "pos" :@ (method "seek" :@ "s" :@ "w") =:= "s"
          ]
        , instances = []
        , example = Example "let w = store (\\n -> n*n) 2\n(pos w, peek 3 w)\n-- (2,9)"
                            "import Control.Comonad.Store (store, peek, pos)"
        , detail = "A peek leaves the focus untouched. A seek returns a context focused on the new position."
        }
    )
  , ( classEntry ComonadTraced
        [ Note ["a", "(->) a"] "A monoid supplies the origin and combines displacements."
        ] Documentation
        { operations = ["trace"]
        , description = "Observe a context after a relative displacement."
        , definition = ""
        , alternative = ""
        , laws =
          [ Law "Zero displacement for a monoid" [ForAll ("w" :| [])] $
              method "trace" :@ Ref (Qualified Monoid "mempty") :@ "w" =:= method "extract" :@ "w"
          ]
        , instances = []
        , example = Example "trace \"abc\" length\n-- 3"
                            "import Control.Comonad.Traced.Class"
        , detail = "For functions out of a monoid, tracing amounts to evaluation. The monoid identity is the observation point for extract."
        }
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
