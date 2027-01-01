{-# LANGUAGE TemplateHaskell, OverloadedStrings #-}

-- | A slot is a value type. Its owner's dictionary is a parameter, and
-- the method's own constraints and nested quantifiers remain part of it.
module Functorium.Slots (Method, slot, ownerBinders, signatures, alternatives, measureLists, classify, Count(..), axis) where

import qualified Data.Map.Strict as M
import Data.List (nub,sort)
import Data.Foldable (toList)
import Data.Text (Text)
import qualified Functorium.Declarations as D
import Functorium.Identifiers (ClassId)
import Functorium.Ty hiding (ClassId)
import qualified Language.Haskell.TH as H
import Language.Haskell.TH.Syntax (dataToExpQ)

type Method = (ClassId,Text)

-- Number owner parameters by dictionary position and the remaining
-- variables by first use. Restore the dictionary's entailed variance.
-- Locally bound parameters are still compared by their undirected kinds.
ownerBinders :: ClassId -> [Binder]
ownerBinders c = [Binder v (D.parameterKind d b) | b@(Binder v _) <- D.parameters d]
  where d = D.declaration c

slot :: [Binder] -> Ty -> Ty
slot owner ty = go M.empty 0 outer
  where
    outer = case ty of
      Quant Universal bs cs body -> Quant Universal (owner ++ bs) cs body
      _ -> quantifyTy Universal owner ty
    kind (Arrow _ a b) = Arrow Invariant (kind a) (kind b)
    kind Type = Type
    names (App h xs) = [v | Var v <- [h]] ++ concatMap names xs
    names (Quant _ bs cs t) = filter (`notElem` [v | Binder v _ <- bs]) (names t ++ concatMap (concatMap names . toList) cs)
    names (Fix _ v t) = filter (/=v) (names t)
    go env i (App h xs) = App (case h of Var n -> Var (env M.! n); _ -> h) (map (go env i) xs)
    go env i (Fix k v t) = let n = letter i in Fix k n (go (M.insert v n env) (i+1) t)
    go env i (Quant q bs cs body) =
      let fixed = [v | i == 0, Binder v _ <- owner]
          locals = M.fromList [(v,if v `elem` fixed then k else kind k) | Binder v k <- bs]
          order = filter (`M.member` locals) (nub (fixed ++ names body ++ concatMap (concatMap names . toList) cs ++ M.keys locals))
          ren = M.fromList (zip order (map letter [i..]))
          under = go (M.union ren env) (i+length order)
      in Quant q [Binder (ren M.! v) (locals M.! v) | v <- order] (sort (map (fmap under) cs)) (under body)
    letter = singletonName . toEnum . (+ fromEnum 'a')

signatures :: M.Map Method (Int,Ty)
signatures = M.fromList
  [((D.classId d,D.methodLabel m),(length ps,slot ps t))
  | d <- D.declarations, let ps = ownerBinders (D.classId d), m@(D.MethodDecl _ t) <- D.methods d]

alternatives :: Method -> [Method]
alternatives m = filter (/=m) (groups M.! (signatures M.! m))
  where groups = M.fromListWith (++) [(t,[k]) | (k,t) <- M.toList signatures]

data Count = Times | Plus | Minimum | Maximum deriving (Show,Eq,Ord)

axis :: [Int]
axis = [0..4]

classify :: [Int] -> Maybe Count
classify results =
  case [k | (k,f) <- [(Times,(*)),(Plus,(+)),(Minimum,min),(Maximum,max)],
            results == [f n m | n <- axis,m <- axis]] of
    [k] -> Just k
    _ -> Nothing

-- Generate a real list application for every binary list-valued method.
-- Extra maps consume unit payloads. For invariant methods also supply a
-- backwards map. No method or class name participates in this selection.
measureLists :: H.Q H.Exp
measureLists = H.listE
  [ [| ( $(dataToExpQ (const Nothing) (D.classId d,D.methodLabel m))
       , [length ($(pure call) (replicate i $(value a)) (replicate j $(value b))) | i <- axis,j <- axis]) |]
  | d <- D.declarations, [Binder owner _] <- [D.parameters d]
  , any ((==["[]"]) . D.headLabel) (D.instanceDecls d)
  , m@(D.MethodDecl n ty) <- D.methods d
  , App (Var h) [_] : App (Var g) [b] : App (Var f) [a] : rest <- [reverse (parts (snd (splitUniversal ty)))]
  , all (==owner) [f,g,h]
  , let call = foldl H.AppE (H.AppTypeE (H.VarE n) H.ListT) (map argument (reverse rest))]
  where
    parts (App (Former Fun) [x,r]) = x:parts r
    parts t = [t]
    value = pure . argument
    argument (App (Former Fun) [_,r]) = H.LamE [H.WildP] (argument r)
    argument (App (Former (Tensor Product)) [a,b]) = H.TupE [Just (argument a),Just (argument b)]
    argument (App (Former (Tensor Sum)) [a,_]) = H.AppE (H.ConE 'Left) (argument a)
    argument _ = H.TupE []
