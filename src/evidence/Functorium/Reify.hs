{-# LANGUAGE TemplateHaskell #-}

-- | One account of class declarations, instance contexts and witness types.
module Functorium.Reify
  ( readCatalogue, validClosure, publicHome, valueHome, inClosure, Names, variables, names, split, variable, binder, predicate, reifyTy, readType, named ) where

import Control.Monad (forM, unless)
import Data.Data (Data, cast, gmapQ)
import qualified Data.ByteString as BS
import Data.List (nub, sortOn, unzip4)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe, catMaybes)
import qualified Data.Set as Set
import qualified Data.Text as Text
import Data.Void (Void)
import Functorium.Constructor.Infer (directionalClasses, inferConstructors, kind)
import qualified Functorium.Identifiers as C
import Functorium.Encoding (encodeReading, decodeReading)
import Functorium.Inventory
import Functorium.Quotations (quotedNames)
import qualified Functorium.Ty as T
import Language.Haskell.TH
import Language.Haskell.TH.Syntax (lift, NameSpace(TcClsName))

type Names = [(Name,T.Head)]
type ClassNames = [(Name,C.ClassId)]
type Constructors = Map.Map Name T.Constructor

named :: String -> T.Name
named = fromMaybe (error "empty GHC name") . T.mkName . Text.pack

variable :: TyVarBndr flag -> Name
variable (PlainTV n _) = n
variable (KindedTV n _ _) = n

binder :: Applicative f => TyVarBndr flag -> f T.Binder
binder b = T.Binder (named (nameBase (variable b))) <$> case b of
  PlainTV _ _ -> pure T.Type
  KindedTV _ _ k -> kind k

split :: Type -> ([TyVarBndr Specificity],Cxt,Type)
split (ForallT bs cs t) = let (ns,ds,r) = split t in (bs ++ ns,cs ++ ds,r)
split t = ([],[],t)

unwind :: Type -> (Type,[Type])
unwind = go []
  where
    go xs (AppT f t) = go (t:xs) f
    go xs (SigT t _) = go xs t
    go xs (ParensT t) = go xs t
    go xs t = (t,xs)

-- Traverse type arguments, never the class head of a predicate. There
-- are no roots supplied solely to support variance inference.
mentions :: Type -> [Name]
mentions (ForallT _ cs t) = concatMap predicateNames cs ++ mentions t
mentions t = case unwind t of
  (h,xs) -> [n | ConT n <- [h]] ++ [''[] | h == ListT] ++ [tupleTypeName 1 | h == TupleT 1] ++ concatMap mentions xs

predicateNames :: Type -> [Name]
predicateNames t = concatMap predicateNames cs ++ concatMap mentions (snd (unwind body))
  where (_,cs,body) = split t

-- Prefer public spellings. Disambiguate colliding names with their
-- defining module, including the unrelated Sum and Product functors.
type Homes = Map.Map String String

packageOf :: Homes -> Name -> String
packageOf homes n = case namePackage n >>= (`Map.lookup` homes) of
  Just pkg -> pkg
  Nothing -> error ("No installed unit for " ++ show n ++ " " ++ show (namePackage n))

labels :: Homes -> Map.Map Name C.ClassId -> [Name] -> Q [(Name,Text.Text)]
labels homes families ns = forM ns $ \n -> do
  public <- lookupTypeName (nameBase n)
  pure (n,Text.pack (label public n))
  where
    modules = Map.fromListWith (+) [(show n,1::Int) | n <- ns]
    counts = Map.fromListWith (+) [(nameBase n,1::Int) | n <- ns]
    label public n
            | n == ''[] = "[]"
            | Just cls <- Map.lookup n families, Map.lookup (nameBase n) counts /= Just 1 =
                case C.classNamespace cls of
                  "" -> nameBase n
                  prefix -> prefix ++ "." ++ nameBase n
            | Just n == public = nameBase n
            | Map.lookup (nameBase n) counts == Just 1 = nameBase n
            | Map.lookup (show n) modules == Just 1 = show n
            | otherwise = packageOf homes n ++ ":" ++ show n

predicate :: ClassNames -> Constructors -> Names -> Type -> Either String (T.Constraint T.Ty)
predicate classes heads scope t = case unwind t of
  (EqualityT,[x,y]) -> equal x y
  (ConT c,[x,y]) | nameBase c == "~" -> equal x y
  (ConT c,args) -> T.Class (predicateId c (classLabel c)) <$> traverse raw args
  _ -> Left ("unsupported predicate " ++ pprint t)
  where
    raw = reifyTy heads False scope
    equal x y = T.Equal <$> raw x <*> raw y
    classLabel = predicateLabel classes

predicateLabel :: ClassNames -> Name -> T.Name
predicateLabel classes c = case lookup c classes of
      Just cls -> named (Text.unpack (C.conceptName (C.Class cls)))
      Nothing -> named (show c)

reifyTy :: Constructors -> Bool -> Names -> Type -> Either String T.Ty
reifyTy heads _ scope t@ForallT{} = readType [(n,c) | (c,_,_,n) <- C.classSources] heads scope t
reifyTy heads structural scope t = do
  let (h,args) = unwind t
      con c = maybe (Left ("unread constructor " ++ show c)) (pure . T.Con) (Map.lookup c heads)
      rigid s = pure (T.Con (T.Constructor (Text.pack s) T.Type []))
  head' <- case h of
    VarT n -> maybe (Left ("unbound variable " ++ show n)) pure (lookup n scope)
    ArrowT -> pure (T.Former T.Fun)
    TupleT 1 -> con (tupleTypeName 1)
    TupleT 2 -> pure (T.Former (T.Tensor T.Product))
    TupleT 0 -> pure (T.Former (T.Unit T.Product))
    TupleT n -> rigid ("(" ++ replicate (n-1) ',' ++ ")")
    ConT c | c == ''Either -> pure (T.Former (T.Tensor T.Sum))
           | c == ''Void -> pure (T.Former (T.Unit T.Sum))
           | otherwise -> con c
    ListT -> con ''[]
    PromotedTupleT _ -> rigid (pprint h)
    PromotedConsT -> rigid "'(:)"
    PromotedNilT -> rigid "'[]"
    PromotedT _ -> rigid (pprint h)
    LitT _ -> rigid (pprint h)
    _ -> Left ("unsupported type " ++ pprint t)
  xs <- sequence [reifyTy heads (structural && r /= T.Nominal) scope x | (r,x) <- zip (T.rolesOf head') args]
  case (head',xs) of
    (T.Con c,[a]) | structural, Just c == Map.lookup ''[] heads ->
      let r = named "$list"
      in pure (T.Fix T.Least r (T.tensor T.Sum (T.unit T.Product)
                    (T.tensor T.Product a (T.App (T.Var r) []))))
    (T.Con c,[a]) | structural, Just c == Map.lookup ''Maybe heads ->
      pure (T.tensor T.Sum (T.unit T.Product) a)
    _ -> pure (T.App head' xs)

-- Read declaration syntax before any structural or variance projection.
-- A method's outer class variables are provided by the caller.
readType :: ClassNames -> Constructors -> Names -> Type -> Either String T.Ty
readType classes heads scope (ForallT bs cs t) =
  let (locals,inner) = introduce scope bs
  in T.Quant T.Universal <$> locals
       <*> traverse (predicate classes heads inner) cs <*> readType classes heads inner t
readType _ heads scope t = reifyTy heads False scope t

-- GHC identities can share a base spelling. Freshen declarations and
-- occurrences together, reserving all names already in the outer scope.
introduce :: Applicative f => Names -> [TyVarBndr flag] -> (f [T.Binder],Names)
introduce scope bs = (sequenceA [rename b n | (b,(_,T.Var n)) <- zip bs local],local ++ scope)
  where
    local = names scope (map variable bs)
    rename b n = (\(T.Binder _ k) -> T.Binder n k) <$> binder b

names :: Names -> [Name] -> Names
names scope ns = go [Text.unpack (T.nameText x) | (_,T.Var x) <- scope] (nub ns)
  where
    go _ [] = []
    go seen (n:rest) = (n,T.Var (named x)) : go (x:seen) rest
      where
        x = fresh (0::Int)
        fresh i | candidate `elem` seen = fresh (i+1)
                | otherwise = candidate
          where candidate = nameBase n ++ if i == 0 then "" else show i

variables :: Type -> [Name]
variables (ForallT bs cs t) = filter (`notElem` map variable bs) (concatMap variables (t:cs))
variables t = case unwind t of (h,xs) -> [n | VarT n <- [h]] ++ concatMap variables xs

-- Qualify before applying display aliases. A package disambiguates
-- equal module and occurrence names from different installations.
qualified :: Name -> (Maybe String,String,Maybe String)
qualified n = (nameModule n,nameBase n,namePackage n)

type Source = (C.ClassId,C.Package,String,Name)
type Reader = ClassNames -> Constructors -> Q ClassDecl

-- A hidden module can bring additional non-orphan instances into the
-- interface cache. Check global names throughout the head and context,
-- including kinds and promoted constructors, before gathering roots.
inClosure :: Data a => Set.Set String -> a -> Bool
inClosure units x = case cast x of
  Just n -> maybe True (`Set.member` units) (namePackage n)
  Nothing -> and (gmapQ (inClosure units) x)

readClass :: Set.Set String -> ClassNames -> Source -> Q ([Name],[Name],[(Name,C.ClassId)],Reader)
readClass units classes (cls,pkg,source,n) = do
  ClassI (ClassD supers clsName bs fds ds) _ <- reify n
  unless (clsName == n) (fail ("unexpected class identity " ++ show clsName))
  let (parametersQ,scope) = introduce [] bs
  params <- parametersQ
  -- Inferred kind variables belong to the declaration even when the
  -- signature calculus specialises their occurrences to Type.
  (ks,_,_) <- split <$> reifyType n
  inferred <- traverse binder ks
  associated <- forM [h | OpenTypeFamilyD h <- ds] $ \(TypeFamilyHead f vs result _) -> do
    binders <- traverse binder vs
    k <- case result of
      NoSig -> pure T.Type
      KindSig t -> kind t
      TyVarSig b -> do T.Binder _ t <- binder b; pure t
    pure (Associated f binders k)
  let signatures = [(m,t) | SigD m t <- ds]
      dependency (FunDep [a] [b]) = pure (Text.pack (nameBase a),Text.pack (nameBase b))
      dependency d = fail ("unsupported dependency " ++ pprint d)
  deps <- traverse dependency fds
  -- A different wildcard per parameter also finds multi-parameter
  -- instances whose indices differ or whose head repeats a variable.
  args <- traverse (const (VarT <$> newName "arg")) bs
  inst <- filter (inClosure units) <$> reifyInstances n args
  let roots = concatMap predicateNames supers ++ concatMap (mentions . snd) signatures ++
              concat [concatMap predicateNames (h:ctx) | InstanceD _ ctx h _ <- inst]
      predicates t = let (_,cs,body) = split t in concatMap predicates cs ++
        [m | (ConT m,_) <- [unwind body], m `notElem` map fst classes, nameBase m /= "~"]
      methodPredicates (ForallT _ ctx t) = concatMap predicates ctx ++ methodPredicates t
      methodPredicates t = concatMap methodPredicates (snd (unwind t))
      constraints = concatMap predicates supers ++ concatMap (methodPredicates . snd) signatures ++
        [m | InstanceD _ ctx _ _ <- inst, m <- concatMap predicates ctx]
  pure (roots,constraints,[(f,cls) | Associated f _ _ <- associated],\visible heads -> do
    ps <- forM (sortOn (map qualified . mentions . bodyOf) supers) $ \s -> do
      let (locals,cs,body) = split s
      let (bindings,inner) = introduce scope locals
      case unwind body of
        (ConT p,xs) | Just parent <- lookup p classes ->
          either fail pure $ Under <$> bindings
            <*> traverse (predicate classes heads inner) cs
            <*> ((,) parent <$> traverse (reifyTy heads False inner) xs)
        _ -> fail ("uncatalogued superclass " ++ pprint s)
    ms <- forM signatures $ \(m,t) -> do
      let (locals,cs,body) = split t
      MethodDecl m <$> either fail pure (readType (classes ++ visible) heads scope (ForallT locals cs body))
    is <- forM inst $ \d -> case d of
      InstanceD _ ctx h _ | (ConT c,xs) <- unwind h, c == n -> do
        let bound = names [] (concatMap variables (h:ctx))
            requirement ty =
              let (locals,cs,body) = split ty
                  (bindings,inner) = introduce bound locals
                  readPred = predicate classes heads inner
              in case (locals,cs,unwind body) of
                ([],[],(VarT _,_)) -> Assumes <$> reifyTy heads False inner body
                _ -> Requires <$> bindings <*> traverse readPred cs <*> readPred body
        row <- either (fail . ((pprint h ++ ": ") ++)) pure $ InstanceDecl <$> traverse requirement ctx <*> pure cls
                     <*> traverse (reifyTy heads False bound) xs
        pure ((map qualified (concatMap mentions xs), instanceArguments row, instanceContext row),row)
      _ -> fail ("unsupported instance " ++ pprint d)
    pure (Decl cls n pkg (Text.pack source) params inferred associated ps deps ms (map snd (sortOn fst is))))
  where bodyOf t = let (_,_,body) = split t in body

-- The package database supplies the imports. Resolve the qualified name
-- through each alias, so a homonym can never establish a re-export.
type Export = (String,String,String)

exportOf :: [Export] -> Name -> Q (Maybe (String,String))
exportOf [] _ = pure Nothing
exportOf ((p,m,alias):ms) n = do
  let resolve = if nameSpace n == Just TcClsName then lookupTypeName else lookupValueName
  found <- resolve (alias ++ "." ++ nameBase n)
  if found == Just n then pure (Just (p,m)) else exportOf ms n

-- All exposed imports compete for an external predicate. Break ties
-- within the catalogue's packages by preferring the definition, then
-- the shortest extension of an existing public import path.
predicateHome :: Homes -> [(String,String)] -> [Export] -> Name -> Q (Maybe (String,String))
predicateHome homes imports exposed = resolve
  where
    paths = Map.fromListWith Set.union
      [(pkg,Set.fromList (prefixes path)) | (pkg,path) <- imports]
    prefixes path = [take i path | (i,'.') <- zip [0..] path] ++ [path]
    distance pkg path = length (filter (`Set.notMember` known) (prefixes path))
      where known = Map.findWithDefault Set.empty pkg paths
    ranked = sortOn (\(p,m,_) -> (distance p m, length m, m, p)) exposed
    resolve n = exportOf (sortOn priority ranked) n
      where priority (p,m,_) = (Map.notMember p paths, p /= packageOf homes n, Just m /= nameModule n)

-- Every exposed import competes. Prefer the defining package (the
-- standard library facade for wired-in units). In packages supplying a
-- class prefer a direct definition. For dependencies prefer a short
-- import and qualifier, so a facade can outrank its implementation.
publicHome :: Homes -> [Export] -> Name -> Q (Maybe (String,String))
publicHome homes modules n = exportOf (sortOn priority modules) n
  where
    unit = packageOf homes n
    wired = namePackage n == Just unit
    preferred = if wired then Text.unpack (C.packageName C.Base) else unit
    root = takeWhile (/= '.')
    qualifier = takeWhile (/= '.') . reverse
    priority (p,m,_) =
      let direct = p `Set.member` providers
          implementation = wired && Just (root m) == fmap root (nameModule n)
          cost = length m + if direct then 0 else length (qualifier m)
      in (p /= preferred, implementation, not (direct && Just m == nameModule n), cost, m, p)
    providers = Set.fromList [p | (_,p,_,_) <- C.classSources]

-- GHC's syntax constructors (for example list cons) can be quoted but
-- have no ordinary lookupValueName entry. Verify the constructor by
-- reification and its built-in result type in the exposed defining module.
valueHome :: Homes -> [Export] -> Name -> Q String
valueHome homes modules n = do
  found <- publicHome homes modules n
  case found of
    Just (_,m) -> pure m
    Nothing -> do
      info <- reify n
      case info of
        DataConI con t parent | con == n, intrinsic (result t) -> do
          let defining = [e | e@(_,m,_) <- modules, Just m == nameModule n]
          publicHome homes defining parent >>= maybe missing (pure . snd)
        _ -> missing
  where
    missing = fail ("No public export for quoted value " ++ show n)
    result t = case unwind t of
      (ForallT _ _ body,_) -> result body
      (ArrowT,[_,b]) -> result b
      (MulArrowT,[_,_,b]) -> result b
      (h,_) -> h
    intrinsic ListT = True
    intrinsic TupleT{} = True
    intrinsic _ = False

-- A compiler primitive can be written bare when no import shadows it.
-- GHC gives wired-in units the package itself as their identity.
barePredicate :: Homes -> Name -> Q Bool
barePredicate homes n = do
  found <- lookupTypeName (nameBase n)
  pure (found == Just n || (found == Nothing && namePackage n == Just (packageOf homes n)))

collect :: Homes -> [Source] -> Q ([(Name,T.Constructor,Origin)],[ClassDecl],[Name])
collect homes sources = do
  let units = Map.keysSet homes
  let classes = [(n,c) | (c,_,_,n) <- sources]
  (roots,contexts,families,readers) <- unzip4 <$> traverse (readClass units classes) sources
  let others = sortOn qualified (Set.toList (Set.fromList (concat contexts)))
  visible <- forM others $ \n -> do
    bare <- barePredicate homes n
    pure (n,C.ExternalClass (Text.pack (if bare then nameBase n else show n)))
  let ns = sortOn qualified (Set.toList (Set.fromList (concat roots)))
      -- Only directional instances contribute to abstract variance. Read
      -- those against the skeleton, then elaborate every class with solved kinds.
      directional = [r | ((_,c),r) <- zip classes readers, c `elem` map fst directionalClasses]
      elaborate rs cs = let env = Map.fromList (zip ns cs) in traverse (\readDecl -> readDecl visible env) rs
  heads <- labels homes (Map.fromList (concat families)) ns
  rows <- inferConstructors heads (elaborate directional)
  ds <- elaborate readers [c | (_,c,_) <- rows]
  pure (rows,sortOn (qualified . classNameGHC) ds,others)

validClosure :: [Export] -> [(String,String)] -> Bool
validClosure modules packages = distinct ids && distinct aliases &&
    all (\(p,_,_) -> Set.member p installed) modules &&
    all (not . null) (ids ++ concat [[p,m,a] | (p,m,a) <- modules])
  where
    ids = map fst packages
    installed = Set.fromList (map snd packages)
    aliases = [alias | (_,_,alias) <- modules]
    distinct xs = not (null xs) && length xs == Set.size (Set.fromList xs)

readCatalogue :: [Export] -> [(String,String)] -> [(C.ClassId,String,String,Name)] -> Q Exp
readCatalogue exposed packages quoted = do
  let homes = Map.fromList packages
  unless (validClosure exposed packages) (fail "Empty package closure or ambiguous public import alias")
  sources <- forM quoted $ \(cls,pkg,modul,n) -> do
    let imported = [e | e@(p,m,_) <- exposed, p == pkg, m == modul]
    found <- exportOf imported n
    unless (found == Just (pkg,modul)) (fail ("Class import does not export " ++ show n))
    pure (cls,C.knownPackage (Text.pack pkg),modul,n)
  -- Both passes read every declaration independently. Resolve exports
  -- once for the identical ordered inventory of GHC Names.
  forward@(rows,classes,contexts) <- collect homes sources
  backwards@(_,reversed,_) <- collect homes (reverse sources)
  unless (forward == backwards) $ fail $
    "reading depends on source order: " ++ show
    [(classId x,length (instanceDecls x),length (instanceDecls y))
    | (x,y) <- zip classes reversed, x /= y]
  let resolve = predicateHome homes [(pkg,m) | (_,pkg,m,_) <- quoted] exposed
  predicates <- forM contexts $ \n -> do
    (p,m) <- resolve n >>= maybe (fail ("No public export for " ++ show n)) pure
    bare <- barePredicate homes n
    -- Read the predicate kind from its GHC identity. Inferred kind
    -- variables are scoped separately from its visible arguments.
    ty <- reifyType n
    let arguments (AppT (AppT ArrowT k) rest) = (:) <$> kind k <*> arguments rest
        arguments (ForallT _ _ t) = arguments t
        arguments ConstraintT = pure []
        arguments t = fail ("Unexpected constraint kind " ++ pprint t ++ " for " ++ show n)
        label = if bare then nameBase n else m ++ "." ++ nameBase n
    ks <- arguments ty
    pure (n,named label,ks,(Text.pack p,Text.pack m))
  keys <- forM rows $ \(n,_,_) -> do
    home <- publicHome homes exposed n
    pure (fmap (\(p,m) -> (Text.pack p,Text.pack m,Text.pack (nameBase n))) home)
  values <- forM quotedNames $ \(_,n) -> do
    m <- valueHome homes exposed n
    pure (n,Text.pack m)
  let public = catMaybes keys
  unless (length public == Set.size (Set.fromList public)) (fail "Ambiguous public type identity")
  let reading = Reading rows keys predicates values classes
  let bytes = encodeReading reading
  unless (decodeReading bytes == reading) (fail "reading failed its binary round trip")
  runIO $ putStrLn ("Reading: " ++ show (length sources) ++ " classes, " ++
    show (sum (map (length . instanceDecls) (classRows reading))) ++ " instances, " ++
    show (BS.length bytes) ++ " bytes")
  [| decodeReading $(lift bytes) |]
