{-# LANGUAGE OverloadedStrings, DeriveDataTypeable, PatternSynonyms, ViewPatterns #-}

-- | Public declarations in the vocabulary of the signature language.
module Functorium.Inventory where

import Data.Data (Data)
import Data.Text (Text)
import Data.Maybe (fromMaybe)
import qualified Data.Text as Text
import qualified Functorium.Identifiers as C
import Functorium.Ty
import qualified Language.Haskell.TH as TH

-- Instance heads and quoted values have an additional portability contract.
-- It applies to those spellings, never to the selection of a class home.
portableAddress :: Text -> Bool
portableAddress t = not (Text.null (Text.strip t)) && not (any (`Text.isInfixOf` t)
  ["-internal:", "-internal-", ":Internal.", ".Internal."])

data Reading = Reading
  { constructorRows :: [(TH.Name,Constructor,Origin)]
  , constructorKeys :: [Maybe (Text,Text,Text)]
  , predicateHomes :: [(TH.Name,Name,[Kind],(Text,Text))]
  , valueModules :: [(TH.Name,Text)]
  , classRows :: [ClassDecl]
  } deriving (Data,Eq)

data Origin = Fields | Abstract | Family deriving (Data,Eq,Show)

data ClassDecl = Decl
  { classId :: C.ClassId
  , classNameGHC :: TH.Name
  , classPackage :: C.Package
  , classModule :: Text
  , parameters :: [Binder]
  , inferredKinds :: [Binder]
  , associatedTypes :: [Associated]
  , parents :: [Super]
  , dependencies :: [(Text,Text)]
  , methods :: [MethodDecl]
  , instanceDecls :: [InstanceDecl]
  } deriving (Data,Eq,Show)

data Associated = Associated TH.Name [Binder] Kind deriving (Data,Eq,Show)

data MethodDecl = MethodDecl TH.Name Ty deriving (Data,Eq,Show)

-- Parent and instance premises have identical scope. A superclass
-- must conclude with a class dictionary. A prerequisite can also
-- conclude with equality, or simply assume a constraint variable.
data Quantified a = Under [Binder] [Condition] a deriving (Data,Eq,Ord,Show)
type Condition = Constraint Ty
type Super = Quantified (C.ClassId,[Ty])
data Requirement = Needed (Quantified Condition) | Assumes Ty deriving (Data,Eq,Ord,Show)

premises :: Quantified a -> [Constraint Ty]
premises (Under _ ps _) = ps

-- Only reification introduces a compiler identity. There is no inverse
-- lookup from the label used to show a predicate to a reader.
predicateId :: TH.Name -> Name -> ClassId
predicateId n = DeclaredClass (field TH.nameModule) (Text.pack (TH.nameBase n)) (field TH.namePackage)
  where field get = Text.pack (fromMaybe (error ("Unresolved class " ++ show n)) (get n))

-- The declaration-facing patterns keep binder-only projections small.
-- Check 'plainParent' before following a superclass edge.
pattern Super :: [Binder] -> C.ClassId -> [Ty] -> Super
pattern Super bs cls args <- Under bs _ (cls,args)
  where Super bs cls args = Under bs [] (cls,args)
{-# COMPLETE Super #-}

pattern Requires :: [Binder] -> [Constraint Ty] -> Constraint Ty -> Requirement
pattern Requires bs cs goal = Needed (Under bs cs goal)
{-# COMPLETE Requires, Assumes #-}

-- Variables in an instance head bind the same occurrences in its context.
data InstanceDecl = InstanceDecl
  { instanceContext :: [Requirement]
  , instanceClass :: C.ClassId
  , instanceArguments :: [Ty]
  } deriving (Data,Eq,Ord,Show)

methodLabel :: MethodDecl -> Text
methodLabel (MethodDecl n _) = Text.pack (TH.nameBase n)
