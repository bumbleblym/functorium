{-# LANGUAGE PatternSynonyms #-}
-- The generated witnesses need type checking only. Avoid optimising unused witness bodies.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings, TemplateHaskell, RankNTypes, KindSignatures, DeriveFunctor, DeriveFoldable, DeriveTraversable #-}

-- | Elaborate the resolved syntax as Haskell. Each private binding must
-- type-check at its declared generality. Equality is a claim, not an Eq
-- constraint (the sides are often functions).
module Functorium.Law.Check (operationBinders, checkBook, tvName, experiments, experiment, applicationTerms, applicationPredicate, Sides (..), resolved, formSpecs, formVocabulary) where

import Functorium.Universe (localIds)
import Control.Monad (join,unless,forM,forM_)
import Data.Aeson (encode,eitherDecodeStrict')
import qualified Data.ByteString.Lazy as BL
import Data.List (nub)
import Data.Data (Data,cast,gmapT)
import Data.Kind (Type)
import qualified Data.Map.Strict as Map
import Data.Foldable (toList)
import qualified Data.List.NonEmpty as NE
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Void (Void)
import Functorium.Declarations (ClassDecl (..), pattern Super, MethodDecl (..), declaration, methodLabel, plainParent, ancestorPositions)
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Author (Argument (..), Statement, resolveLaw, resolveUses)
import Functorium.Law.Book
import Functorium.Law.Signatures
import qualified Functorium.Law.Typing as Typing
import qualified Functorium.Slots as Slots
import qualified Functorium.ProposalEvidence as P
import Functorium.LawNames (ghcName)
import qualified Functorium.Ty as T
import Functorium.Ty (Binder (..), Ty (..), Head (..))
import qualified Language.Haskell.TH as TH
import Language.Haskell.TH.Syntax (dataToExpQ, lift)

same :: a -> a -> a
same x _ = x

given :: a -> b -> b
given _ x = x

formVocabulary :: PresentationId -> [Text]
formVocabulary ExternalForm{} = error "External identifiers have no local declaration"
formVocabulary Semigroupal = ["pair"]
formVocabulary Monoidal = ["unit","pair"]
formVocabulary SumPairing = ["branch"]
formVocabulary SumUnit = ["none","branch"]
formVocabulary Join = ["join"]
formVocabulary UnitAndJoin = ["pure","join"]

-- A vocabulary extension can reuse a primitive only at the same
-- dictionary. Otherwise elaborate its equations again at the new owner.
-- A local formulation (for example, from a paper) takes precedence.
formSpecs :: PresentationId -> [Spec]
formSpecs f = shared ++ own
  where
    own = localSpecs f
    localNames = [name l | Spec _ l <- own]
    shared = [s | parent <- localIds, let ops = formVocabulary parent,
                 length ops < length (formVocabulary f), all (`elem` formVocabulary f) ops,
                 not (supplies (formOwner f) (formOwner parent)),
                 s@(Spec _ l) <- localSpecs parent, name l `notElem` localNames]

supplies :: ClassId -> ClassId -> Bool
supplies c d = any (\(p,args) -> p == d && args == [TH.StarT])
               (inherited (declaration c) [TH.StarT])

primitive :: ClassId -> Text -> ClassId
primitive c n = case [p | f <- localIds, let p = formOwner f, p /= c,
                          n `elem` formVocabulary f, supplies c p] of
  [] -> c
  [p] -> p
  _ -> error "Ambiguous presentation dictionary"

resolved :: ClassId -> [Text] -> Spec -> Law
resolved cls vocab (Spec _ statement) =
  either (error . Text.unpack) id (resolveLaw cls vocab statement)

-- Identify operation arguments by type, independently of the law, class
-- and variable names. The same binder order is used by elaborate below.
operationBinders :: TH.Q [(Text,Text,Text,[(ClassId,Text)])]
operationBinders = concat <$> mapM inspect
  [(k,c,sig,l) | (ExternalSet k,c,specs) <- proposalSpecs, Spec sig l <- toList specs]
  where
    arguments (App (Former T.Fun) [t,r]) = t : arguments r
    arguments _ = []
    free (App h xs) = [v | Var v <- [h]] ++ concatMap free xs
    free (Quant _ bs _ t) = filter (`notElem` [v | Binder v _ <- bs]) (free t)
    free Fix{} = []
    inspect (k,cls,sig,l) = do
      TH.TyConI (TH.TySynD _ [f] ty) <- TH.reify sig
      let param = TH.VarT (tvName f)
      App (Var owner) [] <- signatureTy param
      goal <- signatureTy ty
      let inputs = zip [a | ForAll vs <- premises l,a <- toList vs] (arguments (snd (T.splitUniversal goal)))
          candidates t =
            let own = case Slots.ownerBinders cls of
                  [Binder _ kind] -> Binder owner kind
                  _ -> error "Expected one operation parameter"
                variables = [Binder n T.Type | n <- nub (free t),n /= owner]
                schema = Slots.slot [own] (if null variables then t else T.quantifyTy T.Universal variables t)
            in [p | (p,(1,u)) <- Map.toList Slots.signatures, schema == u]
          groups = [(v,t,ms) | (v,t) <- inputs,owner `elem` free t,
                    App (Former T.Fun) _ <- [snd (T.splitUniversal t)],let ms = candidates t,not (null ms)]
      forM_ groups $ \(_,t,ms) -> forM_ ms $ \(c,n) -> do
        replacement <- methodTy c n [param]
        either (fail . Text.unpack) pure
          (Typing.checkTerm Map.empty (Ref (Typing.Signature replacement)) t)
      pure [(k,name l,v,ms) | (v,_,ms) <- groups]

-- Keep receiver information until after substitution. In particular, a
-- fixed dictionary can have exactly the spelling of the class method.
-- A transfer changes the owner context. Every remaining implicit method
-- must still select the same receiver, and GHC must accept the resulting
-- term at the destination's generality, including all local constraints.
transfers :: [(ClassId,TH.Name,TH.Info,LawF Use)] -> TH.Q [TH.Dec]
transfers statements = do
  -- Reify each builtin's prerequisites once. A law's selected dictionary
  -- and local binders, in contrast, belong to that particular signature.
  let builtins law = [b | (_,b@Builtin{}) <- toList law]
      symbols = Map.fromList [(b,()) | (_,_,_,l) <- statements, b <- builtins l]
  constraints <- Map.traverseWithKey (\b () -> do
    info <- global b >>= TH.reify
    pure $ case info of
      TH.VarI _ (TH.ForallT _ cx _) _ -> map headOf cx
      TH.ClassOpI _ (TH.ForallT _ cx _) _ -> map headOf cx
      _ -> []) symbols
  let plans = concatMap (plan constraints) statements
  bindings <- forM (zip [0::Int ..] plans) $ \(i,((_,_,_,(dst,_)),info,l)) ->
    elaborate Nothing info dst False False (TH.mkName ("Transfer" ++ show i)) l
  -- Only the receipts become data. Emit one literal instead of generating
  -- Haskell syntax for every character of every method and law name.
  let key = TH.mkName "checkedParallels"
      rows = [r | (r,_,_) <- plans]
      bytes = BL.toStrict (encode rows)
  unless (eitherDecodeStrict' bytes == Right rows) (fail "Transfer receipts changed during encoding")
  ty <- TH.sigD key [t| [(ClassId,Text,Slots.Method,Slots.Method)] |]
  receipts <- TH.valD (TH.varP key)
    (TH.normalB [| either error id (eitherDecodeStrict' $(lift bytes)) |]) []
  pure (ty:receipts:concat bindings)
  where
    headOf (TH.AppT a _) = headOf a
    headOf a = a
    plan constraints (c,_,info,uses) =
      let needs = concat [constraints Map.! b | (_,b@Builtin{}) <- toList uses]
          params = case info of
            TH.TyConI (TH.TySynD _ bs _) -> map tvName bs
            _ -> error "Expected a law signature"
          owner = map TH.VarT params
          receivers cls k = nub [xs | (j,xs) <- inherited (declaration cls) owner,k==j]
          primary Nothing k = receivers c k == [owner]
          primary (Just (Slot v)) _ = [v] == map TH.nameBase params
          primary _ _ = False
          retained dst = all (\(k,ts) -> TH.ConT (classNameGHC (declaration k)) `notElem` needs ||
                                  ts `elem` receivers dst k) (inherited (declaration c) owner)
          mentionsOwner (Slot v) = v `elem` map TH.nameBase params
          mentionsOwner (u :$ v) = mentionsOwner u || mentionsOwner v
          mentionsOwner _ = False
          candidates = nub [(k,n) | (a,MethodRef k n) <- toList uses, primary a k]
          allowed src dst (arg,MethodRef k n)
            | src == (k,n) = primary arg k
            | Nothing <- arg = receivers c k == receivers dst k
            | Just (Slot v) <- arg, [v] == map TH.nameBase params = receivers dst k == [owner]
            | Just a <- arg, mentionsOwner a = receivers dst c == [owner]
          allowed _ _ _ = True
      in [((c,name uses,src,dest),info,fmap replace uses)
           | src <- candidates, dest@(dst,m) <- Slots.alternatives src,
             retained dst, all (allowed src dst) (toList uses),
             let replace (_,MethodRef k n) | (k,n)==src = (Nothing,MethodRef dst m)
                 replace u = u]

checkBook :: TH.Q [TH.Dec]
checkBook = do
  classes <- concat <$> sequence [prepare c False [] specs | c <- localIds, let Article _ _ specs = article c]
  parallels <- transfers classes
  originals <- emit False classes
  others <- concat <$> sequence
    ([check (formOwner f) False (formVocabulary f) (formSpecs f) | f <- localIds] ++
     [check c True [] (toList specs) | k <- localIds, let (c,specs) = transformationSpecs k] ++
     [concat <$> mapM (checkProposal c) (toList specs) | (_,c,specs) <- proposalSpecs])
  pure (parallels ++ originals ++ others)
  where
    checkProposal c (Spec sig l) = do
      uses <- checked (resolveUses c [] l)
      info <- TH.reify sig
      elaborate Nothing info c False False sig uses
    isPresentation PresentationRef{} = True
    isPresentation _ = False
    checked x = either (fail . Text.unpack) pure x
    emit isSet rows = concat <$> sequence
      [elaborate Nothing info c isSet False sig law | (c,sig,info,law) <- rows]
    check c isSet vocab specs = prepare c isSet vocab specs >>= emit isSet
    prepare c isSet vocab specs = do
      uses <- traverse (\(Spec _ statement) -> checked (resolveUses c vocab statement)) specs
      unless (null vocab || all (any (isPresentation . snd) . toList) uses)
        (fail "A presentation equation must mention a presented operation")
      _ <- checked (uniqueLaws (map (fmap snd) uses))
      -- An explicitly selected second instance (e.g. foldr' on lists)
      -- cannot discharge the obligation for the class under review.
      let primary = [r | law <- uses, (Nothing,r) <- toList law]
      unless (isSet || not (null vocab)) $
        checked (methodCoverage c primary (lawlessMethods c))
      forM (zip specs uses) $ \(Spec sig _,law) -> do
        info <- TH.reify sig
        pure (c,sig,info,law)

-- No verdict or source participates in elaboration. The experiment author
-- selects a signature. Its owner, law name and binders come from the book.
data Sides (f :: Type -> Type) a = Sides LawRef [String] a a
  deriving (Functor,Foldable,Traversable)

experiments :: [TH.Name] -> TH.Q [TH.Dec]
experiments signatures = concat <$> traverse generate signatures
  where
    generate key = TH.reify key >>= experiment key

experiment :: TH.Name -> TH.Info -> TH.Q [TH.Dec]
experiment key info = case Map.lookup key signatureIndex of
  Just [(c,l)] -> either (fail . Text.unpack) (elaborate Nothing info c False True key) (resolveUses c [] l)
  _ -> fail ("Expected a unique experiment signature " ++ show key)

signatureIndex :: Map.Map TH.Name [(ClassId,Statement)]
signatureIndex = Map.fromListWith (++) $
  [(sig,[(c,l)]) | c <- localIds, let Article _ _ specs = article c, Spec sig l <- specs] ++
  [(sig,[(c,l)]) | (_,c,ls) <- proposalSpecs, Spec sig l <- toList ls]

type Use = (Maybe Argument,LawIdentifier)

-- The signature supplies parameters in declaration order and any extra
-- hypotheses. Only the reified declaration supplies the owner constraint.
-- Rebind only the selected method, leaving the remaining dictionary
-- as the weakest class the terms require. GHC checks both substitutions.
mixedTerms :: ClassId -> TH.Q (ClassId,Text,[(TH.Name,LawF Use)])
mixedTerms owner = do
  let d = declaration owner
      applied t = case snd (T.splitUniversal t) of
        App (Former T.Fun) [App f [a],App (Former T.Fun) [App g [b],App h [c]]] ->
          f == g && f == h && a == T.fun b c
        _ -> False
  [base] <- pure [c | e@(Super _ c _) <- parents d, plainParent e]
  [op] <- pure [methodLabel m | m@(MethodDecl _ t) <- methods d, applied t]
  let Article _ _ specs = article owner
  mixed <- fmap concat $ mapM (\(Spec sig l) -> do
    uses <- either (fail . Text.unpack) pure (resolveUses owner [] l)
    let rs = [(c,m) | (Nothing,MethodRef c m) <- toList uses]
    pure [(sig,uses) | (owner,op) `elem` rs, any ((==base) . fst) rs]) specs
  unless (not (null mixed)) (fail "No mixed terms in application family")
  pure (base,op,mixed)

applicationTerms :: ClassId -> TH.Q [TH.Dec]
applicationTerms owner = do
  (base,op,mixed) <- mixedTerms owner
  fmap concat $ mapM (\(sig,uses) -> do
    info <- TH.reify sig >>= freshSignature
    elaborate (Just (base,op)) info owner False True sig uses) mixed

-- Choose the observer by the result type. Reify the book signature
-- so the inclusion test and the code running the laws cannot drift.
applicationPredicate :: ClassId -> TH.ExpQ
applicationPredicate owner = do
  (_,_,mixed) <- mixedTerms owner
  let plain (TH.ForallT _ _ t) = plain t
      plain (TH.AppT (TH.AppT TH.ArrowT _) t) = plain t
      plain TH.VarT{} = True
      plain _ = False
      checks op eq p q = TH.listE [do
        let fn = TH.mkName ("slot_" ++ TH.nameBase sig)
        TH.TyConI (TH.TySynD _ _ ty) <- TH.reify sig
        let observeWith = if plain ty then [| (==) |] else eq
        [| case $(TH.varE fn) $op $p $q of Sides _ _ l r -> $observeWith l r |]
        | (sig,_) <- mixed]
  [| \op eq p q -> foldr (\test rest -> rest `seq` (test && rest)) True
       $(checks [|op|] [|eq|] [|p|] [|q|]) |]

-- A second use of a reified synonym carries the very same GHC uniques.
-- Give each slot its own quantified variables, including occurrences in
-- kinds and constraints. Otherwise Haddock emits duplicate local anchors
-- at the two splices, even though the declarations type-check.
freshSignature :: TH.Info -> TH.Q TH.Info
freshSignature info@(TH.TyConI (TH.TySynD _ bs body)) = do
  let locals = map tvName bs ++ case body of
        TH.ForallT vs _ _ -> map tvName vs
        _ -> []
  fresh <- mapM (TH.newName . TH.nameBase) locals
  let table = Map.fromList (zip locals fresh)
      rename :: Data a => a -> a
      rename x = case cast x >>= (`Map.lookup` table) >>= cast of
        Just y -> y
        Nothing -> gmapT rename x
  pure (rename info)
freshSignature _ = fail "Expected a slot signature"

elaborate :: Maybe (ClassId,Text) -> TH.Info -> ClassId -> Bool -> Bool -> TH.Name -> LawF Use -> TH.Q [TH.Dec]
elaborate slot info cls transformation observe sig (Law labelName ps (Conclusion x y rest)) = do
  (params,body) <- case info of
    TH.TyConI (TH.TySynD _ bs ty) -> pure (map tvName bs,ty)
    _ -> fail ("Expected a law signature, got " ++ TH.pprint info)
  let d = declaration (maybe cls fst slot)
      arity = length (parameters d)
      owner = map TH.VarT (take arity params)
      (vs,extra,result) = case body of
        TH.ForallT bs cx t -> (bs,cx,t)
        t -> ([],[],t)
      constraint = foldl TH.AppT (TH.ConT (classNameGHC d))
      contexts = constraint owner : [constraint (map TH.VarT (drop arity params)) | transformation]
      binders = map (`TH.PlainTV` TH.SpecifiedSpec) params ++ vs
      ty = TH.ForallT binders (contexts ++ extra) result
      target (Slot v) = case [n | b <- binders, let n = tvName b, TH.nameBase n == v] of
        [n] -> pure (TH.VarT n)
        _ -> fail ("Unknown law parameter " ++ v)
      target (Fixed n) = pure (TH.ConT n)
      target (f :$ a) = TH.AppT <$> target f <*> target a
      scope = inherited d owner
      receiver c arg = case arg of
          Just (Fixed n) | n == ''(->) ->
            fail "Quote the function combinator as a builtin"
          Just a -> (:[]) <$> target a
          Nothing -> case nub [xs | (k,xs) <- scope, c == k] of
            [xs] -> pure xs
            _ -> fail ("Select a unique instance of " ++ show c ++ " in " ++ TH.nameBase sig)
      apply c arg label = receiver c arg >>= \ts -> methodAt ts c label
      arrows = map builtin [QBoth,QFirst,QSecond,QFirstP,QSecondP,QRightArrow,QLeftArrow,QSplit]
      typed (arg,r) = case r of
        Local v -> pure (Typing.Definition v)
        MethodRef c label -> Typing.Signature <$> (receiver c arg >>= methodTy c label)
        Specialised c label _ -> Typing.Signature <$> (receiver c arg >>= methodTy c label)
        PresentationRef _ n -> case owner of
          [f] -> Typing.Signature <$> presentedTy f n
          _ -> fail "Expected one presentation parameter"
        Builtin{} -> do
          n <- global r
          Typing.Signature <$> globalTy n [TH.ArrowT | r `elem` arrows]
      term (Natural v) = TH.litE (TH.integerL (toInteger v))
      term (Variable v) = TH.varE (local v)
      term (Ref (_,Local v)) = TH.varE (local v)
      term (Ref (arg,Specialised c label _)) = apply c arg label
      term (Ref (Nothing,MethodRef c label))
        | c == cls, Just (_,op) <- slot, label == op =
            TH.appE (TH.varE 'P.runApplication) (TH.varE argument)
      term (Ref (arg,MethodRef c label)) = apply c arg label
      term (Ref (_,PresentationRef c label)) = case owner of
        [t] -> presentation t (primitive c label) label
        _ -> fail "Expected one presentation parameter"
      term (Ref (_,b@(Builtin _ (Global _ k)))) = do
        q <- global b
        if b `elem` arrows
          then pure (TH.AppTypeE (TH.VarE q) TH.ArrowT)
          else maybe TH.varE (const TH.conE) k q
      term (f :@ a) = TH.appE (term f) (term a)
      term (Lambda pats e) = TH.lamE (map (pat . fmap snd) (NE.toList pats)) (term e)
      -- A signature can be shared by presentations at different dictionaries.
      binding = TH.mkName ("_law_" ++ TH.nameBase sig ++ "_" ++ show cls)
      argument = TH.mkName "_slot"
      args = [TH.varP (local v) | ForAll ns <- ps, v <- toList ns]
      sides = foldl equate (term x) (map term (y:rest))
      equate a b = [| same $a $b |]
      premise (Define v e) rhs =
        TH.letE [TH.valD (TH.varP (local v)) (TH.normalB (term e)) []] rhs
      premise (Assuming a b) rhs = [| given $(equate (term a) (term b)) $rhs |]
      premise (Strict e) rhs = [| given $(term e) $rhs |]
      premise (Transformation _ e) rhs = [| given $(term e) $rhs |]
      premise ForAll{} rhs = rhs
  unless (length params == (if transformation then 2 else 1) * arity)
    (fail ("Wrong number of owner parameters for " ++ TH.nameBase sig))
  unless observe $ do
    goal <- signatureTy result
    let statement = Law labelName ps (Conclusion x y rest)
    syntax <- traverse typed statement
    subst <- equalities extra
    let refine (Typing.Signature t) = Typing.Signature (subst t)
        refine v = v
    let verify context tree = case Typing.checkLaw (subst goal) (fmap refine tree) of
          Left msg -> TH.reportError (TH.nameBase sig ++ context ++ ": " ++ Text.unpack msg)
          Right () -> pure ()
    verify "" syntax
  let define n t rhs = [TH.sigD n (pure t), TH.funD n [TH.clause args (TH.normalB (foldr premise rhs ps)) []]]
      -- Keep the checked tree as the sole implementation of both sides.
      -- The observation function returns them at the same instantiation.
      pair 0 t | [f] <- owner = TH.AppT (TH.AppT (TH.ConT ''Sides) f) t
      pair k (TH.AppT (TH.AppT TH.ArrowT a) b) = TH.AppT (TH.AppT TH.ArrowT a) (pair (k-1) b)
      pair _ _ = error "Expected an argument for each law binder"
      resultPair = TH.ForallT binders (contexts ++ extra) (pair (length args) result)
  whenObserve <- if not observe then pure [] else do
    unless (null rest && all unconditional ps) (fail "Use an unconditional binary observation")
    let names = [Text.unpack v | ForAll vs' <- ps, v <- toList vs']
        n = Text.unpack labelName
        subject = case [k | (k,_,ls) <- proposalSpecs, Spec s _ <- toList ls, s == sig] of
          [] -> [| ClassOwner $(dataToExpQ (const Nothing) cls) |]
          [k] -> [| SetOwner $(dataToExpQ (const Nothing) k) |]
          _ -> fail "Ambiguous proposal owner"
        rhs = [| Sides (LawRef $subject (Text.pack n)) names $(term x) $(term y) |]
    pure $ case (slot,owner) of
      (Just _,[f]) ->
        let n' = TH.mkName ("slot_" ++ TH.nameBase sig)
            input = TH.AppT (TH.ConT ''P.Application) f
            ty' = TH.ForallT binders (contexts ++ extra)
                    (TH.AppT (TH.AppT TH.ArrowT input) (pair (length args) result))
        in [TH.sigD n' (pure ty'),TH.funD n' [TH.clause (TH.varP argument:args)
              (TH.normalB (foldr premise rhs ps)) []]]
      _ -> define (TH.mkName ("observe_" ++ TH.nameBase sig)) resultPair rhs
  sequence (if observe then whenObserve else define binding ty sides)
  where
    unconditional ForAll{} = True
    unconditional Define{} = True
    unconditional _ = False

tvName :: TH.TyVarBndr flag -> TH.Name
tvName (TH.PlainTV n _) = n
tvName (TH.KindedTV n _ _) = n

-- Carry the actual parameters through each bare superclass edge. This
-- matters for e.g. ComonadStore s w => Comonad w and Adjunction f u.
inherited :: ClassDecl -> [TH.Type] -> [(ClassId,[TH.Type])]
inherited d ts = (classId d,ts) :
  [(k,map (ts !!) positions) | (k,positions) <- paths Map.! classId d]

-- Cache positions only. Instantiate them with this law's own GHC
-- names, retaining distinct paths that supply different arguments.
paths :: Map.Map ClassId [(ClassId,[Int])]
paths = Map.fromList [(c,ancestorPositions c) | c <- localIds]

local :: Text -> TH.Name
local = TH.mkName . ("v_" ++) . Text.unpack

global :: LawIdentifier -> TH.Q TH.Name
global (Builtin n (Global m _)) = maybe (fail ("Missing quote " ++ show (m,n))) pure (ghcName m n)
global x = fail ("Expected a quoted name " ++ show x)

pat :: Pattern LawIdentifier -> TH.PatQ
pat (Parameter n) = TH.varP (local n)
pat Wildcard = TH.wildP
pat (Lazy p) = TH.tildeP (pat p)
pat (Match c ps) = global c >>= \n -> TH.conP n (map pat ps)

presentation :: TH.Type -> ClassId -> Text -> TH.ExpQ
presentation f Apply "pair" = [| \x y -> $(methodAt [f] Apply "<.>") ((,) <$> x) y |]
presentation f Applicative "pair" = [| \x y -> $(methodAt [f] Applicative "<*>") ((,) <$> x) y |]
presentation f Applicative "unit" = [| $(methodAt [f] Applicative "pure") () |]
presentation f Alt "branch" = [| \x y -> $(methodAt [f] Alt "<!>") (Left <$> x) (Right <$> y) |]
presentation f Plus "none" = [| $(methodAt [f] Plus "zero") :: $(pure f) Void |]
presentation f Bind "join" = [| \x -> $(methodAt [f] Bind "join") x |]
presentation f Monad "join" = TH.appTypeE [| join |] (pure f)
presentation _ c n = fail ("Unknown operation " ++ show (c,n))

methodAt :: [TH.Type] -> ClassId -> Text -> TH.ExpQ
methodAt ts c label = do
  unless (length ts == length (parameters (declaration c))) (fail "Method argument count")
  case [q | m@(MethodDecl q _) <- methods (declaration c), methodLabel m == label] of
    [q] -> pure (foldl TH.AppTypeE (TH.VarE q) ts)
    _ -> fail ("No unique method " ++ show (c,label))
