{-# LANGUAGE CPP, OverloadedStrings #-}

module Functorium.Declarations
  ( module Functorium.Inventory
  , portableAddress, publicConstructors, constructorKey, headKey, headVariables, headLabel, unexported, publicArgument, publicPredicate, packageVersions, sourceVersions, declarations, declaration, classKinds, externalClasses, externalHomes, checkDeclaration, classLabel, className, plainParent, ancestorPositions, ancestors, parameterKind ) where

import qualified Data.Set as Set
import Data.List (elemIndex, nub)
import Data.Functor.Const (Const(..))
import Data.Functor.Identity (Identity(..))
import qualified Data.Text as Text
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import Functorium.Inventory
import qualified Language.Haskell.TH as TH
import Functorium.Reading (reading)
import qualified Functorium.Identifiers as C
import Functorium.Ty
import qualified Functorium.Variance as V

declarations :: [ClassDecl]
declarations = classRows reading

declaration :: C.ClassId -> ClassDecl
declaration = (byId Map.!)
  where byId = Map.fromList [(classId d,d) | d <- declarations]

classLabel :: C.ClassId -> Text
classLabel = C.conceptName . C.Class

className :: C.ClassId -> ClassId
className c = case lookup c sources of
  Just n -> predicateId n label
  Nothing -> LocalClass label
  where
    label = named (classLabel c)
    sources = [(k,n) | (k,_,_,n) <- C.classSources] ++ [(k,n) | (n,k) <- externalClasses]

named :: Text -> Name
named text = maybe (error "empty predicate name") id (mkName text)

externalClasses :: [(TH.Name,C.ClassId)]
externalClasses = [(n,C.ExternalClass (nameText label)) | (n,label,_,_) <- predicateHomes reading]

externalHomes :: [(TH.Name,(Text,Text))]
externalHomes = [(n,home) | (n,_,_,home) <- predicateHomes reading]

classKinds :: Map.Map ClassId [Kind]
classKinds = Map.fromList $
  [(className (classId d),[kind | Binder _ kind <- parameters d]) | d <- declarations] ++
  [(predicateId n label,ks) | (n,label,ks,_) <- predicateHomes reading]

-- Class variables and method variables are distinct scopes. Check each
-- superclass at the full applied type, including any quantified arguments.
checkDeclaration :: ClassDecl -> Either (KindRule,KindError) ()
checkDeclaration decl = do
  let check = inferKindWith (Just classKinds) (parameters decl)
  _ <- check (unit Product)
  mapM_ (\s@(Super bs cls xs) -> check (Quant Universal bs (premises s ++ [Class (className cls) xs]) (unit Product))) (parents decl)
  mapM_ (\(MethodDecl _ t) -> check t) (methods decl)

-- An applied or locally quantified constraint belongs in the declaration,
-- but cannot supply its class directly at the child's parameters.
plainParent :: Super -> Bool
plainParent s@(Super bs _ args) = null bs && null (premises s) && all bare args
  where
    bare (App (Var _) []) = True
    bare _ = False

-- Track how each ancestor receives the original class arguments.
-- A path can permute, repeat or project parameters at every step.
ancestorPositions :: C.ClassId -> [(C.ClassId,[Int])]
ancestorPositions cls = nub
  [(a,map (via !!) ix)
  | s@(Super _ p args) <- parents d, plainParent s
  , Just via <- [traverse position args]
  , (a,ix) <- (p,[0..length via-1]) : ancestorPositions p]
  where
    d = declaration cls
    position (App (Var x) []) = elemIndex x [v | Binder v _ <- parameters d]
    position _ = Nothing

ancestors :: C.ClassId -> [C.ClassId]
ancestors = nub . map fst . ancestorPositions

-- A class constraint licenses an action only for the parameter to
-- which it applies. Follow that parameter through direct superclasses.
parameterKind :: ClassDecl -> Binder -> Kind
parameterKind owner (Binder x (Arrow _ Type Type)) = Arrow actions Type Type
  where
    actions = V.tabulate (\p -> supplies p owner x)
    supplies p d y = classId d == base p || or
      [ supplies p parent z
      | s@(Super _ cls args) <- parents d, plainParent s
      , let parent = declaration cls
      , (Binder z _, App (Var arg) []) <- zip (parameters parent) args, y == arg ]
    base V.Positive = C.Functor
    base V.Negative = C.Contravariant
parameterKind _ (Binder _ kind) = kind

-- Cabal supplies the actual version of each package visible to the splice.
packageVersions :: [(C.Package, Text)]
packageVersions =
  [ (C.Base, VERSION_base)
  , (C.Semigroupoids, VERSION_semigroupoids)
  , (C.ComonadPackage, VERSION_comonad)
  , (C.ContravariantPackage, VERSION_contravariant)
  , (C.ProductProfunctors, VERSION_product_profunctors)
  , (C.Profunctors, VERSION_profunctors)
  , (C.InvariantPackage, VERSION_invariant)
  , (C.FunctorCombinators, VERSION_functor_combinators)
  , (C.SemialignPackage, VERSION_semialign)
  , (C.Keys, VERSION_keys)
  , (C.Adjunctions, VERSION_adjunctions)
  , (C.WitherablePackage, VERSION_witherable)
  , (C.DistributivePackage, VERSION_distributive)
  , (C.IndexedTraversable, VERSION_indexed_traversable)
  ]

-- A re-export can lead to a compiler package outside the class inventory.
sourceVersions :: [(Text,Text)]
sourceVersions = [(C.packageName p,v) | (p,v) <- packageVersions]
#if MIN_VERSION_base(4,20,0)
  ++ [("ghc-internal", VERSION_ghc_internal)]
#endif

-- Reject a defining spelling displaced by an actual public import.
-- Keep the wire open to names a newer reader knows. A word in a module
-- name says nothing about its visibility.
portableAddress :: Text -> Bool
portableAddress t = not (Text.null (Text.strip t)) && all canonical parts
  where
    parts = Text.split (`elem` (" /()[]" :: String)) t
    canonical token = let (pkg,suffix) = Text.breakOn ":" token
                          qualified = not (Text.null pkg || Text.null suffix || Text.any (== '.') pkg)
                          name = if qualified then Text.drop 1 suffix else token
                      in (not qualified || Text.any (== '.') name) &&
                         Set.notMember name displaced

displaced :: Set.Set Text
displaced = Set.fromList [Text.pack (show n) | (n,_) <- rows] `Set.difference`
            Set.fromList [m <> "." <> Text.pack (TH.nameBase n) | (n,m) <- rows]
  where
    rows = [(n,m) | ((n,_,_),Just (_,m,_)) <- zip (constructorRows reading) (constructorKeys reading)]
        ++ [(n,m) | (n,_,_,(_,m)) <- predicateHomes reading]
        ++ valueModules reading

-- No portable key exists when even one argument uses a private type.
-- GHC's tuple and promoted list syntax are rigid literals, without
-- a named constructor to look up. Solo is a named type, unlike ().
publicConstructors :: Map.Map Constructor (Text,Text,Text)
publicConstructors = Map.fromList [(c,k) |
  ((_,c,_),Just k) <- zip (constructorRows reading) (constructorKeys reading)]

constructorKey :: (Text,Text,Text) -> Text
constructorKey (p,m,n) = p <> ":" <> m <> "." <> n

headKey :: InstanceDecl -> Maybe [Text]
headKey = headNames qualify
  where
    qualify h@(Con c)
      | let name = constructorName c
            syntax = Text.dropWhile (=='\'') name
      , name == "'[]" || name == "'(:)" ||
        maybe False (Text.all (==',')) (Text.stripPrefix "(" syntax >>= Text.stripSuffix ")") = Just h
      | otherwise = do
          key <- constructorKey <$> Map.lookup c publicConstructors
          pure (Con c { constructorName = key })
    qualify h = Just h

-- Retain diagnostic names in the private audit only. Collect every
-- unresolved constructor, even nested arguments of a public head.
unexported :: InstanceDecl -> [Text]
unexported = nub . getConst . headNames (Const . missing)
  where
    hidden = Map.fromList [(c,Text.pack (show n)) | ((n,c,_),Nothing) <-
                           zip (constructorRows reading) (constructorKeys reading)]
    missing (Con c) = maybe [] pure (Map.lookup c hidden)
    missing _ = []

-- Keep short labels. Where a collision requires qualification, show the
-- exported module rather than the implementation path from the reading.
publicArgument :: Ty -> Ty
publicArgument (App h xs) = App display (map publicArgument xs)
  where
    display | Con c <- h, "." `Text.isInfixOf` constructorName c, Just (_,m,n) <- Map.lookup c publicConstructors =
                Con c { constructorName = m <> "." <> n }
            | otherwise = h
publicArgument t = t

publicPredicate :: Constraint Ty -> Constraint Ty
publicPredicate (Class cls ts) = Class public (map publicArgument ts)
  where
    public = Map.findWithDefault cls cls predicateNames
    predicateNames = Map.fromList [(key,key) | (n,label,_,_) <- predicateHomes reading, let key = predicateId n label]
publicPredicate eq = fmap publicArgument eq

headLabel :: InstanceDecl -> [Text]
headLabel = runIdentity . headNames Identity

-- Assign variables once in first-occurrence order across all arguments.
-- An instance context must use the very same renaming as its head key.
headVariables :: InstanceDecl -> Map.Map Name Name
headVariables i = Map.fromList (zip (nub (concatMap vars (instanceArguments i))) (map singletonName ['a'..]))
  where
    vars (App h xs) = [x | Var x <- [h]] ++ concatMap vars xs
    vars _ = []

headNames :: Applicative f => (Head -> f Head) -> InstanceDecl -> f [Text]
headNames identity i = traverse (fmap renderTy . rename) args
  where
    args = instanceArguments i
    env = headVariables i
    rename (App (Var x) xs) = App (Var (env Map.! x)) <$> traverse rename xs
    rename (App h xs) = App <$> identity h <*> traverse rename xs
    rename _ = error "Unexpected binder in GHC instance head"
