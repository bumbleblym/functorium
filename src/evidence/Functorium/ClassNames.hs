{-# LANGUAGE TemplateHaskell #-}

-- | Generate local class identifiers and its reading from the same
-- resolved names. The public module can differ from the defining one.
module Functorium.ClassNames (declareClasses) where

import Control.Monad (unless)
import Data.Text (Text)
import Data.Data (Data)
import qualified Data.Functor.Contravariant.Adjunction as Contra
import qualified Data.Functor.Contravariant.Rep as Contra
import qualified Data.Key as Key
import Data.List (nub)
import GHC.Generics (Generic)
import Language.Haskell.TH
import Language.Haskell.TH.Syntax (dataToExpQ)

declareClasses :: Name -> [(Name,String,Name)] -> Q [Dec]
declareClasses package sources = do
  -- The quotes have already resolved re-exports to their GHC identities.
  -- Leave class and instance reification together at the import boundary.
  let rows = [(identifier cls,pkg,modul,cls) | (pkg,modul,cls) <- sources]
      ids = [c | (c,_,_,_) <- rows]
      names = [n | (_,_,_,n) <- rows]
      ty = mkName "ClassId"
      table = mkName "classSources"
  unless (nub names == names) (fail "duplicate GHC class in reading")
  unless (nub ids == ids) (fail "ambiguous public class identifier")
  decl <- dataD (pure []) ty [] Nothing (map (`normalC` []) ids ++
    [normalC (mkName "ExternalClass") [bangType (bang noSourceUnpackedness noSourceStrictness) [t|Text|]]])
    [derivClause Nothing (map conT [''Data,''Eq,''Show,''Generic])]
  sig <- sigD table [t| [($(conT ty), $(conT package), String, Name)] |]
  values <- valD (varP table) (normalB (listE
    [ [| ($(conE c), $(conE pkg), $(stringE modul), $(dataToExpQ (const Nothing) cls)) |]
    | (c,pkg,modul,cls) <- rows ])) []
  pure [decl,sig,values]
  where
    -- Only homonyms need a namespace. Match their identities, not spellings.
    identifier n
      | n == ''Key.Zip = mkName "KeyZip"
      | n == ''Contra.Representable = mkName "ContraRepresentable"
      | n == ''Contra.Adjunction = mkName "ContraAdjunction"
      | otherwise = mkName (nameBase n)
