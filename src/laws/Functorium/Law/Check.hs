{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell, RankNTypes #-}

-- | Elaborate the resolved syntax as Haskell. Each private binding must
-- type-check at its declared generality. Equality is a claim, not an Eq
-- constraint (the sides are often functions).
module Functorium.Law.Check (bookReadings, checkBook, resolved, formVocabulary) where

import Data.Aeson (eitherDecodeStrict')
import qualified Data.Text.Encoding as Encoding
import qualified Data.Text.IO as TextIO
import Language.Haskell.TH.Syntax (addDependentFile)
import Control.Monad (join,unless)
import Data.List (nub)
import qualified Data.Map.Strict as Map
import Data.Foldable (toList)
import qualified Data.List.NonEmpty as NE
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Void (Void)
import Functorium.Declarations (ClassDecl (..), Super (..), MethodDecl (..), declaration, methodLabel, plainParent, packageVersions)
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Author (Argument (..), resolveLaw, resolveUses)
import Functorium.Law.Book
import Functorium.LawNames (ghcName)
import Functorium.Term (Binder (..), Term (..), Head (..))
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

-- Keep a single UTF-8 literal. Neither the exporter nor its consumers need
-- the source tree at run time.
bookReadings :: [LawReading]
bookReadings = either error id . eitherDecodeStrict' . Encoding.encodeUtf8 . Text.pack $
  $(do let path = "src/laws/readings.json"
       addDependentFile path
       TH.runIO (TextIO.readFile path) >>= TH.stringE . Text.unpack)

checkBook :: TH.Q [TH.Dec]
checkBook = do
  let drift = [show pkg | (pkg,v) <- packageVersions, reviewed pkg /= v]
  unless (null drift) (fail ("Review law citations for " ++ unwords drift))
  groups <- sequence
    ([check (conceptName (Class c)) c False [] specs | c <- [minBound..maxBound], let Article _ _ _ specs = article c] ++
     [check (conceptName (Form f)) (formOwner f) False (formVocabulary f) (formSpecs f) | f <- [minBound..maxBound]] ++
     [check (Text.pack (show k)) c True [] (toList specs)
     | k <- [minBound..maxBound], let (c,specs) = transformationSpecs k])
  checked (validateReadings bookReadings (concatMap snd groups))
  pure (concatMap fst groups)
  where
    checked x = either (fail . Text.unpack) pure x
    check owner c isSet vocab specs = do
      uses <- traverse (\(Spec _ _ statement) -> checked (resolveUses c vocab statement)) specs
      _ <- checked (uniqueLaws (map (fmap snd) uses))
      -- An explicitly selected second instance (e.g. foldr' on lists)
      -- cannot discharge the obligation for the class under review.
      let primary = [r | law <- uses, (Nothing,r) <- toList law]
      unless (isSet || not (null vocab)) $
        checked (methodCoverage c primary (lawlessMethods c))
      ds <- concat <$> sequence [witness c isSet sig law | (Spec _ sig _,law) <- zip specs uses]
      pure (ds, [(LawRef owner (name l), credit, equation l)
                | (Spec credit _ _,u) <- zip specs uses, let l = fmap snd u])

type Use = (Maybe Argument,LawIdentifier)

-- The signature supplies parameters in declaration order and any extra
-- hypotheses. Only the reified declaration supplies the owner constraint.
witness :: ClassId -> Bool -> TH.Name -> LawF Use -> TH.Q [TH.Dec]
witness cls transformation sig (Law _ ps (Conclusion x y rest)) = do
  (params,body) <- TH.reify sig >>= \info -> case info of
    TH.TyConI (TH.TySynD _ bs ty) -> pure (map tvName bs,ty)
    _ -> fail ("Expected a law signature, got " ++ TH.pprint info)
  let d = declaration cls
      arity = length (parameters d)
      owner = map TH.VarT (take arity params)
      (vs,extra,result) = case body of
        TH.ForallT bs cx t -> (bs,cx,t)
        t -> ([],[],t)
      constraint = foldl TH.AppT (TH.ConT (classNameGHC d))
      contexts = constraint owner : [constraint (map TH.VarT (drop arity params)) | transformation]
      binders = map (`TH.PlainTV` TH.SpecifiedSpec) params ++ vs
      ty = TH.ForallT binders (contexts ++ extra) result
      target (Slot v) = case [n | b <- binders, let n = tvName b, TH.nameBase n == v] of
        [n] -> pure (TH.VarT n)
        _ -> fail ("Unknown law parameter " ++ v)
      target (Fixed n) = pure (TH.ConT n)
      target (f :$ a) = TH.AppT <$> target f <*> target a
      scope = inherited d owner
      apply c arg label = do
        ts <- case arg of
          Just (Fixed n) | n == ''(->) ->
            fail "Quote the function combinator as a builtin"
          Just a -> (:[]) <$> target a
          Nothing -> case nub [xs | (k,xs) <- scope, c == k] of
            [xs] -> pure xs
            _ -> fail ("Select a unique instance of " ++ show c ++ " in " ++ TH.nameBase sig)
        methodAt ts c label
      expr (Natural v) = TH.litE (TH.integerL (toInteger v))
      expr (Variable v) = TH.varE (local v)
      expr (Ref (_,Local v)) = TH.varE (local v)
      expr (Ref (arg,MethodRef c label)) = apply c arg label
      expr (Ref (_,PresentationRef c label)) = case owner of
        [t] -> presentation t c label
        _ -> fail "Expected one presentation parameter"
      expr (Ref (_,b@(Builtin _ (Global _ k)))) = do
        q <- global b
        if b `elem` map builtin [QBoth,QFirst,QLeftArrow,QSplit]
          then pure (TH.AppTypeE (TH.VarE q) TH.ArrowT)
          else maybe TH.varE (const TH.conE) k q
      expr (f :@ a) = TH.appE (expr f) (expr a)
      expr (Lambda pats e) = TH.lamE (map (pat . fmap snd) (NE.toList pats)) (expr e)
      binding = TH.mkName ("_law_" ++ TH.nameBase sig)
      args = [TH.varP (local v) | ForAll ns <- ps, v <- toList ns]
      sides = foldl equate (expr x) (map expr (y:rest))
      equate a b = [| same $a $b |]
      premise (Define v e) rhs =
        TH.letE [TH.valD (TH.varP (local v)) (TH.normalB (expr e)) []] rhs
      premise (Assuming a b) rhs = [| given $(equate (expr a) (expr b)) $rhs |]
      premise (Strict e) rhs = [| given $(expr e) $rhs |]
      premise (Transformation _ e) rhs = [| given $(expr e) $rhs |]
      premise ForAll{} rhs = rhs
  unless (length params == (if transformation then 2 else 1) * arity)
    (fail ("Wrong number of owner parameters for " ++ TH.nameBase sig))
  sequence [TH.sigD binding (pure ty), TH.funD binding [TH.clause args (TH.normalB (foldr premise sides ps)) []]]

tvName :: TH.TyVarBndr flag -> TH.Name
tvName (TH.PlainTV n _) = n
tvName (TH.KindedTV n _ _) = n

-- Carry the actual parameters through each bare superclass edge. This
-- matters for e.g. ComonadStore s w => Comonad w and Adjunction f u.
inherited :: ClassDecl -> [TH.Type] -> [(ClassId,[TH.Type])]
inherited d ts = (classId d,ts) :
  concat [inherited (declaration c) [env Map.! n | App (Var n) [] <- args]
         | edge@(Super _ c args) <- parents d, plainParent edge]
  where env = Map.fromList (zip [n | Binder n _ <- parameters d] ts)

local :: Text -> TH.Name
local = TH.mkName . ("v_" ++) . Text.unpack

global :: LawIdentifier -> TH.Q TH.Name
global (Builtin n (Global m _)) = maybe (fail ("Missing quote " ++ show (m,n))) pure (ghcName m n)
global x = fail ("Expected a quoted name " ++ show x)

pat :: Pattern LawIdentifier -> TH.PatQ
pat (Parameter n) = TH.varP (local n)
pat Wildcard = TH.wildP
pat (Lazy p) = TH.tildeP (pat p)
pat (Match c ps) = global c >>= \n -> TH.conP n (map pat ps)

presentation :: TH.Type -> ClassId -> Text -> TH.ExpQ
presentation f Apply "pair" = [| \x y -> $(methodAt [f] Apply "<.>") ((,) <$> x) y |]
presentation f Applicative "pair" = [| \x y -> $(methodAt [f] Applicative "<*>") ((,) <$> x) y |]
presentation f Applicative "unit" = [| $(methodAt [f] Applicative "pure") () |]
presentation f Plus "branch" = [| \x y -> $(methodAt [f] Alt "<!>") (Left <$> x) (Right <$> y) |]
presentation f Plus "none" = [| $(methodAt [f] Plus "zero") :: $(pure f) Void |]
presentation f Monad "join" = TH.appTypeE [| join |] (pure f)
presentation _ c n = fail ("Unknown operation " ++ show (c,n))

methodAt :: [TH.Type] -> ClassId -> Text -> TH.ExpQ
methodAt ts c label = do
  unless (length ts == length (parameters (declaration c))) (fail "Method argument count")
  case [q | m@(MethodDecl q _) <- methods (declaration c), methodLabel m == label] of
    [q] -> pure (foldl TH.AppTypeE (TH.VarE q) ts)
    _ -> fail ("No unique method " ++ show (c,label))
