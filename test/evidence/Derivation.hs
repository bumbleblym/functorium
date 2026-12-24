{-# LANGUAGE TemplateHaskell #-}

module Derivation (derivations, DerivationCheck (..), checkDerivation) where

import Data.Functor.Const (Const (..))
import qualified Data.Functor.Rep as Rep
import Data.List (delete, intersect)
import Data.These (These (..))
import Data.Void (absurd)
import qualified Functorium as C
import qualified Functorium.Constructions as Examples
import Functorium.Evidence (Provision (..))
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

-- Return named violations so that tests can distinguish a failed premise
-- from an unrelated failure to resolve or type-check a witness.
-- Parametricity motivates uniform use of the declared evidence (Wadler
-- §3.4). See ARCHITECTURE.md, Derived provisions, for our two criteria.
data DerivationCheck = NoChosenValues | Minimality deriving (Eq, Ord, Show)

checkDerivation :: [Provision] -> Provision -> Name -> Q [(DerivationCheck,String)]
checkDerivation catalogue p@(Provision cls _ _) witness = do
  problems <- noChosenValues cls witness
  pure ([(NoChosenValues,reason) | reason <- problems] ++
        [(Minimality,"already provided by " ++ show owner) | owner <- minimality catalogue p])

-- Exclude only the candidate itself. A different local witness, a method
-- of the same class or an inherited provider can make it redundant. Use
-- the exact closed term because different cells can share a normal form.
minimality :: [Provision] -> Provision -> [C.ClassId]
minimality catalogue p@(Provision cls t _) =
  (cls : ancestors cls) `intersect` [c | Provision c u _ <- delete p catalogue, u == t]

-- Inspect the quoted body independently of the catalogue of other providers.
noChosenValues :: C.ClassId -> Name -> Q [String]
noChosenValues cls witness = do
  Just (Definitions ds) <- getQ
  -- The declaration group has been renamed by GHC. Only local, top-level
  -- definitions reach here, so the binding is unique within this module.
  let bodies = [(n,ps,e) | FunD n [Clause ps (NormalB e) []] <- ds]
            ++ [(n,[],e) | ValD (VarP n) (NormalB e) [] <- ds]
  case [(ps,e) | (n,ps,e) <- bodies, nameBase n == nameBase witness] of
    [(ps,e)] | Just args <- traverse argument ps -> do
      owners <- traverse className (cls : ancestors cls)
      visit owners args e
    _ -> pure ["expected one quoted definition with variable arguments and no local bindings"]
  where
    argument (VarP n) = Just n
    argument _ = Nothing
    visit owners args = go
      where
        children = fmap concat . traverse go
        go (AppE f x) = children [f,x]
        go (LamE ps body) | Just ns <- traverse argument ps = visit owners (ns ++ args) body
        go (InfixE (Just x) op (Just y)) = children [op,x,y]
        go (ParensE x) = go x
        go (TupE [Just x,Just y]) = children [x,y]
        go (TupE [Nothing,Nothing]) = pure []
        go (ConE n) | n `elem` ['(,), 'Const, 'Just, 'Nothing, 'This, 'That, 'Left, 'Right] = pure []
        go (VarE n) | n `elem` args = pure []
        go (VarE n) = do
          info <- reify n
          case info of
            ClassOpI _ _ owner | owner `elem` owners -> pure []
            VarI _ (ForallT (_:_) _ _) _ | n `elem` fixed -> pure []
            _ -> pure ["unapproved reference " ++ show n]
        go e = pure ["expected structural construction, got " ++ pprint e]

-- Trust these polymorphic combinators by resolved identity. Polymorphism
-- alone would admit undefined, or a helper that hides an arbitrary choice.
fixed :: [Name]
fixed = [ '($), '(<$>), 'either, 'const, 'absurd, 'getConst, 'Rep.liftR2
        , 'Examples.unapply, 'Examples.undecide, 'Examples.sumAlt, 'Examples.sumDivise ]
