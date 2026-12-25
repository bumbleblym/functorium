{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Canonical definitions, laws, instances, links and comparison notes.
module Functorium.Catalogue (catalogue) where

import Data.List.NonEmpty (NonEmpty (..))
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Data.Map.Strict as Map
import Functorium.Declarations (packageVersions)
import Functorium.Model
import qualified Functorium.Atlas as A
import Functorium.ClassEntry (Note (..), classEntry, Statement, Reference (..), method, fnId, fn, lam, (.:.), (=:=), resolveLaw, resolveLaws)
import qualified Functorium.Functors as Functors

infixl 4 `mappedOver`, <.>
infixr 5 >.>
mappedOver, (<.>), (>.>) :: Expr Reference -> Expr Reference -> Expr Reference
f `mappedOver` x = fn QMap :@ f :@ x
u <.> v = method "<.>" :@ u :@ v
x >.> y = fn QThen :@ x :@ y

-- Non-recursive definitions shared by the laws that use them.
bothWith, routeWith, noneWith :: Text -> Premise Reference
bothWith m = Define "both" (method m :@ lam "a" (fn QPair :@ "a" :@ "a"))
routeWith m = Define "route" (method m :@ fnId)
noneWith m = Define "none" (method m :@ fnId)

pairPattern :: Pattern Reference -> Pattern Reference -> Pattern Reference
pairPattern p q = Match (Function QPair) [p,q]

assoc, unassoc, assocSum :: Premise Reference
assoc = Define "assoc" (lam (pairPattern (pairPattern "a" "b") "c")
  (fn QPair :@ "a" :@ (fn QPair :@ "b" :@ "c")))
unassoc = Define "unassoc" (lam (pairPattern "a" (pairPattern "b" "c"))
  (fn QPair :@ (fn QPair :@ "a" :@ "b") :@ "c"))
assocSum = Define "assocSum" (fn QEither :@
  (fn QEither :@ fn QLeft :@ (fn QRight .:. fn QLeft)) :@ (fn QRight .:. fn QRight))

-- Resolve each shared law in the class linked to its own presentation.
pairLaws, choiceLaws :: [Statement]
pairLaws =
  [ Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
      method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (Ref (Presented "pair") :@ "x" :@ "y") =:=
        Ref (Presented "pair") :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
  , Law "Associativity" [ForAll ("x" :| ["y", "z"]), assoc] $
      method "fmap" :@ Ref (LocalName "assoc") :@ (Ref (Presented "pair") :@ (Ref (Presented "pair") :@ "x" :@ "y") :@ "z") =:=
        Ref (Presented "pair") :@ "x" :@ (Ref (Presented "pair") :@ "y" :@ "z")
  ]
choiceLaws =
  [ Law "Associativity" [ForAll ("u" :| ["v", "w"])] $
      method "<!>" :@ (method "<!>" :@ "u" :@ "v") :@ "w" =:=
        method "<!>" :@ "u" :@ (method "<!>" :@ "v" :@ "w")
  , Law "Naturality" [ForAll ("f" :| ["u", "v"])] $
      "f" `mappedOver` method "<!>" :@ "u" :@ "v" =:=
        method "<!>" :@ ("f" `mappedOver` "u") :@ ("f" `mappedOver` "v")
  ]

-- A presentation has no GHC methods of its own. Its correspondence
-- supplies the class scope even if the source is a paper.
presentation :: PresentationId -> Source -> DocumentationFor Statement -> (ConceptId,Concept)
presentation form src doc =
  case [c | Equivalence c f _ <- relationships catalogue, f == form] of
    [cls] -> (Form form, Presentation src (resolveLaws cls (operations doc) doc))
    _ -> error ("expected one class for " ++ show form)

-- | The versioned collection consumed by the web application.
transformationSets :: [LawSet]
transformationSets = either (error . Text.unpack) id $ validateLawSets
  [ declare ApplicativeTransformation Applicative "<*>" [preservesPure]
  , declare ApplyTransformation Apply "<.>" []
  ]
  where
    declare key owner op extra = LawSet key $ either (error . Text.unpack) id $
      traverse (resolveLaw owner []) (naturality :| (application op : extra))
    naturality = Law "Naturality" [ForAll ("h" :| ["f","x"])] $
      "h" :@ (method "fmap" :@ "f" :@ "x") =:= method "fmap" :@ "f" :@ ("h" :@ "x")
    application op = Law "Preserves application" [ForAll ("h" :| ["u","v"])] $
      "h" :@ (method op :@ "u" :@ "v") =:= method op :@ ("h" :@ "u") :@ ("h" :@ "v")
    preservesPure = Law "Preserves pure" [ForAll ("h" :| ["x"])] $
      "h" :@ (method "pure" :@ "x") =:= method "pure" :@ "x"

catalogue :: Catalogue
catalogue = Catalogue
  { atlas = A.atlas (concepts catalogue)
  , lawSets = transformationSets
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
            [ Law "Identity" [ForAll ("x" :| [])] $ method "fmap" :@ fnId :@ "x" =:= "x"
            , Law "Composition" [ForAll ("g" :| ["f", "x"])] $
                method "fmap" :@ ("g" .:. "f") :@ "x" =:= method "fmap" :@ "g" :@ (method "fmap" :@ "f" :@ "x")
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
            [ Law "Composition" [ForAll ("u" :| ["v", "w"])] $
                fn QDot `mappedOver` "u" <.> "v" <.> "w" =:= "u" <.> ("v" <.> "w")
            , Law "Map the argument" [ForAll ("x" :| ["f", "y"])] $
                "x" <.> ("f" `mappedOver` "y") =:= lam "arg" (fn QDot :@ "arg" :@ "f") `mappedOver` "x" <.> "y"
            , Law "Map the result" [ForAll ("f" :| ["x", "y"])] $
                "f" `mappedOver` ("x" <.> "y") =:= fn QDot :@ "f" `mappedOver` "x" <.> "y"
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
            [ Law "Identity" [ForAll ("v" :| [])] $
                method "<*>" :@ (method "pure" :@ fnId) :@ "v" =:= "v"
            , Law "Composition" [ForAll ("u" :| ["v", "w"])] $
                method "<*>" :@ (method "<*>" :@ (method "<*>" :@ (method "pure" :@ fn QDot) :@ "u") :@ "v") :@ "w" =:=
                  method "<*>" :@ "u" :@ (method "<*>" :@ "v" :@ "w")
            , Law "Homomorphism" [ForAll ("f" :| ["x"])] $
                method "<*>" :@ (method "pure" :@ "f") :@ (method "pure" :@ "x") =:= method "pure" :@ ("f" :@ "x")
            , Law "Interchange" [ForAll ("u" :| ["y"])] $
                method "<*>" :@ "u" :@ (method "pure" :@ "y") =:=
                  method "<*>" :@ (method "pure" :@ lam "arg" (fn QDollar :@ "arg" :@ "y")) :@ "u"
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
            [ Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
                method "<!>" :@ (method "<!>" :@ "x" :@ "y") :@ "z" =:=
                  method "<!>" :@ "x" :@ (method "<!>" :@ "y" :@ "z")
            , Law "Mapping preserves choice" [ForAll ("f" :| ["x", "y"])] $
                "f" `mappedOver` method "<!>" :@ "x" :@ "y" =:=
                  method "<!>" :@ ("f" `mappedOver` "x") :@ ("f" `mappedOver` "y")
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
            [ Law "Left identity" [ForAll ("x" :| [])] $
                method "<!>" :@ method "zero" :@ "x" =:= "x"
            , Law "Right identity" [ForAll ("x" :| [])] $
                method "<!>" :@ "x" :@ method "zero" =:= "x"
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
            [ Law "Associativity" [ForAll ("m" :| ["f", "g"])] $
                method ">>-" :@ (method ">>-" :@ "m" :@ "f") :@ "g" =:=
                  method ">>-" :@ "m" :@ lam "x" (method ">>-" :@ ("f" :@ "x") :@ "g")
            , Law "Flattening" [] $
                method "join" .:. method "join" =:= method "join" .:. method "fmap" :@ method "join"
            , Law "Agreement with Apply" [ForAll ("u" :| ["v"])] $
                "u" <.> "v" =:= method ">>-" :@ "u" :@ lam "f" (method "fmap" :@ "f" :@ "v")
            , Law "Agreement with join" [ForAll ("m" :| ["f"])] $
                method ">>-" :@ "m" :@ "f" =:= method "join" :@ (method "fmap" :@ "f" :@ "m")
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
            [ Law "Left identity" [ForAll ("a" :| ["k"])] $
                method ">>=" :@ (method "pure" :@ "a") :@ "k" =:= "k" :@ "a"
            , Law "Right identity" [ForAll ("m" :| [])] $
                method ">>=" :@ "m" :@ method "pure" =:= "m"
            , Law "Associativity" [ForAll ("m" :| ["f", "g"])] $
                method ">>=" :@ (method ">>=" :@ "m" :@ "f") :@ "g" =:=
                  method ">>=" :@ "m" :@ lam "x" (method ">>=" :@ ("f" :@ "x") :@ "g")
            , Law "Applicative coherence" [ForAll ("u" :| ["v"])] $
                method "<*>" :@ "u" :@ "v" =:= method ">>=" :@ "u" :@ lam "f" (method "fmap" :@ "f" :@ "v")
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
            [ Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
                method "<|>" :@ (method "<|>" :@ "x" :@ "y") :@ "z" =:=
                  method "<|>" :@ "x" :@ (method "<|>" :@ "y" :@ "z")
            , Law "Left identity" [ForAll ("x" :| [])] $
                method "<|>" :@ method "empty" :@ "x" =:= "x"
            , Law "Right identity" [ForAll ("x" :| [])] $
                method "<|>" :@ "x" :@ method "empty" =:= "x"
            , Law "Repetition (least solutions) · some" [ForAll ("v" :| [])] $
                method "some" :@ "v" =:= method "<*>" :@ (fn QCons `mappedOver` "v") :@ (method "many" :@ "v")
            , Law "Repetition (least solutions) · many" [ForAll ("v" :| [])] $
                method "many" :@ "v" =:= method "<|>" :@ (method "some" :@ "v") :@ (method "pure" :@ fn QNil)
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
            [ Law "Left zero" [ForAll ("k" :| [])] $
                method ">>=" :@ method "mzero" :@ "k" =:= method "mzero"
            , Law "Right zero (documented expectation)" [ForAll ("v" :| [])] $
                method ">>" :@ "v" :@ method "mzero" =:= method "mzero"
            , Law "Monoid identity" [ForAll ("m" :| [])] $
                Conclusion (method "mplus" :@ method "mzero" :@ "m") "m" [method "mplus" :@ "m" :@ method "mzero"]
            , Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
                method "mplus" :@ (method "mplus" :@ "x" :@ "y") :@ "z" =:=
                  method "mplus" :@ "x" :@ (method "mplus" :@ "y" :@ "z")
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
            [ Law "Left zero" [ForAll ("msg" :| ["k"])] $
                method ">>=" :@ (method "fail" :@ "msg") :@ "k" =:= method "fail" :@ "msg"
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
            [ Law "Purity" [ForAll ("h" :| [])] $
                method "mfix" :@ (method "pure" .:. "h") =:= method "pure" :@ (fn QFix :@ "h")
            , Law "Left shrinking" [ForAll ("a" :| ["f"])] $
                method "mfix" :@ lam "x" (method ">>=" :@ "a" :@ lam "y" ("f" :@ "x" :@ "y")) =:=
                  method ">>=" :@ "a" :@ lam "y" (method "mfix" :@ lam "x" ("f" :@ "x" :@ "y"))
            , Law "Sliding (strict h)" [ForAll ("h" :| ["f"]), Strict "h"] $
                method "mfix" :@ (method "fmap" :@ "h" .:. "f") =:=
                  method "fmap" :@ "h" :@ (method "mfix" :@ ("f" .:. "h"))
            , Law "Nesting" [ForAll ("f" :| [])] $
                method "mfix" :@ lam "x" (method "mfix" :@ lam "y" ("f" :@ "x" :@ "y")) =:=
                  method "mfix" :@ lam "x" ("f" :@ "x" :@ "x")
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
            [ Law "Naturality" [ForAll ("f" :| ["g", "x", "y"])] $
                method "fmap" :@ (fn QBoth :@ "f" :@ "g") :@ (method "mzip" :@ "x" :@ "y") =:=
                  method "mzip" :@ (method "fmap" :@ "f" :@ "x") :@ (method "fmap" :@ "g" :@ "y")
            , Law "Information preservation" [ForAll ("x" :| ["y"]), Assuming (method "<$" :@ fn QUnit :@ "x") (method "<$" :@ fn QUnit :@ "y")] $
                method "munzip" :@ (method "mzip" :@ "x" :@ "y") =:= fn QPair :@ "x" :@ "y"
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
            [ Law "Associativity" [ForAll ("x" :| ["y", "z"])] $
                method "<>" :@ (method "<>" :@ "x" :@ "y") :@ "z" =:=
                  method "<>" :@ "x" :@ (method "<>" :@ "y" :@ "z")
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
            [ Law "Left identity" [ForAll ("x" :| [])] $
                method "<>" :@ method "mempty" :@ "x" =:= "x"
            , Law "Right identity" [ForAll ("x" :| [])] $
                method "<>" :@ "x" :@ method "mempty" =:= "x"
            , Law "Concatenation" [ForAll ("xs" :| [])] $
                method "mconcat" :@ "xs" =:=
                  Ref (Qualified Foldable "foldr") :@ method "<>" :@ method "mempty" :@ "xs"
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
          , laws = pairLaws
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
          , laws = pairLaws ++
            [ Law "Left unit" [ForAll ("x" :| [])] $
                method "fmap" :@ fn QSnd :@ (Ref (Presented "pair") :@ Ref (Presented "unit") :@ "x") =:= "x"
            , Law "Right unit" [ForAll ("x" :| [])] $
                method "fmap" :@ fn QFst :@ (Ref (Presented "pair") :@ "x" :@ Ref (Presented "unit")) =:= "x"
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
          , laws = choiceLaws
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
          , laws = choiceLaws ++
            [ Law "Left unit" [ForAll ("v" :| [])] $
                method "fmap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ (Ref (Presented "branch") :@ Ref (Presented "none") :@ "v") =:=
                  "v"
            , Law "Right unit" [ForAll ("v" :| [])] $
                method "fmap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ (Ref (Presented "branch") :@ "v" :@ Ref (Presented "none")) =:=
                  "v"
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
            [ Law "Associativity" [] $
                method "join" .:. method "join" =:= method "join" .:. method "fmap" :@ method "join"
            , Law "Naturality" [ForAll ("f" :| [])] $
                method "fmap" :@ "f" .:. method "join" =:=
                  method "join" .:. method "fmap" :@ (method "fmap" :@ "f")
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
            [ Law "Associativity" [] $
                Ref (Presented "join") .:. Ref (Presented "join") =:=
                  Ref (Presented "join") .:. method "fmap" :@ Ref (Presented "join")
            , Law "Left unit" [] $ Ref (Presented "join") .:. method "pure" =:= fnId
            , Law "Right unit" [] $
                Ref (Presented "join") .:. method "fmap" :@ method "pure" =:= fnId
            , Law "Naturality" [ForAll ("f" :| [])] $
                method "fmap" :@ "f" .:. Ref (Presented "join") =:=
                  Ref (Presented "join") .:. method "fmap" :@ (method "fmap" :@ "f")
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
            [ Law "Right fold" [ForAll ("f" :| ["z", "t"])] $
                method "foldr" :@ "f" :@ "z" :@ "t" =:=
                  fn QAppEndo :@ (method "foldMap" :@ (fn QEndo .:. "f") :@ "t") :@ "z"
            , Law "Left fold" [ForAll ("f" :| ["z", "t"])] $
                method "foldl" :@ "f" :@ "z" :@ "t" =:=
                  fn QAppEndo :@ (fn QGetDual :@ (method "foldMap" :@ (fn QDual .:. fn QEndo .:. fn QFlip :@ "f") :@ "t")) :@ "z"
            , Law "Consistency" [ForAll ("t" :| [])] $
                method "fold" :@ "t" =:= method "foldMap" :@ fnId :@ "t"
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
            [ Law "Consistency for monoids" [ForAll ("f" :| ["t"])] $
                method "foldMap1" :@ "f" :@ "t" =:= method "foldMap" :@ "f" :@ "t"
            , Law "Reduction" [ForAll ("t" :| [])] $
                method "fold1" :@ "t" =:= method "foldMap1" :@ fnId :@ "t"
            , Law "Order" [ForAll ("f" :| ["t"])] $
                method "foldMap1" :@ "f" :@ "t" =:=
                  Ref (Qualified Semigroup "sconcat") :@ (Ref (Qualified Functor "fmap") :@ "f" :@ (method "toNonEmpty" :@ "t"))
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
            [ Law "Identity" [] $ method "traverse" :@ fn QIdentity =:= fn QIdentity
            , Law "Composition" [ForAll ("g" :| ["f"])] $
                method "traverse" :@ (fn QCompose .:. method "fmap" :@ "g" .:. "f") =:=
                  fn QCompose .:. method "fmap" :@ (method "traverse" :@ "g") .:. method "traverse" :@ "f"
            , Law "Naturality" [ForAll ("h" :| ["f"]), Transformation ApplicativeTransformation "h"] $
                "h" .:. method "traverse" :@ "f" =:= method "traverse" :@ ("h" .:. "f")
            , Law "Coherence · fmap" [] $ method "fmap" =:= fn QFmapDefault
            , Law "Coherence · foldMap" [] $ method "foldMap" =:= fn QFoldMapDefault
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
            [ Law "Identity" [] $ method "traverse1" :@ fn QIdentity =:= fn QIdentity
            , Law "Naturality for Apply transformations" [ForAll ("h" :| ["f"]), Transformation ApplyTransformation "h"] $
                "h" .:. method "traverse1" :@ "f" =:= method "traverse1" :@ ("h" .:. "f")
            , Law "Agreement for compatible effects" [ForAll ("f" :| ["t"])] $
                method "traverse1" :@ "f" :@ "t" =:= method "traverse" :@ "f" :@ "t"
            , Law "Composition" [ForAll ("g" :| ["f"])] $
                method "traverse1" :@ (fn QCompose .:. method "fmap" :@ "g" .:. "f") =:=
                  fn QCompose .:. method "fmap" :@ (method "traverse1" :@ "g") .:. method "traverse1" :@ "f"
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
            [ Law "Identity" [] $ method "bimap" :@ fnId :@ fnId =:= fnId
            , Law "Composition" [ForAll ("f" :| ["g", "h", "i"])] $
                method "bimap" :@ ("f" .:. "g") :@ ("h" .:. "i") =:=
                  method "bimap" :@ "f" :@ "h" .:. method "bimap" :@ "g" :@ "i"
            , Law "Superclass coherence" [] $ method "second" =:= Ref (Qualified Functor "fmap")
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
            [ Law "Reduction" [] $ method "bifold" =:= method "bifoldMap" :@ fnId :@ fnId
            , Law "Right fold" [ForAll ("f" :| ["g"])] $
                method "bifoldMap" :@ "f" :@ "g" =:=
                  method "bifoldr" :@ (Ref (Qualified Semigroup "<>") .:. "f") :@ (Ref (Qualified Semigroup "<>") .:. "g") :@ Ref (Qualified Monoid "mempty")
            , Law "With Bifunctor" [ForAll ("f" :| ["g"])] $
                method "bifoldMap" :@ "f" :@ "g" =:=
                  method "bifold" .:. Ref (Qualified Bifunctor "bimap") :@ "f" :@ "g"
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
            [ Law "Identity" [] $
                method "bitraverse" :@ fn QIdentity :@ fn QIdentity =:= fn QIdentity
            , Law "Naturality for applicative transformations" [ForAll ("h" :| ["f", "g"]), Transformation ApplicativeTransformation "h"] $
                "h" .:. method "bitraverse" :@ "f" :@ "g" =:=
                  method "bitraverse" :@ ("h" .:. "f") :@ ("h" .:. "g")
            , Law "Composition" [ForAll ("h" :| ["f", "k", "g"])] $
                method "bitraverse" :@ (fn QCompose .:. Ref (Qualified Functor "fmap") :@ "h" .:. "f") :@ (fn QCompose .:. Ref (Qualified Functor "fmap") :@ "k" .:. "g") =:=
                  fn QCompose .:. Ref (Qualified Functor "fmap") :@ (method "bitraverse" :@ "h" :@ "k") .:. method "bitraverse" :@ "f" :@ "g"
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
            [ Law "Coassociativity" [] $
                method "duplicated" .:. method "duplicated" =:=
                  method "fmap" :@ method "duplicated" .:. method "duplicated"
            , Law "Extension" [ForAll ("f" :| ["g"])] $
                method "extended" :@ "f" .:. method "extended" :@ "g" =:=
                  method "extended" :@ ("f" .:. method "extended" :@ "g")
            , Law "Coherence · extended" [ForAll ("f" :| [])] $
                method "extended" :@ "f" =:= method "fmap" :@ "f" .:. method "duplicated"
            , Law "Coherence · duplicated" [] $ method "duplicated" =:= method "extended" :@ fnId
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
            [ Law "Left counit" [] $ method "extract" .:. method "duplicate" =:= fnId
            , Law "Right counit" [] $
                method "fmap" :@ method "extract" .:. method "duplicate" =:= fnId
            , Law "Coassociativity" [] $
                method "duplicate" .:. method "duplicate" =:=
                  method "fmap" :@ method "duplicate" .:. method "duplicate"
            , Law "Coherence" [ForAll ("f" :| [])] $
                method "extend" :@ "f" =:= method "fmap" :@ "f" .:. method "duplicate"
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
            [ Law "Associativity" [ForAll ("h" :| ["g", "f"])] $
                method "o" :@ "h" :@ (method "o" :@ "g" :@ "f") =:=
                  method "o" :@ (method "o" :@ "h" :@ "g") :@ "f"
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
            [ Law "Associativity" [ForAll ("h" :| ["g", "f"])] $
                method "." :@ "h" :@ (method "." :@ "g" :@ "f") =:=
                  method "." :@ (method "." :@ "h" :@ "g") :@ "f"
            , Law "Left identity" [ForAll ("f" :| [])] $ method "." :@ method "id" :@ "f" =:= "f"
            , Law "Right identity" [ForAll ("f" :| [])] $ method "." :@ "f" :@ method "id" =:= "f"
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
            [ Law "Identity" [] $ method "arr" :@ fnId =:= method "id"
            , Law "Composition" [ForAll ("f" :| ["g"])] $
                method "arr" :@ ("f" >.> "g") =:= method "arr" :@ "f" >.> method "arr" :@ "g"
            , Law "Lifting" [ForAll ("f" :| [])] $
                method "first" :@ (method "arr" :@ "f") =:= method "arr" :@ (fn QFirst :@ "f")
            , Law "Sequencing" [ForAll ("f" :| ["g"])] $
                method "first" :@ ("f" >.> "g") =:= method "first" :@ "f" >.> method "first" :@ "g"
            , Law "Projection" [ForAll ("f" :| [])] $
                method "first" :@ "f" >.> method "arr" :@ fn QFst =:= method "arr" :@ fn QFst >.> "f"
            , Law "Independence" [ForAll ("f" :| ["g"])] $
                method "first" :@ "f" >.> method "arr" :@ (fn QBoth :@ fnId :@ "g") =:=
                  method "arr" :@ (fn QBoth :@ fnId :@ "g") >.> method "first" :@ "f"
            , Law "Reassociation" [ForAll ("f" :| []), assoc] $
                method "first" :@ (method "first" :@ "f") >.> method "arr" :@ Ref (LocalName "assoc") =:=
                  method "arr" :@ Ref (LocalName "assoc") >.> method "first" :@ "f"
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
            [ Law "Lifting" [ForAll ("f" :| [])] $
                method "left" :@ (method "arr" :@ "f") =:= method "arr" :@ (fn QLeftArrow :@ "f")
            , Law "Sequencing" [ForAll ("f" :| ["g"])] $
                method "left" :@ ("f" >.> "g") =:= method "left" :@ "f" >.> method "left" :@ "g"
            , Law "Injection" [ForAll ("f" :| [])] $
                "f" >.> method "arr" :@ fn QLeft =:= method "arr" :@ fn QLeft >.> method "left" :@ "f"
            , Law "Independence" [ForAll ("f" :| ["g"])] $
                method "left" :@ "f" >.> method "arr" :@ (fn QSplit :@ fnId :@ "g") =:=
                  method "arr" :@ (fn QSplit :@ fnId :@ "g") >.> method "left" :@ "f"
            , Law "Reassociation" [ForAll ("f" :| []), assocSum] $
                method "left" :@ (method "left" :@ "f") >.> method "arr" :@ Ref (LocalName "assocSum") =:=
                  method "arr" :@ Ref (LocalName "assocSum") >.> method "left" :@ "f"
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
            [ Law "Evaluation" [] $
                method "first" :@ (method "arr" :@ lam "x" (method "arr" :@ lam "y" (fn QPair :@ "x" :@ "y"))) >.> method "app" =:=
                  method "id"
            , Law "Input composition" [ForAll ("g" :| [])] $
                method "first" :@ (method "arr" :@ (fn QThen :@ "g")) >.> method "app" =:=
                  method "second" :@ "g" >.> method "app"
            , Law "Output composition" [ForAll ("h" :| [])] $
                method "first" :@ (method "arr" :@ lam "arg" (fn QThen :@ "arg" :@ "h")) >.> method "app" =:=
                  method "app" >.> "h"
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
            [ Law "Extension" [ForAll ("f" :| [])] $
                method "loop" :@ (method "arr" :@ "f") =:=
                  method "arr" :@ lam "b" (fn QFst :@ (fn QFix :@ lam (Lazy (pairPattern Wildcard "d")) ("f" :@ (fn QPair :@ "b" :@ "d"))))
            , Law "Left tightening" [ForAll ("h" :| ["f"])] $
                method "loop" :@ (method "first" :@ "h" >.> "f") =:= "h" >.> method "loop" :@ "f"
            , Law "Right tightening" [ForAll ("f" :| ["h"])] $
                method "loop" :@ ("f" >.> method "first" :@ "h") =:= method "loop" :@ "f" >.> "h"
            , Law "Sliding" [ForAll ("f" :| ["k"])] $
                method "loop" :@ ("f" >.> method "arr" :@ (fn QBoth :@ fnId :@ "k")) =:=
                  method "loop" :@ (method "arr" :@ (fn QBoth :@ fnId :@ "k") >.> "f")
            , Law "Vanishing" [ForAll ("f" :| []), unassoc, assoc] $
                method "loop" :@ (method "loop" :@ "f") =:=
                  method "loop" :@ (method "arr" :@ Ref (LocalName "unassoc") >.> "f" >.> method "arr" :@ Ref (LocalName "assoc"))
            , Law "Superposing" [ForAll ("f" :| []), assoc, unassoc] $
                method "second" :@ (method "loop" :@ "f") =:=
                  method "loop" :@ (method "arr" :@ Ref (LocalName "assoc") >.> method "second" :@ "f" >.> method "arr" :@ Ref (LocalName "unassoc"))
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
            [ Law "When ArrowPlus is present · left" [ForAll ("f" :| [])] $
                Ref (Qualified ArrowPlus "<+>") :@ method "zeroArrow" :@ "f" =:= "f"
            , Law "When ArrowPlus is present · right" [ForAll ("f" :| [])] $
                Ref (Qualified ArrowPlus "<+>") :@ "f" :@ method "zeroArrow" =:= "f"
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
            [ Law "Associativity" [ForAll ("f" :| ["g", "h"])] $
                method "<+>" :@ (method "<+>" :@ "f" :@ "g") :@ "h" =:=
                  method "<+>" :@ "f" :@ (method "<+>" :@ "g" :@ "h")
            , Law "Identity" [ForAll ("f" :| [])] $
                Conclusion (method "<+>" :@ method "zeroArrow" :@ "f") "f" [method "<+>" :@ "f" :@ method "zeroArrow"]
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
            [ Law "Identity" [] $ method "contramap" :@ fnId =:= fnId
            , Law "Composition" [ForAll ("g" :| ["f"])] $
                method "contramap" :@ ("g" .:. "f") =:= method "contramap" :@ "f" .:. method "contramap" :@ "g"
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
            [ Law "Associativity of splitting" [ForAll ("x" :| ["y", "z"]), bothWith "divise"] $
                Ref (LocalName "both") :@ (Ref (LocalName "both") :@ "x" :@ "y") :@ "z" =:=
                  Ref (LocalName "both") :@ "x" :@ (Ref (LocalName "both") :@ "y" :@ "z")
            , Law "With compatible Divisible" [] $
                method "divise" =:= Ref (Qualified Divisible "divide")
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
            [ Law "Associativity of splitting" [ForAll ("x" :| ["y", "z"]), bothWith "divide"] $
                Ref (LocalName "both") :@ (Ref (LocalName "both") :@ "x" :@ "y") :@ "z" =:=
                  Ref (LocalName "both") :@ "x" :@ (Ref (LocalName "both") :@ "y" :@ "z")
            , Law "Left unit" [ForAll ("x" :| []), bothWith "divide"] $
                Ref (LocalName "both") :@ method "conquer" :@ "x" =:= "x"
            , Law "Right unit" [ForAll ("x" :| []), bothWith "divide"] $
                Ref (LocalName "both") :@ "x" :@ method "conquer" =:= "x"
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
            [ Law "Reassociation" [ForAll ("x" :| ["y", "z"]), routeWith "decide", assocSum] $
                Ref (LocalName "route") :@ (Ref (LocalName "route") :@ "x" :@ "y") :@ "z" =:=
                  method "contramap" :@ Ref (LocalName "assocSum") :@ (Ref (LocalName "route") :@ "x" :@ (Ref (LocalName "route") :@ "y" :@ "z"))
            , Law "With compatible Decidable" [] $
                method "decide" =:= Ref (Qualified Decidable "choose")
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
            [ Law "Left unit" [ForAll ("x" :| []), routeWith "decide", noneWith "conclude"] $
                Ref (LocalName "route") :@ Ref (LocalName "none") :@ "x" =:=
                  method "contramap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ "x"
            , Law "Right unit" [ForAll ("x" :| []), routeWith "decide", noneWith "conclude"] $
                Ref (LocalName "route") :@ "x" :@ Ref (LocalName "none") =:=
                  method "contramap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ "x"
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
            [ Law "Reassociation" [ForAll ("x" :| ["y", "z"]), routeWith "choose", assocSum] $
                Ref (LocalName "route") :@ (Ref (LocalName "route") :@ "x" :@ "y") :@ "z" =:=
                  method "contramap" :@ Ref (LocalName "assocSum") :@ (Ref (LocalName "route") :@ "x" :@ (Ref (LocalName "route") :@ "y" :@ "z"))
            , Law "Left unit" [ForAll ("x" :| []), routeWith "choose", noneWith "lose"] $
                Ref (LocalName "route") :@ Ref (LocalName "none") :@ "x" =:=
                  method "contramap" :@ (fn QEither :@ fn QAbsurd :@ fnId) :@ "x"
            , Law "Right unit" [ForAll ("x" :| []), routeWith "choose", noneWith "lose"] $
                Ref (LocalName "route") :@ "x" :@ Ref (LocalName "none") =:=
                  method "contramap" :@ (fn QEither :@ fnId :@ fn QAbsurd) :@ "x"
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
            [ Law "Identity" [] $ method "dimap" :@ fnId :@ fnId =:= fnId
            , Law "Composition" [ForAll ("f" :| ["g", "h", "i"])] $
                method "dimap" :@ ("f" .:. "g") :@ ("h" .:. "i") =:=
                  method "dimap" :@ "g" :@ "h" .:. method "dimap" :@ "f" :@ "i"
            , Law "Coherence" [ForAll ("f" :| ["g"])] $
                method "dimap" :@ "f" :@ "g" =:= method "lmap" :@ "f" .:. method "rmap" :@ "g"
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
