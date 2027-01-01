{-# LANGUAGE OverloadedStrings, TemplateHaskell #-}
module Main where
import qualified Data.Map.Strict as Map
import qualified Data.Sequence.Internal as Exposed
import qualified Functorium.Ty as T
import qualified Functorium.Identifiers as I
import Functorium.Constructors (reifiedConstructor)
import Functorium.Reification (validClosure, exposedClass, valueHome)
import qualified Language.Haskell.TH as TH
import Language.Haskell.TH.Syntax (mkNameG_tc)
import qualified Functorium.Experiments as E
import Control.Monad (unless, forM_)
import Data.Coerce (Coercible)
import Data.Functor.Identity (Identity(..))
import Data.Functor.Compose (Compose(..))
import Data.Functor.Const (Const (..))
import qualified Functorium.Constructions as C
import Data.List (nub, transpose)
import qualified Data.Text as Text
import Functorium.Declarations
import Functorium.ProposalEvidence
import qualified Functorium.Slots as S

main :: IO ()
main = do
  -- No other import can supply the quoted constructor or function.
  -- Resolve both namespaces against an exposed module with a name
  -- that the old spelling filter discarded before asking GHC.
  $(do
      forM_ ['Exposed.One, 'Exposed.empty] $ \n -> do
        Just unit <- pure (TH.namePackage n)
        home <- valueHome (Map.singleton unit "containers")
          [("containers","Data.Sequence.Internal","Exposed")] n
        unless (home == "Data.Sequence.Internal") (fail ("Wrong public export for " ++ show n))
      [| pure () |])
  -- The opaque installed ID is unrelated to the package name. A
  -- package with a numeric component must survive intact.
  let home = ("p-3d","Data.X","Alias")
      units = [("opaque","p-3d"),("other","q")]
  unless (validClosure [home] units && not (validClosure [home,("q","Data.X","Alias")] units) &&
          not (validClosure [home] []) && not (validClosure [home] (units ++ units)) &&
          not (validClosure [home] [("opaque","p")]))
    (fail "Package closure lost identity or accepted duplicate import aliases")
  let resolve = exposedClass [(["opaque"],"p-3d",["Data.Internal.A","Data.X"]),
                              (["sibling"],"p-3d",["Data.Y"]),
                              (["other"],"q-internal",["Internal.B"])]
  unless (resolve "opaque" "Data.Internal.A" == Just ("p-3d","Data.Internal.A") &&
          resolve "other" "Internal.B" == Just ("q-internal","Internal.B") &&
          resolve "sibling" "Data.X" == Nothing &&
          resolve "opaque" "Data.Hidden" == Nothing && resolve "other" "Data.X" == Nothing)
    (fail "Public class import must be exposed by its own unit, regardless of spelling")
  -- A homonym has one route for each declaration, and an import can
  -- intentionally name a re-export instead of its defining module.
  let functor = declaration I.Functor
      grouped = Map.fromListWith (++)
        [(Text.pack (TH.nameBase (classNameGHC d)), [classLabel (classId d)]) | d <- declarations]
      separate base labels = length labels == length (nub labels) && base `elem` labels &&
        all (\x -> x == base || ("." <> base) `Text.isSuffixOf` x) labels
  unless (classPackage functor == I.Base && classModule functor == "Data.Functor" &&
          classNameGHC functor == ''Functor &&
          and (Map.elems (Map.mapWithKey separate grouped)) &&
          all (\(n,xs) -> not (separate n (n:xs))) (Map.toList grouped))
    (fail "Lost the public source of a class or merged homonyms")
  -- Homonymous associated families share the namespace of their class.
  let families = [(n,classId d) | d <- declarations, Associated n _ _ <- associatedTypes d]
      rivals n = [c | (m,c) <- families, TH.nameBase m == TH.nameBase n]
      peers = [(n,c) | (n,c) <- families, length (rivals n) > 1]
      familyName n c = Text.intercalate "." (init (Text.splitOn "." (classLabel c)) ++ [Text.pack (TH.nameBase n)])
      agrees (n,c) = (T.constructorName <$> reifiedConstructor n) == Just (familyName n c)
  unless (not (null peers) && all agrees peers &&
          any (\(n,c) -> any (\other -> not (agrees (n,other)) && c /= other) (rivals n)) peers)
    (fail "Associated family lost the namespace of its class")
  let kindAt n = lookup n externalClasses >>= (\c -> Map.lookup (className c) classKinds)
  unless (map fst externalHomes == map fst externalClasses &&
          all (\(_, (p,m)) -> not (Text.null p || Text.null m)) externalHomes &&
          lookup (mkNameG_tc "foreign" "Other" "Eq") externalHomes == Nothing)
    (fail "A predicate home was lost or assigned by spelling")
  unless (kindAt ''Eq == Just [T.Type] && kindAt ''Ord == Just [T.Type] &&
          fmap classLabel (lookup ''Coercible externalClasses) == Just (Text.pack (TH.nameBase ''Coercible)) &&
          kindAt (mkNameG_tc "foreign" "Other" "Eq") == Nothing)
    (fail "External classes must resolve by GHC identity, not occurrence")
  unless (not (null (inferredKinds (declaration I.Category))) &&
          any (\(Associated n _ _) -> TH.nameBase n == "Rep") (associatedTypes (declaration I.Representable)))
    (fail "An inferred kind variable or associated type disappeared")
  let conditional = Under [] [T.Class (className I.Monoid) []] (I.Functor,[T.App (T.Var (T.singletonName 'f')) []])
      assumed = functor { parents = [conditional] }
  unless (not (plainParent conditional) && not (null (premises conditional)) &&
          checkDeclaration assumed /= Right ())
    (fail "An unsatisfied superclass premise was erased")
  unless (E.validate E.trials && not (E.validate []))
    (fail ("Unexpected research observations " ++ show [t | t@(E.Experiment _ _ _ v b) <- E.trials, b /= (v==Nothing)]))
  -- Preserve every other result. Flipping the entire table together
  -- would let a validator that only inspects its first row pass.
  forM_ E.trials $ \row@(E.Experiment k d n failure expected) -> do
    let substitute replacement = [if t == row then replacement else t | t <- E.trials]
    unless (all (not . E.validate)
      [row:E.trials, substitute (E.Experiment k d 0 failure expected),
       substitute (E.Experiment k d n failure (not expected))])
      (fail ("Ignored experiment " ++ show k))
  -- A walk that samples one action ignores both the keys and their values.
  unless (not (E.validate (E.keyedTrials (\f x -> x <$ f False))))
    (fail "An invalid outer walk passed before composition")
  -- Obtain counts from actual list operations. Left projection and
  -- pairing each list only with itself must not identify a count law.
  let lists = [replicate n () | n <- S.axis]
      countsFor op = [length (op xs ys) | xs <- lists, ys <- lists]
      productSize = countsFor (\xs ys -> (,) <$> xs <*> ys)
      aligned = countsFor (\xs ys -> transpose [xs,ys])
  unless (map S.classify [productSize,countsFor (++),countsFor zip,aligned,
                         countsFor const,[length (zip xs xs) | xs <- lists]] ==
    [Just S.Times,Just S.Plus,Just S.Minimum,Just S.Maximum,Nothing,Nothing])
    (fail "Count functions must identify a unique complete table")
  let singleton = checkInputs [False,False] not
      rejected = checkInputs [False,False,True] not
      arrows = experiments (\_ _ _ t -> contrasts t)
      prod = checkDomain (axis [False,True] `cross` axis [True]) (uncurry (==))
  unless (domainValues prod == [["False","True"],["True"]] &&
          counts prod == (1,2) && contrasts prod == [["False","True"],["True","True"]])
    (fail "Product inputs do not describe the evaluated table")
  unless (passed singleton && contrasts singleton == [["False"]] &&
          counts singleton == (2,2) && counts (checkInputs [True,False,True] not) == (1,3) &&
          not (passed rejected) && contrasts rejected == [["False"],["True"]])
    (fail "Contrast and predicate used different inputs")
  unless ([["(False,False)"],["(False,True)"]] `elem` arrows &&
          [["Left False"],["Left True"]] `elem` arrows)
    (fail "A Boolean alone cannot witness a pair or sum comparison")
  let collect a = Const [a]
      bits = [True,False,False]
  let focus project = getConst (C.to project collect (True,False)) == [True]
      visits run = run bits == bits && null (run [])
      folded = getConst . C.folded collect
  unless (focus fst && not (focus snd) && visits folded &&
          all (not . visits) [reverse . folded, take 1 . folded, const bits])
    (fail "Getter must visit its focus and Fold must collect zero or more in order")
  let pairs = [(s,a) | s <- [False,True],a <- [False,True]]
      shapes = map Left [False,True] ++ map Right pairs
      point = Just
      f a = if a then Just False else Nothing
      g a = [a,not a]
      natural = maybe [] (:[])
      affine = C.affineTraverse point
  let singletonLaw duplicate walk x@(s,a) =
        duplicate x == (s,x) &&
        C.singletonTraverse Identity x == Identity x &&
        C.singletonTraverse (Compose . fmap g . f) x ==
          Compose (fmap (C.singletonTraverse g) (walk x)) &&
        natural (walk x) == C.singletonTraverse (natural . f) x &&
        C.fromReader (C.toReader id) x == x && C.toReader (C.fromReader (,)) a s == (a,s)
      affineLaw walk x =
        C.affineTraverse Identity Identity x == Identity x &&
        C.affineTraverse (Compose . Just . (:[])) (Compose . fmap g . f) x ==
          Compose (fmap (C.affineTraverse (:[]) g) (walk x)) &&
        natural (walk x) == C.affineTraverse (:[]) (natural . f) x &&
        walk x == traverse (C.singletonTraverse f) x
      singletonHolds duplicate walk = all (singletonLaw duplicate walk) pairs
      affineHolds walk = all (affineLaw walk) shapes
      realWalk = C.singletonTraverse f
  unless (singletonHolds C.duplicateSingleton realWalk &&
          not (singletonHolds (\x -> (snd x,x)) realWalk) &&
          not (singletonHolds C.duplicateSingleton Just))
    (fail "Singleton traversal, duplication or adjunction")
  unless (affineHolds (affine f) && not (affineHolds Just) &&
          not (affineHolds (either (const Nothing) (affine f . Right))))
    (fail "Affine traversal must preserve the empty shape and visit every occupied position")
  -- The atlas audit compares the full method and parent inventories
  -- with GHC. Here test the kind checker on real applied constraints.
  let valid d = checkDeclaration d == Right ()
      unapply d = d {parents = [Super bs c [] | Super bs c _ <- parents d]}
  unless (all valid declarations && any (not . valid . unapply) declarations)
    (fail "Declaration kind checking missed a superclass application")
