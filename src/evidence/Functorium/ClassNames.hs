{-# LANGUAGE TemplateHaskell #-}

-- | Quote public class names together. GHC resolves each import and
-- declaration. A re-export has a public home and a defining identity.
module Functorium.ClassNames (declareClasses) where

import Control.Monad (forM, unless)
import Data.Char (isDigit)
import Data.Data (Data)
import qualified Data.Functor.Contravariant.Adjunction as Contra
import qualified Data.Functor.Contravariant.Rep as Contra
import qualified Data.Key as Key
import Data.List (nub)
import Data.Text (Text, pack)
import GHC.Generics (Generic)
import Language.Haskell.TH
import Language.Haskell.TH.Quote (QuasiQuoter(..))
import Language.Haskell.TH.Syntax (Module(..), ModName(..), PkgName(..), dataToExpQ)

-- Only homonyms need a namespace. Derive the Haskell and public
-- identifiers from the same alias, keyed by resolved identity.
namespaces :: [(Name,String)]
namespaces = [(''Key.Zip,"Key"),(''Contra.Representable,"Contra"),(''Contra.Adjunction,"Contra")]

-- Ordinary TH NameG quotes discard the import path. Preserve it during
-- lookup so that the chosen source of e.g. Functor remains Data.Functor.
declareClasses :: QuasiQuoter
declareClasses = QuasiQuoter rejected rejected rejected declarations
  where rejected _ = fail "Expected a list of class declarations"

declarations :: String -> Q [Dec]
declarations quoted = do
  ModuleInfo imports <- reifyModule =<< thisModule
  rows <- forM (words quoted) $ \qualified -> do
    cls <- lookupTypeName qualified >>= maybe (fail ("Unknown class " ++ qualified)) pure
    let modul = take (length qualified - length (nameBase cls) - 1) qualified
        namespace = lookup cls namespaces
        identifier = mkName (maybe "" id namespace ++ nameBase cls)
        label = maybe "" (++ ".") namespace ++ nameBase cls
    case [packageName unit | Module (PkgName unit) (ModName m) <- imports, m == modul] of
      [pkg] -> pure (identifier,label,pkg,modul,cls)
      _ -> fail ("Expected one import for " ++ qualified)
  let ids = [c | (c,_,_,_,_) <- rows]
      names = [n | (_,_,_,_,n) <- rows]
      ty = mkName "ClassId"
      table = mkName "classSources"
      display = mkName "classIdentifier"
      external = mkName "ExternalClass"
  unless (nub names == names) (fail "duplicate GHC class in reading")
  unless (nub ids == ids) (fail "ambiguous public class identifier")
  unless (all ((`elem` names) . fst) namespaces) (fail "unknown homonym")
  decl <- dataD (pure []) ty [] Nothing (map (`normalC` []) ids ++
    [normalC external [bangType (bang noSourceUnpackedness noSourceStrictness) [t|Text|]]])
    [derivClause Nothing (map conT [''Data,''Eq,''Show,''Generic])]
  sig <- sigD table [t| [($(conT ty), $(conT (mkName "Package")), String, Name)] |]
  values <- valD (varP table) (normalB (listE
    [ [| ($(conE c), $(varE (mkName "knownPackage")) (pack $(stringE pkg)), $(stringE modul), $(dataToExpQ (const Nothing) cls)) |]
    | (c,_,pkg,modul,cls) <- rows ])) []
  labelSig <- sigD display [t| $(conT ty) -> Text |]
  t <- newName "t"
  labels <- funD display $
    [clause [conP c []] (normalB [|pack $(stringE label)|]) [] | (c,label,_,_,_) <- rows] ++
    [clause [conP external [varP t]] (normalB (varE t)) []]
  pure [decl,sig,values,labelSig,labels]
  where
    packageName ('-':x:_) | isDigit x = []
    packageName (x:xs) = x : packageName xs
    packageName [] = []
