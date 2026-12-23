{-# LANGUAGE TemplateHaskell #-}

module Derivation (derivations, checkBody) where

import Data.Functor.Const (Const (..))
import qualified Data.Functor.Rep as Rep
import Data.These (These (..))
import Data.Void (absurd)
import qualified Functorium as C
import qualified Functorium.Constructions as Examples
import Language.Haskell.TH
import Language.Haskell.TH.Syntax (getQ, putQ)
import Methods (ancestors, className)

-- Reification gives us GHC's checked type but no function body. Retain
-- the very declarations we emit, then inspect them at the witness splice.
newtype Definitions = Definitions [Dec]

derivations :: Q [Dec] -> Q [Dec]
derivations quoted = do
  ds <- quoted
  putQ (Definitions ds)
  pure ds

checkBody :: C.ClassId -> Name -> Q ()
checkBody cls witness = do
  Just (Definitions ds) <- getQ
  -- The declaration group has been renamed by GHC. Only local, top-level
  -- definitions reach here, so the binding is unique within this module.
  let bodies = [(n,ps,e) | FunD n [Clause ps (NormalB e) []] <- ds]
            ++ [(n,[],e) | ValD (VarP n) (NormalB e) [] <- ds]
  case [(ps,e) | (n,ps,e) <- bodies, nameBase n == nameBase witness] of
    [(ps,e)] -> do
      args <- traverse argument ps
      owners <- traverse className (cls : ancestors cls)
      visit owners args e
    _ -> reject "expected one quoted definition with no local bindings"
  where
    reject reason = fail (nameBase witness ++ ": " ++ reason)
    argument (VarP n) = pure n
    argument p = reject ("expected a variable argument, got " ++ pprint p)

    visit owners args = go
      where
        go (AppE f x) = go f >> go x
        go (InfixE (Just x) op (Just y)) = go op >> go x >> go y
        go (ParensE x) = go x
        go (TupE [Just x,Just y]) = go x >> go y
        go (TupE [Nothing,Nothing]) = pure ()
        go (ConE n) | n `elem` ['(,), 'Const, 'Just, 'Nothing, 'This, 'That] = pure ()
        go (VarE n) | n `elem` args = pure ()
        go (VarE n) = do
          info <- reify n
          case info of
            ClassOpI _ _ owner | owner `elem` owners -> pure ()
            VarI _ (ForallT (_:_) _ _) _ | n `elem` fixed -> pure ()
            _ -> reject ("unapproved reference " ++ show n)
        go e = reject ("expected structural construction, got " ++ pprint e)

-- Trust these polymorphic combinators by resolved identity. Polymorphism
-- alone would admit undefined, or a helper that hides an arbitrary choice.
fixed :: [Name]
fixed = [ '($), '(<$>), 'either, 'const, 'absurd, 'getConst, 'Rep.liftR2
        , 'Examples.unapply, 'Examples.undecide, 'Examples.sumAlt, 'Examples.sumDivise ]
