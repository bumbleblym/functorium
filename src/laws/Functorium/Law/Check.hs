{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell, RankNTypes #-}

-- | Elaborate the resolved syntax as Haskell. Each private binding must
-- type-check at its declared generality. Equality is a claim, not an Eq
-- constraint (the sides are often functions).
module Functorium.Law.Check (checkBook, resolved, formVocabulary) where

import Control.Monad (join)
import Data.Foldable (toList)
import qualified Data.List.NonEmpty as NE
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Void (Void)
import Functorium.Declarations (MethodDecl (..), declaration, methods, methodLabel)
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Author (resolveLaw)
import Functorium.Law.Book
import Functorium.LawNames (ghcName)
import qualified Functorium.LawTypes
import qualified Language.Haskell.TH as TH

same :: a -> a -> a
same x _ = x

given :: a -> b -> b
given _ x = x

formVocabulary :: PresentationId -> [Text]
formVocabulary Semigroupal = ["pair"]
formVocabulary Monoidal = ["unit","pair"]
formVocabulary SumPairing = ["branch"]
formVocabulary SumUnit = ["none","branch"]
formVocabulary Join = ["join"]
formVocabulary UnitAndJoin = ["pure","join"]

resolved :: ClassId -> [Text] -> Spec -> Law
resolved cls vocab (Spec _ _ statement) =
  either (error . Text.unpack) id (resolveLaw cls vocab statement)

checkBook :: TH.Q [TH.Dec]
checkBook = concat <$> sequence
  ([group c [] specs | c <- [minBound..maxBound], let Article _ _ _ specs = article c] ++
   [group (formOwner f) (formVocabulary f) (formSpecs f) | f <- [minBound..maxBound]] ++
   [group c [] (toList specs) | k <- [minBound..maxBound], let (c,specs) = transformationSpecs k])
  where
    group c vocab specs = do
      let ls = map (resolved c vocab) specs
      _ <- either (fail . Text.unpack) pure (uniqueLaws ls)
      concat <$> sequence [witness sig l
                          | (Spec _ sig _,l) <- zip specs ls]

witness :: TH.Name -> Law -> TH.Q [TH.Dec]
witness sig (Law _ ps (Conclusion x y rest)) = do
  ty <- Functorium.LawTypes.signature sig
  -- Rep is not injective. In index . tabulate the intermediate functor
  -- is invisible in the result, so instantiate it at the scoped owner.
  let bindOwner (TH.VarE q) | q `elem` tabulations,
        TH.ForallT _ [TH.AppT _ f] _ <- ty = TH.AppTypeE (TH.VarE q) f
      bindOwner (TH.AppE a b) = TH.AppE (bindOwner a) (bindOwner b)
      bindOwner e = e
      tabulations = [q | cls <- [Representable, ContraRepresentable],
                         m@(MethodDecl q _) <- methods (declaration cls), methodLabel m == "tabulate"]
      n = TH.mkName ("_law_" ++ TH.nameBase sig)
      args = [TH.varP (local v) | ForAll vs <- ps, v <- toList vs]
      sides = foldl equate (expr x) (map expr (y:rest))
      equate a b = [| same $a $b |]
      premise (Define v e) body =
        TH.letE [TH.valD (TH.varP (local v)) (TH.normalB (expr e)) []] body
      premise (Assuming a b) body = [| given $(equate (expr a) (expr b)) $body |]
      premise (Strict e) body = [| given $(expr e) $body |]
      premise (Transformation _ e) body = [| given $(expr e) $body |]
      premise ForAll{} body = body
  sequence [TH.sigD n (pure ty), TH.funD n [TH.clause args (TH.normalB (bindOwner <$> foldr premise sides ps)) []]]

local :: Text -> TH.Name
local = TH.mkName . ("v_" ++) . Text.unpack

expr :: Expr LawIdentifier -> TH.ExpQ
expr (Variable n) = TH.varE (local n)
expr (Ref (Local n)) = TH.varE (local n)
expr (Ref (MethodRef c n)) = case [q | m@(MethodDecl q _) <- methods (declaration c), methodLabel m == n] of
  [q] -> TH.varE q
  _ -> fail ("No unique method " ++ show (c,n))
expr (Ref (PresentationRef c n)) = presentation c n
expr (Ref b@(Builtin _ (Global _ k))) = global b >>= maybe TH.varE (const TH.conE) k
expr (f :@ x) = TH.appE (expr f) (expr x)
expr (Lambda ps body) = TH.lamE (map pat (NE.toList ps)) (expr body)

global :: LawIdentifier -> TH.Q TH.Name
global (Builtin n (Global m _)) = maybe (fail ("Missing quote " ++ show (m,n))) pure (ghcName m n)
global x = fail ("Expected a quoted name " ++ show x)

pat :: Pattern LawIdentifier -> TH.PatQ
pat (Parameter n) = TH.varP (local n)
pat Wildcard = TH.wildP
pat (Lazy p) = TH.tildeP (pat p)
pat (Match c ps) = global c >>= \n -> TH.conP n (map pat ps)

presentation :: ClassId -> Text -> TH.ExpQ
presentation Apply "pair" = [| \x y -> $(expr (Ref (MethodRef Apply "<.>"))) ((,) <$> x) y |]
presentation Applicative "pair" = [| \x y -> (,) <$> x <*> y |]
presentation Applicative "unit" = [| pure () |]
presentation Plus "branch" = [| \x y -> $(expr (Ref (MethodRef Alt "<!>"))) (Left <$> x) (Right <$> y) |]
presentation Plus "none" = [| $(expr (Ref (MethodRef Plus "zero"))) :: forall f. Functorium.LawTypes.Plus f => f Void |]
presentation Monad "join" = [| join |]
presentation c n = fail ("Unknown operation " ++ show (c,n))
