{-# LANGUAGE DeriveDataTypeable, PatternSynonyms, ViewPatterns #-}

-- | Public declarations in the vocabulary of the signature language.
module Functorium.Inventory where

import Data.Data (Data)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Functorium.Identifiers as C
import Functorium.Ty
import qualified Language.Haskell.TH as TH

data Reading = Reading
  { constructorRows :: [(TH.Name,Constructor,Origin)]
  , constructorKeys :: [Maybe Text]
  , predicateHomes :: [(TH.Name,Name,[Kind])]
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
data Condition = Dictionary C.ClassId [Ty] | Equality Ty Ty deriving (Data,Eq,Ord,Show)
type Super = Quantified (C.ClassId,[Ty])
data Requirement = Needed (Quantified Condition) | Assumes Ty deriving (Data,Eq,Ord,Show)

premises :: Quantified a -> [Constraint Ty]
premises (Under _ ps _) = map lowerCondition ps

lowerCondition :: Condition -> Constraint Ty
lowerCondition (Dictionary c xs) = Class (classKey c) xs
lowerCondition (Equality x y) = Equal x y

classKey :: C.ClassId -> Name
classKey = maybe (error "empty predicate name") id . mkName . C.conceptName . C.Class

identifyCondition :: Constraint Ty -> Condition
identifyCondition (Equal a b) = Equality a b
identifyCondition (Class c args) = Dictionary (Map.findWithDefault (C.ExternalClass (nameText c)) c ids) args
  where ids = Map.fromList [(classKey cls,cls) | (cls,_,_,_) <- C.classSources]

-- The declaration-facing patterns keep binder-only projections small.
-- Check 'plainParent' before following a superclass edge.
pattern Super :: [Binder] -> C.ClassId -> [Ty] -> Super
pattern Super bs cls args <- Under bs _ (cls,args)
  where Super bs cls args = Under bs [] (cls,args)
{-# COMPLETE Super #-}

pattern Requires :: [Binder] -> [Constraint Ty] -> Constraint Ty -> Requirement
pattern Requires bs cs goal <- Needed (Under bs (map lowerCondition -> cs) (lowerCondition -> goal))
  where Requires bs cs goal = Needed (Under bs (map identifyCondition cs) (identifyCondition goal))
{-# COMPLETE Requires, Assumes #-}

-- Variables in an instance head bind the same occurrences in its context.
data InstanceDecl = InstanceDecl
  { instanceContext :: [Requirement]
  , instanceClass :: C.ClassId
  , instanceArguments :: [Ty]
  } deriving (Data,Eq,Ord,Show)

methodLabel :: MethodDecl -> Text
methodLabel (MethodDecl n _) = Text.pack (TH.nameBase n)
