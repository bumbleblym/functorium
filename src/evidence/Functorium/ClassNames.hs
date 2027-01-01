{-# OPTIONS_GHC -F -pgmF ./import-modules #-}
{-# LANGUAGE TemplateHaskell #-}

-- | Quote public class names together. GHC resolves each import and
-- declaration. A re-export has a public home and a defining identity.
module Functorium.ClassNames (declareClasses, exposedClass) where

import Control.Monad (forM, unless)
import Data.Data (Data)
import Data.List (nub, sortOn)
import qualified Data.Map.Strict as Map
import Data.Text (Text, pack)
import GHC.Generics (Generic)
import Language.Haskell.TH
import Language.Haskell.TH.Quote (QuasiQuoter(..))
import Language.Haskell.TH.Syntax (Module(..), ModName(..), PkgName(..), dataToExpQ, addDependentFile)

-- Retain the unit boundary through lookup. A different installed unit of
-- the same package may expose a module that this import cannot name.
type Installed = ([String],String,[String])

installedImports :: [Installed]
-- Class imports.

exposedClass :: [Installed] -> String -> String -> Maybe (String,String)
exposedClass database unit modul =
  case [(pkg,m) | (units,pkg,modules) <- database, unit `elem` units,
                  m <- modules, m == modul] of
    [home] -> Just home
    _ -> Nothing

-- Ordinary TH NameG quotes discard the import path. Preserve it during
-- lookup so that the chosen source of e.g. Functor remains Data.Functor.
declareClasses :: QuasiQuoter
declareClasses = QuasiQuoter rejected rejected rejected declarations
  where rejected _ = fail "Expected a list of class declarations"

-- Within an occurrence group prefer the shallowest public module,
-- breaking ties in favour of an eponymous module. A rival takes the
-- nearest distinguishing component, abbreviated to six letters when
-- unique. Longer components and full paths resolve abbreviated clashes.
prefixes :: [(String,String)] -> Map.Map String String
prefixes choices = case sortOn (\(m,occ) -> (length (parts m),last (parts m) /= occ,m)) choices of
  [] -> Map.empty
  ((home,_):others) -> Map.insert home "" (Map.fromList (map qualify others))
    where
      key m = case [p | p <- reverse (parts m), p `notElem` parts home] of
        p:_ -> p
        [] -> last (parts m)
      qualify (m,_) =
        let short = take 6 (key m)
            unique f = all (\(other,_) -> m == other || f m /= f other) others
        in (m, if unique (take 6 . key) then short else if unique key then key m else concat (parts m))

parts :: String -> [String]
parts name = case break (== '.') name of
  (part,[]) -> [part]
  (part,_:rest) -> part : parts rest

declarations :: String -> Q [Dec]
declarations quoted = do
  mapM_ addDependentFile ["./import-modules","ImportModules.hs","functorium-evidence.cabal"]
  ModuleInfo imports <- reifyModule =<< thisModule
  resolved <- forM (words quoted) $ \qualified -> do
    cls <- lookupTypeName qualified >>= maybe (fail ("Unknown class " ++ qualified)) pure
    let source = take (length qualified - length (nameBase cls) - 1) qualified
    case [unit | Module (PkgName unit) (ModName home) <- imports, home == source] of
      [unit] -> case exposedClass installedImports unit source of
        Just (pkg,home) -> pure (pkg,home,cls)
        Nothing -> fail ("Class import not exposed by " ++ unit ++ ": " ++ qualified)
      _ -> fail ("Expected one public module import for " ++ qualified)
  let groups = Map.map prefixes $ Map.fromListWith (++)
        [(nameBase n,[(source,nameBase n)]) | (_,source,n) <- resolved]
      identify (pkg,source,cls) =
        let base = nameBase cls
            prefix = groups Map.! base Map.! source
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
  sig <- sigD table [t| [($(conT ty), String, String, Name)] |]
  values <- valD (varP table) (normalB (listE
    [ [| ($(conE c), $(stringE pkg), $(stringE modul), $(dataToExpQ (const Nothing) cls)) |]
    | (c,_,pkg,modul,cls) <- rows ])) []
  labelSig <- sigD display [t| $(conT ty) -> Text |]
  t <- newName "t"
  labels <- funD display $
    [clause [conP c []] (normalB [|pack $(stringE label)|]) [] | (c,label,_,_,_) <- rows] ++
    [clause [conP external [varP t]] (normalB (varE t)) []]
  let namespace = mkName "classNamespace"
  prefixSig <- sigD namespace [t| $(conT ty) -> String |]
  prefixBody <- funD namespace $
    [clause [conP c []] (normalB (stringE (groups Map.! nameBase n Map.! source))) []
      | (c,_,_,source,n) <- rows] ++
    [clause [conP external [wildP]] (normalB (stringE "")) []]
  pure [decl,sig,values,labelSig,labels,prefixSig,prefixBody]
