{-# LANGUAGE CPP, TemplateHaskell #-}

module Methods (Method, methodSignatures, className, ancestors, qualifiedSignature, signature) where

import Control.Monad (forM, unless)
import Data.Coerce (Coercible)
import Data.List (nub, sort)
import qualified Data.Text as Text
import Data.Void (Void)
import qualified Functorium as C
import Functorium.Constructors (reifiedConstructor)
import qualified Functorium.Declarations as D
import qualified Functorium.Term as T
import Language.Haskell.TH

type Method = (C.ClassId, Name)
type Names = [(Name,T.Head)]

-- Check the installed API. The site describes semialign 1.4 and
-- witherable 0.5 even when a compiler ships an older package set.
installed :: [D.ClassDecl]
installed = D.declarationsFor (D.Versions newAlign newWither)
  where
#if MIN_VERSION_semialign(1,4,0)
    newAlign = True
#else
    newAlign = False
#endif
#if MIN_VERSION_witherable(0,5,0)
    newWither = True
#else
    newWither = False
#endif

className :: C.ClassId -> Q Name
className cls = do
  let short = Text.takeWhileEnd (/= '.') (D.classLabel cls)
      qualified = Text.unpack (D.classModule (D.declaration cls) <> Text.pack "." <> short)
  lookupTypeName qualified >>= maybe (fail ("cannot resolve " ++ qualified)) pure

ancestors :: C.ClassId -> [C.ClassId]
ancestors cls = nub [a | c <- C.superclasses C.catalogue cls, a <- c : ancestors c]

-- Check identity, parameter kinds, ordered superclass applications,
-- functional dependencies, and every method (including defaults).
-- Only after checking the inventory can we project entries for indexing.
methodSignatures :: Q [(T.Term,Method)]
methodSignatures = do
  owners <- forM installed $ \d -> do
    n <- className (D.classId d)
    pure (n,D.classId d)
  unless (length (nub (map fst owners)) == length installed) (fail "duplicate class identity")
  fmap concat $ forM installed $ \decl -> do
    let cls = D.classId decl
        require label x y = unless (x == y) $
          fail (show cls ++ " " ++ label ++ " expected " ++ show x ++ ", got " ++ show y)
    either (fail . ((show cls ++ ": ") ++) . show) pure (D.checkDeclaration decl)
    owner <- className cls
    ClassI (ClassD supers actual bs fds ds) _ <- reify owner
    require "owner" owner actual
    let params = D.parameters decl
    scope <- alignBinders params bs
    parents <- forM supers $ \constraint -> do
      let (locals,cs,body) = split constraint
      unless (null cs) (fail ("unsupported implication " ++ pprint constraint))
      binders <- traverse binder locals
      let inner = zip (map tvName locals) [T.Var x | T.Binder x _ <- binders] ++ scope
      case unwind body of
        (ConT parent,args) | Just key <- lookup parent owners ->
          D.Super binders key <$> traverse (term False inner) args
        _ -> fail ("unknown superclass " ++ pprint constraint)
    require "superclasses" (map superKey (D.parents decl)) (map superKey parents)
    let parameter n = case lookup n scope of
          Just (T.Var x) -> pure (T.nameText x)
          _ -> fail ("unknown dependency " ++ show n)
    dependencies <- forM fds $ \fd -> case fd of
      FunDep [a] [b] -> (,) <$> parameter a <*> parameter b
      _ -> fail ("unsupported dependency " ++ pprint fd)
    require "functional dependencies" (sort (D.dependencies decl)) (sort dependencies)
    let methods = [(Text.pack (nameBase n),(n,t)) | SigD n t <- ds]
    require "methods" (sort [m | D.MethodDecl m _ <- D.methods decl]) (sort (map fst methods))
    forM (D.methods decl) $ \(D.MethodDecl label expected) -> do
      Just (name,local) <- pure (lookup label methods)
      let (locals,cs,body) = split local
      inner <- forM (zip locals ['a'..]) $ \(tv,letter) -> do
        x <- opaque ('$':[letter])
        T.Binder _ k <- binder tv
        pure ((tvName tv,T.Var x),T.Binder x k)
      let names = map fst inner ++ scope
      ty <- T.Quant T.Universal (map snd inner) <$> traverse (predicate names) cs <*> term False names body
      require (Text.unpack label) (schemeKey expected) (schemeKey ty)
      ClassOpI method full parent <- reify name
      require (Text.unpack label ++ " owner") owner parent
      projected <- signature cls owner full
      case T.inferKindWith (Just D.classKinds) [] projected of
        Right T.Type -> pure (projected,(cls,method))
        err -> fail (show name ++ " has an invalid projection " ++ show err)

-- Keep argument order, multiplicity and all type constructors. Only local
-- binder spelling, independent binder order and context order may vary.
schemeKey :: T.Term -> ([T.Kind], [T.Constraint T.Term], T.Term)
schemeKey (T.Quant T.Universal bs cs t) = canonical bs cs t
schemeKey t = canonical [] [] t

superKey :: D.Super -> ([T.Kind], [T.Constraint T.Term], T.Term)
superKey (D.Super bs cls args) =
  canonical bs [] (T.App (T.Var (nameOf (D.classLabel cls))) args)

canonical :: [T.Binder] -> [T.Constraint T.Term] -> T.Term -> ([T.Kind], [T.Constraint T.Term], T.Term)
canonical bs cs t = (map snd ordered,sort (map (fmap rename) cs),rename t)
  where
    vars (T.App h xs) = [x | T.Var x <- [h]] ++ concatMap vars xs
    vars _ = error "expected a monotype in the method table"
    order = nub (vars t ++ concatMap (foldMap vars) cs ++ [x | T.Binder x _ <- bs])
    ordered = [(x,k) | x <- order, T.Binder y k <- bs, x == y]
    names = zip (map fst ordered) [nameOf (Text.pack ('$':[c])) | c <- ['a'..]]
    rename (T.App (T.Var x) xs) = T.App (T.Var (maybe x id (lookup x names))) (map rename xs)
    rename (T.App h xs) = T.App h (map rename xs)
    rename _ = error "expected a monotype in the method table"

tvName :: TyVarBndr flag -> Name
tvName (PlainTV x _) = x
tvName (KindedTV x _ _) = x

binder :: TyVarBndr flag -> Q T.Binder
binder tv = T.Binder <$> opaque (nameBase (tvName tv)) <*> case tv of
  PlainTV _ _ -> pure T.Type
  KindedTV _ _ k -> toKind k
  where
    toKind (AppT (AppT ArrowT a) b) = T.Arrow T.Invariant <$> toKind a <*> toKind b
    toKind StarT = pure T.Type
    toKind (VarT _) = pure T.Type
    toKind k = fail ("unsupported kind " ++ pprint k)

alignBinders :: [T.Binder] -> [TyVarBndr flag] -> Q Names
alignBinders expected bs = do
  actual <- traverse binder bs
  let kinds xs = [k | T.Binder _ k <- xs]
  unless (kinds expected == kinds actual) $
    fail ("parameter mismatch " ++ show (expected,actual))
  pure (zip (map tvName bs) [T.Var x | T.Binder x _ <- expected])

split :: Type -> ([TyVarBndr Specificity],Cxt,Type)
split (ForallT bs cs t) = let (ns,ds,r) = split t in (bs ++ ns,cs ++ ds,r)
split t = ([],[],t)

-- Compare under the declaring class and keep all residual requirements.
signature :: C.ClassId -> Name -> Type -> Q T.Term
signature cls owner ty = do
  T.Quant q bs (T.Class _ _ : cs) t <- qualifiedSignature cls owner ty
  pure (T.Quant q bs cs t)

qualifiedSignature :: C.ClassId -> Name -> Type -> Q T.Term
qualifiedSignature cls owner ty = do
  let (bs,cs,result) = split ty
      isOwner t = fst (unwind t) == ConT owner
      decl = D.declaration cls
  case [args | c <- cs, isOwner c, let (_,args) = unwind c] of
    [args] -> do
      let params = [(n,p) | (VarT n,p) <- zip args (D.parameters decl)]
      unless (length params == length (D.parameters decl)) (fail ("invalid owner " ++ pprint ty))
      bindings <- forM (zip bs ['a'..]) $ \(tv,letter) -> do
        let n = tvName tv
            x = T.singletonName letter
        T.Binder _ k <- binder tv
        case lookup n params of
          -- The instance fixes a Type index such as i in RepeatWithIndex i f.
          Just (T.Binder param T.Type) ->
            let key = D.classLabel cls <> Text.pack "." <> T.nameText param
            in pure ((n,T.Con (T.Constructor key T.Type [])),[])
          p -> pure ((n,T.Var x),[T.Binder x (maybe k (D.parameterKind decl) p)])
      let names = map fst bindings
      ownerArgs <- traverse (term False names) args
      let declared = T.Class (nameOf (D.classLabel cls)) ownerArgs
      extra <- traverse (predicate names) (filter (not . isOwner) cs)
      T.Quant T.Universal (concatMap snd bindings) (declared:extra) <$> term True names result
    _ -> fail ("expected a single " ++ show owner ++ " constraint, got " ++ pprint ty)

unwind :: Type -> (Type,[Type])
unwind = go []
  where
    go xs (AppT f t) = go (t:xs) f
    go xs (SigT t _) = go xs t
    go xs (ParensT t) = go xs t
    go xs t = (t,xs)

predicate :: Names -> Type -> Q (T.Constraint T.Term)
predicate names t = case unwind t of
  (EqualityT,[x,y]) -> equal x y
  (ConT c,[x,y]) | nameBase c == "~" -> equal x y
  (ConT c,args) -> do
    let label = Text.pack (nameBase c)
    case [D.classId d | d <- installed, D.classLabel (D.classId d) == label] of
      [key] -> do
        actual <- className key
        unless (actual == c) (fail ("different class identity " ++ show c))
      _ -> unless (c `elem` [''Eq,''Ord,''Num,''Integral,''Coercible]) $
             fail ("unknown constraint " ++ pprint t)
    T.Class (nameOf label) <$> traverse (term False names) args
  _ -> fail ("unsupported predicate " ++ pprint t)
  where equal x y = T.Equal <$> term False names x <*> term False names y

nameOf :: Text.Text -> T.Name
nameOf text = maybe (error "empty declaration name") id (T.mkName text)

opaque :: String -> Q T.Name
opaque = pure . nameOf . Text.pack

-- Nominal arguments and predicates retain the actual written constructor.
term :: Bool -> Names -> Type -> Q T.Term
term structural names t = do
  let (h,args) = unwind t
      constructor c = maybe (fail ("unregistered type constructor " ++ show c))
                            (pure . T.Con) (reifiedConstructor c)
  head' <- case h of
    VarT n -> maybe (fail ("unbound witness variable " ++ show n)) pure (lookup n names)
    ArrowT -> pure (T.Former T.Fun)
    TupleT 2 -> pure (T.Former (T.Tensor T.Product))
    TupleT 0 -> pure (T.Former (T.Unit T.Product))
    ConT c | c == ''Either -> pure (T.Former (T.Tensor T.Sum))
           | c == ''Void -> pure (T.Former (T.Unit T.Sum))
           | otherwise -> constructor c
    ListT -> constructor ''[]
    _ -> fail ("unsupported witness type " ++ pprint t)
  xs <- sequence [term (structural && role /= T.Nominal) names x | (role,x) <- zip (T.rolesOf head') args]
  case (head',xs) of
    (T.Con c,[a]) | structural, Just c == reifiedConstructor ''[] -> do
      r <- opaque "$list"
      pure (T.Fix T.Least r (T.tensor T.Sum (T.unit T.Product)
                          (T.tensor T.Product a (T.App (T.Var r) []))))
    (T.Con c,[a]) | structural, Just c == reifiedConstructor ''Maybe -> pure (T.tensor T.Sum (T.unit T.Product) a)
    _ -> pure (T.App head' xs)
