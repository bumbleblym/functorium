{-# LANGUAGE RankNTypes, TemplateHaskell #-}

-- | One account of class declarations, instance contexts and witness types.
module Functorium.Reify
  ( readCatalogue, Names, split, variable, binder, predicate, term, readType, named ) where

import Control.Monad (forM, unless)
import Data.Char (isDigit)
import Data.Data (Data, cast)
import qualified Data.Functor.Contravariant.Rep as Contra
import qualified Data.Functor.Rep as Cov
import Data.List (nub, sort)
import qualified Data.Map.Strict as Map
import Data.Maybe (fromMaybe)
import qualified Data.Set as Set
import qualified Data.Text as Text
import Data.Void (Void)
import Functorium.Constructor.Infer (inferConstructors, kind)
import qualified Functorium.Identifiers as C
import Functorium.Inventory
import qualified Functorium.Term as T
import Language.Haskell.TH
import Language.Haskell.TH.Syntax (dataToExpQ)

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
  (h,xs) -> [n | ConT n <- [h]] ++ [''[] | h == ListT] ++ concatMap mentions xs

predicateNames :: Type -> [Name]
predicateNames t = concatMap mentions (snd (unwind body))
  where (_,_,body) = split t

-- Prefer public spellings. Disambiguate colliding names with their
-- defining module, including the unrelated Sum and Product functors.
labels :: [Name] -> Q [(Name,Text.Text)]
labels ns = forM ns $ \n -> do
  public <- lookupTypeName (nameBase n)
  pure (n,Text.pack (label public n))
  where
    modules = Map.fromListWith (+) [(show n,1::Int) | n <- ns]
    package ('-':x:_) | isDigit x = []
    package (x:xs) = x : package xs
    package [] = []
    counts = Map.fromListWith (+) [(nameBase n,1::Int) | n <- ns]
    label public n
            | n == ''[] = "[]"
            | n == ''Cov.Rep = "Rep"
            | n == ''Contra.Rep = "Contra.Rep"
            | Just n == public = nameBase n
            | Map.lookup (nameBase n) counts == Just 1 = nameBase n
            | Map.lookup (show n) modules == Just 1 = show n
            | otherwise = package (fromMaybe "" (namePackage n)) ++ ":" ++ show n

predicate :: ClassNames -> Constructors -> Names -> Type -> Either String (T.Constraint T.Term)
predicate classes heads scope t = case unwind t of
  (EqualityT,[x,y]) -> equal x y
  (ConT c,[x,y]) | nameBase c == "~" -> equal x y
  (ConT c,args) -> T.Class (classLabel c) <$> traverse raw args
  _ -> Left ("unsupported predicate " ++ pprint t)
  where
    raw = term heads False scope
    equal x y = T.Equal <$> raw x <*> raw y
    classLabel c = case lookup c classes of
      Just cls -> named (Text.unpack (C.conceptName (C.Class cls)))
      Nothing -> named (if nameBase c `elem` ["Eq","Ord","Num","Integral","Coercible"]
                         then nameBase c else show c)

term :: Constructors -> Bool -> Names -> Type -> Either String T.Term
term heads structural scope t = do
  let (h,args) = unwind t
      con c = maybe (Left ("unread constructor " ++ show c)) (pure . T.Con) (Map.lookup c heads)
      rigid s = pure (T.Con (T.Constructor (Text.pack s) T.Type []))
  head' <- case h of
    VarT n -> maybe (Left ("unbound variable " ++ show n)) pure (lookup n scope)
    ArrowT -> pure (T.Former T.Fun)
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
  xs <- sequence [term heads (structural && r /= T.Nominal) scope x | (r,x) <- zip (T.rolesOf head') args]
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
readType :: ClassNames -> Constructors -> Names -> Type -> Either String T.Term
readType classes heads scope (ForallT bs cs t) =
  let inner = names (map variable bs) ++ scope
  in T.Quant T.Universal <$> traverse binder bs
       <*> traverse (predicate classes heads inner) cs <*> readType classes heads inner t
readType _ heads scope t = term heads False scope t

-- Some GHC-generated variables in one instance share a base spelling.
-- Assign one stable distinct name per identity, visiting the head first.
names :: [Name] -> Names
names ns = go [] (nub ns)
  where
    go _ [] = []
    go seen (n:rest) = (n,T.Var (named x)) : go (x:seen) rest
      where
        x = fresh (0::Int)
        fresh i | candidate `elem` seen = fresh (i+1)
                | otherwise = candidate
          where candidate = nameBase n ++ if i == 0 then "" else show i

variables :: Type -> [Name]
variables t = case unwind t of (h,xs) -> [n | VarT n <- [h]] ++ concatMap variables xs

type Source = (C.ClassId,C.Package,String,Name)
type Reader = Constructors -> Q ClassDecl

readClass :: ClassNames -> Source -> Q ([Name],Reader)
readClass classes (cls,pkg,source,n) = do
  ClassI (ClassD supers clsName bs fds ds) _ <- reify n
  unless (clsName == n) (fail ("unexpected class identity " ++ show clsName))
  params <- traverse binder bs
  let scope = names (map variable bs)
      signatures = [(m,t) | SigD m t <- ds]
      dependency (FunDep [a] [b]) = pure (Text.pack (nameBase a),Text.pack (nameBase b))
      dependency d = fail ("unsupported dependency " ++ pprint d)
  deps <- traverse dependency fds
  -- A different wildcard per parameter also finds multi-parameter
  -- instances whose indices differ or whose head repeats a variable.
  args <- traverse (const (VarT <$> newName "arg")) bs
  inst <- reifyInstances n args
  let roots = concatMap predicateNames supers ++ concatMap (mentions . snd) signatures ++
              concat [concatMap predicateNames (h:ctx) | InstanceD _ ctx h _ <- inst]
  pure (roots,\heads -> do
    ps <- forM supers $ \s -> do
      let (locals,cs,body) = split s
      unless (null cs) (fail ("unsupported superclass " ++ pprint s))
      let inner = names (map variable locals) ++ scope
      case unwind body of
        (ConT p,xs) | Just parent <- lookup p classes ->
          either fail pure $ Super <$> traverse binder locals <*> pure parent <*> traverse (term heads False inner) xs
        _ -> fail ("uncatalogued superclass " ++ pprint s)
    ms <- forM signatures $ \(m,t) -> do
      let (locals,cs,body) = split t
      MethodDecl m <$> either fail pure (readType classes heads scope (ForallT locals cs body))
    is <- forM inst $ \d -> case d of
      InstanceD _ ctx h _ | (ConT c,xs) <- unwind h, c == n -> do
        let bound = names (concatMap variables (h:ctx))
        either fail pure $ InstanceDecl <$> traverse (predicate classes heads bound) ctx <*> pure cls
                     <*> traverse (term heads False bound) xs
      _ -> fail ("unsupported instance " ++ pprint d)
    pure (Decl cls n pkg (Text.pack source) params ps deps ms (sort is)))

readCatalogue :: [Source] -> Q [Dec]
readCatalogue sources = do
  let classes = [(n,c) | (c,_,_,n) <- sources]
  (roots,readers) <- unzip <$> traverse (readClass classes) sources
  let ns = Set.toAscList (Set.fromList (concat roots))
      readAll cs = traverse ($ Map.fromList (zip ns cs)) readers
  heads <- labels ns
  rows <- inferConstructors heads readAll
  decls <- readAll [c | (_,c,_) <- rows]
  -- Share the constructor values across thousands of instance arguments.
  let refs = [(c,mkName ("ctor" ++ show i)) | (i,(_,c,_)) <- zip [0::Int ..] rows]
  let expand :: forall a. Data a => a -> Maybe (Q Exp)
      expand x | Just s <- cast x = Just [| Text.pack $(stringE (Text.unpack s)) |]
               | Just c <- cast x, Just v <- Map.lookup c env = Just (varE v)
               | otherwise = Nothing
      env = Map.fromList refs
  unless (length refs == Set.size (Set.fromList (map (T.constructorName . fst) refs)))
    (fail "constructor label collision")
  -- Give each class its own top-level binding. The profiling code
  -- generator cannot allocate a whole catalogue in one heap check.
  ctorDefs <- forM refs $ \(c,v) -> binding v [t| T.Constructor |] (dataToExpQ textOnly c)
  (headsExpr,headDefs) <- chunks "heads" [t| (Name,T.Constructor,Origin) |] expand rows
  classDefs <- forM decls $ \d -> do
    let label = "class" ++ show (classId d)
        v = mkName label
    (is,defs) <- chunks label [t| InstanceDecl |] expand (instanceDecls d)
    header <- dataToExpQ expand d { instanceDecls = [] }
    ds <- binding v [t| ClassDecl |] [| $(pure header) { instanceDecls = $(pure is) } |]
    pure (varE v,defs ++ ds)
  mainDef <- binding (mkName "reading") [t| Reading |]
    [| Reading $(pure headsExpr) $(listE (map fst classDefs)) |]
  pure (concat ctorDefs ++ headDefs ++ concatMap snd classDefs ++ mainDef)
  where
    textOnly :: forall a. Data a => a -> Maybe (Q Exp)
    textOnly x | Just s <- cast x = Just [| Text.pack $(stringE (Text.unpack s)) |]
               | otherwise = Nothing

binding :: Name -> Q Type -> Q Exp -> Q [Dec]
binding n t e = sequence [sigD n t, valD (varP n) (normalB e) []]

-- Bound the size of each static expression independently of the number
-- of visible instances. Chunk boundaries preserve order and multiplicity.
chunks :: Data a => String -> Q Type -> (forall b. Data b => b -> Maybe (Q Exp)) -> [a] -> Q (Exp,[Dec])
chunks prefix ty expand xs = do
  parts <- forM (zip [0::Int ..] (groups xs)) $ \(i,part) -> do
    let v = mkName (prefix ++ "Chunk" ++ show i)
    ds <- binding v (appT listT ty) (dataToExpQ expand part)
    pure (varE v,ds)
  expr <- [| concat $(listE (map fst parts)) |]
  pure (expr,concatMap snd parts)
  where
    groups [] = []
    groups ys = let (part,rest) = splitAt 16 ys in part : groups rest
