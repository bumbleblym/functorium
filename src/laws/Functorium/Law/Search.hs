-- The generated dispatchers share this bounded search. Avoid inlining it into each signature.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE TemplateHaskell, RankNTypes, OverloadedStrings, ScopedTypeVariables #-}
-- | Bounded falsification. Generate applications from the signature, and
-- discover concrete dictionaries from the same inventory as the atlas.
-- Unsupported shapes do not give rise to agreements.
module Functorium.Law.Search (compileSearch, Trial, discrepancies, coverageOf) where

import Functorium.Law.Examples (observe_Crosswalk_Identity)
import Functorium.Domains
import qualified Functorium.Law.Shapes as G
import Data.Typeable (Typeable)
import Functorium.Universe (localIds)
import Control.Applicative (empty,Alternative)
import Control.Exception (ErrorCall (..), IOException, catch, throwIO, evaluate)
import Control.Monad (forM,filterM)
import Data.Foldable (toList)
import Data.List (find,sortOn)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Maybe (mapMaybe,catMaybes)
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Functorium.Constructors as C
import Functorium.Declarations
import Functorium.Identifiers (ClassId(Crosswalk), classSources)
import Functorium.Law hiding (name)
import Functorium.Law.Book
import Functorium.Law.Author (resolveUses)
import Functorium.Law.Check
import qualified Functorium.Ty as T
import qualified Language.Haskell.TH as H
import Language.Haskell.TH.Syntax (lift)

type Samples a = [(Text,a)]
data Kit f = Kit (forall a. a -> Maybe (f a)) (forall a. Samples (f a)) (f Bool -> IO Text)

-- Observing the first few elements avoids forcing an infinite pure.
-- A prefix difference refutes equality. Agreement proves nothing beyond it.
foldKit :: forall f. (Applicative f,Foldable f) => (forall a. Samples (f a)) -> Kit f
foldKit absent = Kit inject absent (pure . Text.pack . show . take 5 . toList)
  where
    -- A bounded output cannot rescue a filter which consumes an
    -- infinite input without producing an element. Check injection first.
    finite = length (take 6 (toList (pure () :: f ()))) <= 5
    inject x = if finite then Just (pure x) else Nothing

effectKit :: Kit IO
effectKit = Kit (Just . pure) [("userError",throwIO (userError "probe")),("ErrorCall",throwIO (ErrorCall "probe"))] run
  where
    run action = ((Text.pack . show <$> action)
      `catch` (\(e :: IOException) -> pure (Text.pack (show e))))
      `catch` (\(ErrorCall msg) -> pure ("ErrorCall " <> Text.pack msg))

values :: Kit f -> Samples a -> Samples (f a)
values (Kit inject absent _) xs = [(Text.append "pure " n,y) | (n,x) <- xs, Just y <- [inject x]] ++ absent

bits :: Samples Bool
bits = [("False",False),("True",True)]
strings :: Samples String
strings = [("\"probe\"","probe"),("\"\"","")]
functions :: Samples b -> Samples (a -> b)
functions xs = [(Text.append "const " n,const x) | (n,x) <- xs]

-- Exercise all functions on a two-point domain. In particular, a
-- constant-only test misses argument swaps and lost dependencies.
tables :: Samples b -> Samples (Bool -> b)
tables xs = functions xs ++ [("False ↦ " <> x <> ", True ↦ " <> y, \v -> if v then b else a)
            | (x,a) <- xs, (y,b) <- xs, x /= y]

applyAt :: Sides f (a -> b) -> a -> Sides f b
applyAt pair x = fmap ($ x) pair

data Trial = Trial LawRef [Text] Int (Maybe Observation)

-- Keep the failing evaluation's identity even when a consumer drops
-- the observation and the carrier projection together.
coverageOf :: Trial -> (LawRef,[Text],Int,Maybe Text)
coverageOf (Trial r h n failure) = (r,h,n,caseSupport <$> failure)

discrepancies :: [Trial] -> [Observation]
discrepancies trials = [t | Trial _ _ _ (Just t) <- trials]

compareSamples :: Kit f -> [Text] -> [([Text],Sides f (f Bool))] -> IO (Maybe Trial)
compareSamples (Kit _ _ run) key xs = do
  rows <- forM xs $ \(args,Sides ref _ x y) -> do
    let inspect v = (run v >>= evaluate) `catch` (\(ErrorCall msg) -> pure ("error " <> Text.pack msg))
    left <- inspect x
    right <- inspect y
    let owner = case lawOwner ref of ClassOwner k -> classLabel k; SetOwner k -> Text.pack (show k); PresentationOwner k -> Text.pack (show k)
        statement = Text.intercalate "/" ("search" : owner : lawName ref : key)
        input = if null args then "no arguments" else Text.intercalate "; " args
    pure (ref,Observation (LawSubject ref) key input statement left right Sampled)
  case rows of
    [] -> pure Nothing
    (ref,_):_ -> pure (Just (Trial ref key (length rows) (find ((==Differs) . caseOutcome) (map snd rows))))

-- Ground variables with Bool. Build functions, strings and applications
-- structurally. The same domains serve equations of the same type.
domain :: H.Name -> [H.Name] -> H.Name -> H.Type -> Maybe H.ExpQ
domain f vars kit = go
  where
    go (H.VarT n) | n `elem` vars = Just [| bits |]
    go (H.ConT n) | n == ''String = Just [| strings |]
    go (H.AppT (H.VarT g) a) | g == f = (\xs -> [| values $(H.varE kit) $xs |]) <$> go a
    -- When the input recurs in the result it can be fed back as a
    -- fixed point. Strict tables would force the very value under
    -- construction. Keep the non-strict constants in that domain.
    go (H.AppT (H.AppT H.ArrowT (H.VarT v)) b) | v `elem` vars, not (occurs v b) =
      (\ys -> [| tables $ys |]) <$> go b
    go (H.AppT (H.AppT H.ArrowT a) b) = do
      _ <- go a
      (\ys -> [| functions $ys |]) <$> go b
    go _ = Nothing
    occurs v (H.VarT w) = v == w
    occurs v (H.AppT g x) = occurs v g || occurs v x
    occurs _ _ = False

arrows :: H.Type -> ([H.Type],H.Type)
arrows (H.AppT (H.AppT H.ArrowT a) b) = let (xs,y) = arrows b in (a:xs,y)
arrows t = ([],t)

-- Reified law contexts use the evidence library's class synonyms.
constraint :: H.Name -> H.Type -> H.Q (Maybe ClassId)
constraint f (H.AppT (H.ConT c) (H.VarT g)) | g == f = do
  info <- H.reify c
  let n = case info of
        H.TyConI (H.TySynD _ [] (H.ConT x)) -> x
        _ -> c
  pure (lookup n [(q,k) | (k,_,_,q) <- classSources])
constraint _ _ = pure Nothing

-- Intersect classes by the exact GHC head, not by the type's printed
-- name. Type variables in a head are instantiated at String only in
-- unconstrained Type positions. Other heads remain visibly untested.
heads :: Map.Map ClassId (Set.Set [Text])
heads = Map.fromList [(classId d, Set.fromList [key | i <- instanceDecls d, null (instanceContext i), Just key <- [headKey i]]) | d <- declarations]

carriers :: H.Type -> [ClassId] -> [(H.Type,[Text],H.ExpQ)]
carriers _ [] = []
carriers effect (cls:cs) = sortOn (\(_,k,_) -> k) (mapMaybe carrier (instanceDecls (declaration cls)))
  where
    same key c = Set.member key (heads Map.! c)
    lookupClass n = classId <$> find ((==n) . classNameGHC) declarations
    has key q = maybe False (same key) (lookupClass q)
    names = Map.fromList [(c,n) | (n,c) <- Map.toList C.byGHC]
    carrier i | null (instanceContext i), Just key <- headKey i, all (same key) cs,
                [T.App h args] <- instanceArguments i = do
      ty <- case h of
        T.Con c -> do
          n <- Map.lookup c names
          instantiate (H.ConT n) (T.constructorKind c) args
        T.Former (T.Tensor T.Sum) -> instantiate (H.ConT ''Either) binary args
        T.Former (T.Tensor T.Product) -> instantiate (H.TupleT 2) binary args
        _ -> Nothing
      kit <- if ty == effect then Just [| effectKit |]
        else if has key ''Applicative && has key ''Foldable
          then Just (if has key ''Alternative
                     then [| foldKit [("empty",empty)] |] else [| foldKit [] |])
          else Nothing
      pure (ty,key,kit)
    carrier _ = Nothing
    binary = T.Arrow T.Covariant T.Type (T.Arrow T.Covariant T.Type T.Type)
    instantiate ty (T.Arrow _ T.Type T.Type) [] = Just ty
    instantiate ty (T.Arrow _ T.Type k) (T.App (T.Var _) []:args) =
      instantiate (H.AppT ty (H.ConT ''String)) k args
    instantiate _ _ _ = Nothing

-- One polymorphic runner per eligible signature. The list of dictionaries
-- to apply to it is generated, including heads without a curated example.
compileSearch :: H.DecsQ
compileSearch = do
  H.VarI _ (H.AppT _ effect) _ <- H.reify 'effectKit
  candidates <- fmap catMaybes . mapM build $
    [(c,spec) | c <- localIds, let Article _ _ specs = article c, spec <- specs] ++
    -- A dictionary agreement can use the same bounded search. Slot
    -- parameters themselves require actual fillers, never constant functions.
    [(c,spec) | (_,c,specs) <- proposalSpecs, spec@(Spec _ l) <- toList specs,
                Right uses <- [resolveUses c [] l], any (maybe False (const True) . fst) (toList uses)]
  let runner = H.mkName "runSearch"
      groups = Map.fromSet (carriers effect) (Set.fromList [cs | (cs,_,_) <- candidates])
      active = Map.filter (not . null) groups
      batches = [batch | batch@(cs,_,_) <- candidates, Map.member cs active]
  H.runIO (putStrLn ("Probes: " ++ show (length batches) ++ " signatures, " ++
    show (sum [length (active Map.! cs) | (cs,_,_) <- batches]) ++ " applications via " ++
    show (sum (map length (Map.elems active))) ++ " shared carrier calls"))
  dispatch <- Map.fromList <$> mapM dispatcher (Map.toAscList active)
  let calls = [H.appE (H.varE (fst (dispatch Map.! cs))) (H.varE name) | (cs,name,_) <- batches]
  entry <- H.valD (H.varP runner) (H.normalB [| catMaybes <$> sequence (concat $(H.listE calls)) |]) []
  sig <- H.sigD runner [t| IO [Trial] |]
  shapes <- compileShapes candidates
  pure (concatMap snd (Map.elems dispatch) ++ concat [ds | (_,_,ds) <- candidates] ++ [sig,entry] ++ shapes)
  where
    -- Share dictionaries and observations, never the effects of a trial.
    -- Keep the outer list in book order and each group in instance order.
    dispatcher (cs,instances) = do
      let name = H.mkName ("dispatch" ++ concatMap (("_" ++) . show) cs)
      f <- H.newName "f"
      run <- H.newName "run"
      let constraints = [H.AppT (H.ConT (classNameGHC (declaration c))) (H.VarT f) | c <- cs]
          action = [t| IO (Maybe Trial) |]
          callback = H.forallT [H.PlainTV f H.SpecifiedSpec] (pure constraints)
                       [t| Kit $(H.varT f) -> [Text] -> $action |]
          call (ty,k,model) = [| $(H.appTypeE (H.varE run) (pure ty)) $model (map Text.pack $(lift (map Text.unpack k))) |]
      signature <- H.sigD name [t| $callback -> [$action] |]
      binding <- H.funD name [H.clause [H.varP run] (H.normalB (H.listE (map call instances))) []]
      pure (cs,(name,[signature,binding]))
    build (cls,Spec sig (Law _ ps (Conclusion _ _ []))) | all simple ps = do
      info <- H.reify sig
      kit <- H.newName "kit"
      case info of
        H.TyConI (H.TySynD _ [param] (H.ForallT vs predicates ty)) -> do
          let f = tvName param
              vars = map tvName vs
              (inputs,out) = arrows ty
          extra <- traverse (constraint f) predicates
          case (out,sequence extra,traverse (domain f vars kit) inputs) of
            (H.AppT (H.VarT g) (H.VarT v), Just cs, Just samples) | g == f && v `elem` vars ->
              make info cls sig f kit vars ps samples predicates (cls : Set.toAscList (Set.fromList cs))
            _ -> pure Nothing
        _ -> pure Nothing
    build _ = pure Nothing
    simple ForAll{} = True
    simple Define{} = True
    simple _ = False
    make info cls sig f kit vars ps samples predicates group = do
      sides <- experiment sig info
      let runner = H.mkName ("search_" ++ H.nameBase sig)
          binderCount = sum [length ns | ForAll ns <- ps]
          constraints = H.AppT (H.ConT (classNameGHC (declaration cls))) (H.VarT f) : predicates
      args <- mapM (const (H.newName "x")) samples
      labels <- mapM (const (H.newName "label")) samples
      key <- H.newName "key"
      let comps = [H.bindS (H.tupP [H.varP l,H.varP x]) xs | (l,x,xs) <- zip3 labels args samples]
          observer = H.varE (H.mkName ("observe_" ++ H.nameBase sig))
          concrete = foldl H.appTypeE observer (H.varT f : map (const [t| Bool |]) vars)
          (bound,trailing) = splitAt binderCount (map H.varE args)
          applied = foldl (\fn x -> [| applyAt $fn $x |]) (foldl H.appE concrete bound) trailing
          body = H.compE (comps ++ [H.noBindS (H.tupE [H.listE (map H.varE labels),applied])])
      signature <- H.sigD runner (H.forallT [H.PlainTV f H.SpecifiedSpec] (pure constraints)
                                    [t| Kit $(H.varT f) -> [Text] -> IO (Maybe Trial) |])
      binding <- H.funD runner [H.clause [H.varP kit,H.varP key]
                 (H.normalB [| compareSamples $(H.varE kit) $(H.varE key) $body |]) []]
      generic <- shapeRunner sig f vars constraints binderCount
      pure (Just (group, runner, sides ++ [signature,binding] ++ generic))

-- Type variables index disjoint sets of positions. Generate the sources
-- before a dependent table even in point-free (Kleisli) statements.
shapeRunner :: H.Name -> H.Name -> [H.Name] -> [H.Type] -> Int -> H.DecsQ
shapeRunner sig f vars constraints bound = do
  H.TyConI (H.TySynD _ _ (H.ForallT _ _ ty)) <- H.reify sig
  let inputs = fst (arrows ty)
  args <- mapM (const (H.newName "input")) inputs
  d <- H.newName "domain"
  label <- H.newName "label"
  let variable v = case lookup v (zip vars [0::Int ..]) of
        Nothing -> error ("Non-payload variable " ++ show v)
        Just i -> lift i
      payload (H.AppT (H.VarT h) (H.VarT v)) | h == f = Just v
      payload _ = Nothing
      table t = case arrows t of
        ([H.VarT v],out) | Just w <- payload out, v /= w -> Just v
        _ -> Nothing
      -- Ordinary arrows act as free constructors. Recursive arguments
      -- must stay non-strict, so fixed-point tests use constant maps.
      gen (H.AppT (H.VarT h) a) | h == f = [| G.inside $(H.varE d) $(gen a) |]
      gen (H.VarT v) = [| G.atom $(variable v) |]
      gen (H.ConT c) | c == ''String = [| G.choices (map snd strings) |]
      gen t | (params,out) <- arrows t, not (null params) = do
        ns <- mapM (const (H.newName "arg")) params
        let capture (H.VarT _,x) = [| G.plain $(H.varE x) |]
            capture (a,x) | Just _ <- payload a = [| G.observeInput $(H.varE d) $(H.varE x) |]
            capture _ = fail ("Unexpected function argument in " ++ show sig)
        case (table t,out) of
          (Just v,_) -> [| G.family $(variable v) $(gen out) |]
          (_,H.VarT v) | out `notElem` params -> do
            k <- H.newName "symbol"
            constructor <- H.lamE [H.varP k] (H.lamE (map H.varP ns)
               [| G.Call $(H.varE k) $(H.listE (map capture (zip params ns))) |])
            [| $(pure constructor) <$> G.fresh $(variable v) |]
          _ -> foldr (\_ rest -> [| const <$> $rest |]) (gen out) params
      gen t = fail ("No generic domain for " ++ H.pprint t)
      fn = H.mkName ("observe_" ++ H.nameBase sig)
      apply = foldl H.appTypeE (H.varE fn) (H.varT f:map (const [t| G.Point |]) vars)
      (xs,ys) = splitAt bound (map H.varE args)
      sides = foldl (\g x -> [| applyAt $g $x |]) (foldl H.appE apply xs) ys
      order [] = []
      order ts = case break (\(t,_) -> maybe True (\v -> v `notElem` produced) (table t)) ts of
          (bs,x:as) -> x:order (bs++as)
          _ -> error ("Cyclic Kleisli inputs " ++ show sig)
        where produced = [v | (t,_) <- ts, let out = snd (arrows t), v <- case out of H.VarT w -> [w]; _ -> mapMaybe payload [out]]
      program = H.doE ([H.bindS (H.varP x) (gen t) | (t,x) <- order (zip inputs args)]
                 ++ [H.noBindS [| pure $sides |]])
      runner = H.mkName ("shape_" ++ H.nameBase sig)
  signature <- H.sigD runner (H.forallT [H.PlainTV f H.SpecifiedSpec]
      (pure (H.AppT (H.ConT ''Typeable) (H.VarT f):constraints)) [t| Text -> Domain $(H.varT f) -> IO G.Run |])
  binding <- H.funD runner [H.clause [H.varP label,H.varP d]
    (H.normalB [| G.analyse $(H.varE label) $(H.varE d) (G.observeInput $(H.varE d)) $program |]) []]
  pure [signature,binding]

-- Generate each constraint group's runner list once. Only a small call
-- site supplies the dictionaries for that group at each ground type.
compileShapes :: [([ClassId],H.Name,[H.Dec])] -> H.DecsQ
compileShapes candidates = do
  let groups = Map.fromListWith (++) [(cs,[H.mkName ("shape_" ++ drop 7 (H.nameBase n))]) | (cs,n,_) <- candidates]
      cls = classNameGHC . declaration
      suite cs = H.mkName ("positions" ++ concatMap (("_" ++) . show) cs)
  suites <- forM (Map.toList groups) $ \(cs,ns) -> do
    f <- H.newName "f"
    d <- H.newName "domain"
    label <- H.newName "label"
    let constraints = [H.AppT (H.ConT c) (H.VarT f) | c <- ''Typeable : map cls cs]
        call n = [| $(H.varE n) $(H.varE label) $(H.varE d) |]
    sig <- H.sigD (suite cs) (H.forallT [H.PlainTV f H.SpecifiedSpec] (pure constraints)
      [t| Text -> Domain $(H.varT f) -> [IO G.Run] |])
    body <- H.funD (suite cs) [H.clause [H.varP label,H.varP d] (H.normalB (H.listE (map call ns))) []]
    pure [sig,body]
  batches <- forM probeDomains $ \(label,ty,domainQ) -> do
    t <- ty
    ds <- filterM (\c -> availableAt (cls c) [t]) (Set.toList (Set.fromList (Crosswalk:concat (Map.keys groups))))
    let runners = [suite cs | cs <- Map.keys groups, all (`elem` ds) cs]
    d <- H.newName "domain"
    let domainName = [| Text.pack $(lift (Text.unpack label)) |]
        call n = [| $(H.varE n) $domainName $(H.varE d) |]
        point = [ [| G.analyse $domainName $(H.varE d) (G.optional $(H.varE d))
                        (observe_Crosswalk_Identity <$> G.inside $(H.varE d) (G.atom 0)) |]
                | Crosswalk `elem` ds]
    pure [| $(H.sigE domainQ [t| IO (Domain $(pure t)) |]) >>= $(H.lamE [H.varP d]
              [| sequence ($(H.listE point) ++ concat $(H.listE (map call runners))) |]) |]
  let name = H.mkName "runShapes"
  sig <- H.sigD name [t| IO [G.Run] |]
  body <- H.valD (H.varP name) (H.normalB [| concat <$> sequence $(H.listE batches) |]) []
  pure (concat suites ++ [sig,body])
