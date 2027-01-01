{-# LANGUAGE TemplateHaskell #-}

-- | The review is deliberately independent of the reader. Generate the
-- surface language GHC can express, before variance annotation, structural
-- expansion or the reducer's existential and fixed-point binders.
module Prism (checkReading) where

import Control.Monad (forM_, unless)
import Data.Either (isLeft)
import Data.List (nub, sort, sortOn)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import Data.Void (Void)
import qualified Functorium as C
import Functorium.Constructors (byGHC, reifiedConstructor)
import qualified Functorium.Declarations as D
import Functorium.Reification (fromTH, inClosure)
import qualified Functorium.Ty as T
import Functorium.Universe (localIds)
import qualified Functorium.Variance as V
import qualified Language.Haskell.TH as TH
import Language.Haskell.TH.Syntax (mkNameG_tc)

name :: T.Name -> TH.Name
name = TH.mkName . Text.unpack . T.nameText

toTH :: T.Ty -> TH.Type
toTH (T.App h xs) = foldl TH.AppT (headType h) (map toTH xs)
  where
    headType T.ClassParameter{} = error "A projected index is not a surface type"
    headType (T.Var n) = TH.VarT (name n)
    headType (T.Former T.Fun) = TH.ArrowT
    headType (T.Former (T.Tensor T.Product)) = TH.TupleT 2
    headType (T.Former (T.Tensor T.Sum)) = TH.ConT ''Either
    headType (T.Former (T.Unit T.Product)) = TH.TupleT 0
    headType (T.Former (T.Unit T.Sum)) = TH.ConT ''Void
    headType (T.Con c) = case inverse Map.! c of
      n | n == ''[] -> TH.ListT
        | otherwise -> TH.ConT n
    inverse = Map.fromList [(c,n) | (n,c) <- Map.toList byGHC]
toTH (T.Quant T.Universal bs cs body) = TH.ForallT (map binder bs) (map predicate cs) (toTH body)
  where
    binder (T.Binder x T.Type) = TH.PlainTV (name x) TH.SpecifiedSpec
    binder (T.Binder x k) = TH.KindedTV (name x) TH.SpecifiedSpec (kind k)
    kind T.Type = TH.StarT
    kind (T.Arrow T.Invariant a b) = TH.AppT (TH.AppT TH.ArrowT (kind a)) (kind b)
    kind k = error ("not a surface kind: " ++ show k)
    predicate (T.Equal a b) = TH.AppT (TH.AppT TH.EqualityT (toTH a)) (toTH b)
    predicate (T.Class cls args) = foldl TH.AppT (TH.ConT (classes Map.! cls)) (map toTH args)
    classes = Map.fromList [(D.className (D.classId d),D.classNameGHC d) | d <- D.declarations]
toTH t = error ("not a surface type: " ++ show t)

-- Bounded products cover both argument orders, shared variables, applied
-- predicates, equalities, and a higher-kinded binder. Lists and Maybe must
-- survive intact even though their projections for reduction expand.
generated :: [T.Ty]
generated =
  [ T.Quant T.Universal binders context body
  | body <- atoms ++ [op x y | op <- [T.fun,T.tensor T.Product,T.tensor T.Sum], x <- atoms, y <- atoms]
  , context <- contexts ]
  where
    a = T.singletonName 'a'
    b = T.singletonName 'b'
    f = T.singletonName 'f'
    binders = [T.Binder f (T.Arrow T.Invariant T.Type T.Type),T.Binder a T.Type,T.Binder b T.Type]
    var n = T.App (T.Var n) []
    fa = T.App (T.Var f) [var a]
    apply n t = case reifiedConstructor n of
      Just c -> T.App (T.Con c) [t]
      Nothing -> error ("missing constructor " ++ show n)
    atoms = [var a,var b,fa,T.unit T.Product,T.unit T.Sum,apply ''[] fa,apply ''Maybe (var b)]
    cls c = T.Class (D.className c)
    contexts = [[],[cls C.Functor [var f]], [T.Equal fa (apply ''Maybe (var b))],
                [cls C.FunctorWithIndex [var b,var f], cls C.Monoid [fa]],
                [cls C.Zip [var f],cls C.KeyZip [var f]],
                [cls C.Representable [var f],cls C.ContraRepresentable [var f]]]

checkReading :: IO ()
checkReading = do
  -- These Core instances are visible to the splice through its own imports.
  unless (all (`Map.notMember` byGHC) [''T.Constraint, ''V.VarianceF]) $
    error "local implementation types leaked into the ecosystem"
  -- Same module, type and package version, different installed unit.
  let local = "example-1-abc"
      foreignUnit = "example-1-def"
      con unit = TH.ConT (mkNameG_tc unit "Hidden" "T")
      row headUnit contextUnit = TH.InstanceD Nothing
        [TH.AppT (con local) (con contextUnit)] (TH.AppT (con local) (con headUnit)) []
      visible = inClosure (Set.singleton local)
  unless (visible (row local local) && not (visible (row foreignUnit local))
       && not (visible (row local foreignUnit))) $
    error "instance escaped the installed unit closure"
  let ids = map D.classId D.declarations
      names = map D.classNameGHC D.declarations
      key n = (TH.nameModule n,TH.nameBase n,TH.namePackage n)
  unless (sort ids == localIds && nub names == names && names == sortOn key names &&
          all (\c -> D.classId (D.declaration c) == c) ids)
    (fail "class identities and GHC declarations disagree")
  forM_ D.declarations $ \d -> do
    let supers = [D.classNameGHC (D.declaration c) | D.Super _ c _ <- D.parents d]
    unless (supers == sortOn key supers) $
      fail ("superclasses out of order for " ++ show (D.classNameGHC d))
  let x = TH.mkName "a"
      y = TH.mkName "a1"
      forallA n = TH.ForallT [TH.PlainTV n TH.SpecifiedSpec] []
      pair p q = TH.AppT (TH.AppT (TH.TupleT 2) (TH.VarT p)) (TH.VarT q)
      nested n = forallA x (forallA n (pair x n))
  shadow <- TH.runQ (TH.newName "a")
  unless (fromTH (nested shadow) == fromTH (nested y) && not (isLeft (fromTH (nested y))))
    (fail "a local binder captured an outer variable")
  forM_ generated $ \t -> do
    unless (T.inferKindWith (Just D.classKinds) [] t == Right T.Type)
      (fail ("ill-kinded generated input " ++ show t))
    let actual = fromTH (toTH t)
    unless (actual == Right t) (fail ("TH reading round trip: " ++ show (t,actual)))
  forM_ [TH.VarT (TH.mkName "free"), TH.WildCardT,
         TH.ConT (TH.mkName "Maybe"), TH.ForallT [] [TH.ArrowT] (TH.TupleT 0)] $ \bad ->
    unless (isLeft (fromTH bad)) (fail ("accepted malformed type " ++ show bad))
  putStrLn ("Checked " ++ show (length generated) ++ " generated TH round trips")
