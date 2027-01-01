{-# LANGUAGE TemplateHaskell #-}

-- | Quote public class names together. GHC resolves each import and
-- declaration. A re-export has a public home and a defining identity.
module Functorium.ClassNames (declareClasses) where

import Control.Monad (forM, unless)
import Data.Char (isDigit)
import Data.Data (Data)
import Data.List (nub)
import qualified Data.Map.Strict as Map
import Data.Text (Text, pack)
import GHC.Generics (Generic)
import Language.Haskell.TH
import Language.Haskell.TH.Quote (QuasiQuoter(..))
import Language.Haskell.TH.Syntax (Module(..), ModName(..), PkgName(..), dataToExpQ)

-- Ordinary TH NameG quotes discard the import path. Preserve it during
-- lookup so that the chosen source of e.g. Functor remains Data.Functor.
declareClasses :: QuasiQuoter
declareClasses = QuasiQuoter rejected rejected rejected declarations
  where rejected _ = fail "Expected a list of class declarations"

declarations :: String -> Q [Dec]
declarations quoted = do
  ModuleInfo imports <- reifyModule =<< thisModule
  resolved <- forM (words quoted) $ \qualified -> do
    cls <- lookupTypeName qualified >>= maybe (fail ("Unknown class " ++ qualified)) pure
    let qualifier = take (length qualified - length (nameBase cls) - 1) qualified
        units m = [unit | Module (PkgName unit) (ModName home) <- imports, home == m]
        -- A short import alias can stand for the declaring module.
        -- A public re-export names its import module explicitly.
        source = case (units qualifier,nameModule cls) of
          ([],Just home) -> home
          _ -> qualifier
    case units source of
      [unit] -> pure (qualifier,packageName unit,source,cls)
      _ -> fail ("Expected one import for " ++ qualified)
  let counts = Map.fromListWith (+) [(nameBase n,1::Int) | (_,_,_,n) <- resolved]
      -- Qualify only a colliding occurrence. An ordinary qualified
      -- import supplies the bare name, an alias supplies its namespace.
      identify (qualifier,pkg,source,cls) =
        let base = nameBase cls
            prefix | counts Map.! base > 1 && qualifier /= source = qualifier
                   | otherwise = ""
            label = if null prefix then base else prefix ++ "." ++ base
        in (mkName (prefix ++ base),label,pkg,source,cls)
      rows = map identify resolved
      ids = [c | (c,_,_,_,_) <- rows]
      names = [n | (_,_,_,_,n) <- rows]
      ty = mkName "ClassId"
      table = mkName "classSources"
      display = mkName "classIdentifier"
      external = mkName "ExternalClass"
  unless (nub names == names) (fail "duplicate GHC class in reading")
  unless (nub ids == ids) (fail "ambiguous public class identifier")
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
