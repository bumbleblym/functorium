{-# LANGUAGE DeriveDataTypeable #-}

-- | Public declarations in the vocabulary of the signature language.
module Functorium.Inventory where

import Data.Data (Data)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Functorium.Identifiers as C
import Functorium.Term
import qualified Language.Haskell.TH as TH

data Reading = Reading
  { constructorRows :: [(TH.Name,Constructor,Origin)]
  , constructorKeys :: [Maybe Text]
  , predicateHomes :: [(Name,Name)]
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
  , parents :: [Super]
  , dependencies :: [(Text,Text)]
  , methods :: [MethodDecl]
  , instanceDecls :: [InstanceDecl]
  } deriving (Data,Eq,Show)

data Super = Super [Binder] C.ClassId [Term] deriving (Data,Eq,Show)
data MethodDecl = MethodDecl TH.Name Term deriving (Data,Eq,Show)

-- A prerequisite may itself be universally quantified. Its binders
-- scope over the local premises and the conclusion only.
data Requirement = Requires [Binder] [Constraint Term] (Constraint Term)
                 | Assumes Term  -- A variable of kind Constraint, e.g. a => Dict a.
  deriving (Data,Eq,Ord,Show)

-- Variables in an instance head bind the same occurrences in its context.
data InstanceDecl = InstanceDecl
  { instanceContext :: [Requirement]
  , instanceClass :: C.ClassId
  , instanceArguments :: [Term]
  } deriving (Data,Eq,Ord,Show)

methodLabel :: MethodDecl -> Text
methodLabel (MethodDecl n _) = Text.pack (TH.nameBase n)
