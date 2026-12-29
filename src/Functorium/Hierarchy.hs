{-# LANGUAGE DeriveGeneric, OverloadedStrings, TemplateHaskell #-}
-- Project two small graphs once per export. Avoid specialising the graph and JSON traversals.
{-# OPTIONS_GHC -O0 #-}
-- | A second reading of prerequisites. No proposed constraint participates
-- in instance discovery, law resolution or the operation index.
module Functorium.Hierarchy
  ( Level(..), Delta(..), Release(..), Evidence(..), Projection(..), currentEvidence
  , project, covering, transition, requirement, MethodIndex ) where

import Control.Monad (forM_, unless, when)
import Data.Aeson
import Data.Char (isHexDigit)
import Data.Foldable (toList)
import Data.Graph (SCC(..), stronglyConnComp)
import Data.List (nub, sort, (\\))
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as M
import qualified Data.Map.Lazy as Lazy
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import qualified Functorium.Declarations as D
import qualified Functorium.Identifiers as C
import Functorium.Identifiers (ClassId)
import Functorium.Law hiding (Proposed, Release)
import Language.Haskell.TH.Syntax (lift, runIO, addDependentFile)
import qualified Data.ByteString as BS
import Functorium.Ty (Binder(..), nameText)
import System.Environment (getEnv)
import GHC.Generics (Generic)

data Release = Release { introducedOn :: Map Text Text, revision :: Text, catalogueHash :: Text, levels :: Map Text Text
                       , aliases :: [(Text,Text)], passedModels :: [(Text,[Text])], mappedFailures :: [(Text,LawRef,[Text])] }
  deriving (Eq,Show,Generic)
instance ToJSON Release
instance FromJSON Release

-- The decoder uses the publishing catalogue's binder order and pinned release.
data Evidence = Evidence
  { parameters :: Map Text [Text], previous :: Release, renames :: [(Text,Text)] }
  deriving (Eq,Show,Generic)
instance ToJSON Evidence
instance FromJSON Evidence

currentEvidence :: Evidence
currentEvidence = Evidence
  (M.fromList [(D.classLabel (D.classId d),[nameText x | Binder x _ <- D.parameters d]) | d <- D.declarations])
  (either error id (eitherDecodeStrict' $(do
    addDependentFile "published/previous.json"
    file <- runIO (getEnv "FUNCTORIUM_PREVIOUS")
    addDependentFile file
    lift =<< runIO (BS.readFile file))))
  (either error id (eitherDecodeStrict' $(do
    let file = "web/renames.json"
    addDependentFile file
    lift =<< runIO (BS.readFile file))))

type MethodIndex = Map (ClassId,Text) Text
type Arc = (Text,Text,[Text]) -- parent, child and actual arguments
-- The pin can use an older scale. Preserve its original labels, including
-- "Supported", without upgrading a historical sample to a checked law.
data Delta = Kept | Renamed Text | New | Dropped deriving (Eq,Show,Generic)
instance ToJSON Delta
instance FromJSON Delta

data Projection = Projection
  { redundantCurrent :: [Arc], suppressed :: [Arc], added :: [Arc]
  -- Slot incidence participates in the order but is not a superclass.
  , operationSlots :: Map Text Text, slotEdges :: [Arc]
  , slotParents :: Map Text [Text]
  , pairFamilies :: Map Text (Text,Text,Text,[LawRef])
  , conjunctions :: Map Text [Text]
  , ruleChanges :: Map Text Text
  , changes :: Map Text Delta
  , assessments :: Map Text (Level,Maybe Text,[Text],[([Text],Level,Finding,Expectation)])
  } deriving (Eq,Show,Generic)
instance ToJSON Projection
instance FromJSON Projection

-- The release keeps its actual keys. Translate whole class components
-- in the pinned facts once, including both endpoints of an edge.
translated :: Evidence -> Map Text Text
translated evidence = M.fromList [(rename key,key) | key <- M.keys (levels (previous evidence))]
  where
    names = M.fromList (renames evidence)
    rename key = case T.splitOn "/" key of
      tag:ids -> T.intercalate "/" (tag : [M.findWithDefault i i names | i <- ids])
      [] -> key

transition :: Evidence -> Text -> Level -> (Level,Maybe Text)
transition evidence =
  let prior = M.map ((levels (previous evidence)) M.!) (translated evidence)
  in \k l -> (l,M.lookup k prior)

requirement :: Text -> Text -> Text
requirement a b = "edge/" <> a <> "/" <> b

-- Compose substitutions on the way up. Functor f and Functor u in
-- Adjunction are distinct even when the two paths end at the same class.
covering :: Map Text [Text] -> [Arc] -> Either Text ([Arc],S.Set Arc)
covering params arcs = do
  let parents = M.fromListWith (++) [(b,[(a,args)]) | (a,b,args) <- arcs]
      direct b = M.findWithDefault [] b parents
      nodes = [(c,c,map fst (direct c)) | c <- M.keys params]
  forM_ arcs $ \(a,b,args) ->
    unless (maybe False ((==length args) . length) (M.lookup a params) &&
            maybe False (\vs -> all (`elem` vs) args) (M.lookup b params))
      (Left ("Unknown class or invalid arguments " <> a <> " / " <> b))
  unless (null [cycle' | CyclicSCC cycle' <- stronglyConnComp nodes]) (Left "Cyclic prerequisites")
  let indirect (p,b,args) =
        let env = M.fromList (zip (params M.! p) args)
        in [(a,b,map (env M.!) xs) | (a,_,xs) <- S.toList (paths M.! p)]
      paths = Lazy.mapWithKey (\b _ -> S.unions
        [S.insert edge (S.fromList (indirect edge)) | (a,args) <- direct b, let edge = (a,b,args)]) params
      -- Work bottom-up through a lazy map of an acyclic graph.
      redundant = S.fromList (concatMap indirect arcs)
  pure (sort [e | e <- nub arcs, S.notMember e redundant],S.unions (M.elems paths))

facts :: LawRecord -> [Proposal]
facts r = [p | e <- editorial r ++ concatMap readingEntries (lawReadings r),
               Proposes p <- [docDisposition e]]

-- Compare the actual equation trees, modulo renaming universal variables
-- in first-use order and interpreting methods in the same atlas component.
-- More involved hypotheses require a separate proof.
mapped :: MethodIndex -> Law -> Law -> Bool
mapped index x y = case (normal x,normal y) of
  (Just a, Just b) -> a == b
  _ -> False
  where
    normal (Law _ ps eq) = do
      let bound = concat [toList vs | ForAll vs <- ps]
          vars (Variable v) = [v]
          vars (a :@ b) = vars a ++ vars b
          vars _ = []
          order = nub (concatMap vars (toList eq))
          rename = M.fromList (zip order (map (T.pack . show) [1::Int ..]))
          go (Variable v) = Variable <$> M.lookup v rename
          go (Ref (MethodRef c n)) = Ref . Left <$> M.lookup (c,n) index
          go (Ref r@Builtin{}) = Just (Ref (Right r))
          go (a :@ b) = (:@) <$> go a <*> go b
          go _ = Nothing
      if length ps == length [() | ForAll{} <- ps] && sort bound == sort order
        then traverse go eq else Nothing

-- Atlas signatures have already been alpha-normalised, including the
-- owner. The component alone loses the distinction between zip, liftF2
-- and application. Compare the operation type as well.
instantiate :: [(Text,Text,Text)] -> Map LawRef Law -> MethodIndex -> MethodIndex -> [Arc] -> [Proposal]
            -> Either Text (Map Text [Text],[Proposal])
instantiate paired book index types actual ps = do
  let signature c m = maybe (Left ("Missing slot method " <> D.classLabel c <> "." <> m))
                            Right (M.lookup (c,m) types)
  application <- signature C.Apply "<.>"
  pairing <- signature C.Zip "zip"
  mapping <- signature C.Functor "fmap"
  point <- signature C.Applicative "pure"
  traversal <- snd . T.breakOn " " <$> signature C.Traversable "traverse"
  let slots = [(target,c,b) | FillSlot target c b <- ps]
      unique xs = length xs == length (nub xs)
      invalid x = Left ("Invalid operation slot " <> T.pack (show x))
      label = D.classLabel
      declared c = [(m,s) | ((d,m),s) <- M.toList types, c == d]
      provided n = [k | ProvidesSlot p c m <- ps,p == n,let k = (c,m)]
      providers t = [p | ProvidesSlot p c m <- ps, M.lookup (c,m) types == Just t,
                         M.lookup (c,m) index == M.lookup (C.Zip,"zip") index]
      slotNames = [n | OperationSlot n _ <- ps]
      pairSlots = filter (`elem` slotNames) (providers pairing)
      refinements = filter (`notElem` slotNames) (providers pairing)
      families = [(n,c,a,z) | PairFamily n c a z <- ps]
      -- A refinement selects an operation satisfying its own law. A subclass
      -- may add retraction or other laws that the mixed term never uses.
      weakestPair = [p | p <- refinements,
                     not (any (\q -> p /= q && S.member q (ancestorsOf p)) refinements)]
      explicit n = [xs | ParentsOf p xs <- ps,p==n]
      parents n = case explicit n of
        [xs] -> xs
        _ -> [a | (a,b,_) <- actual,b == n]
      ancestors seen [] = seen
      ancestors seen (a:as) | S.member a seen = ancestors seen as
                            | otherwise = ancestors (S.insert a seen) (parents a ++ as)
      ancestorsOf n = ancestors S.empty [n]
      has n t = any (\(k@(c,_),s) -> s == t && (label c == n || k `elem` provided n)) (M.toList types)
      capabilities = Lazy.fromList [(n,S.fromList [t | t <- [mapping,application,point], has n t])
                              | n <- nub ([label c | (c,_) <- M.keys types] ++ [n | ProvidesSlot n _ _ <- ps])]
      caps n = S.unions [M.findWithDefault S.empty p capabilities | p <- S.toList (ancestorsOf n)]
      effects c = [(target,e,caps e) | (target,d,ViaEffect e) <- slots, c == d]
      traversalTypes n = [e | ((d,_),s) <- M.toList types,label d == n,Just e <- [T.stripSuffix traversal s],
                          application `S.member` caps e]
      weakest n f = not (any (\e -> e /= f && S.member e (ancestorsOf f)) (traversalTypes n))
      traversals n = filter (weakest n) (traversalTypes n)
      allCaps = S.fromList [mapping,application,point]
      -- Every substructure retaining map must have exactly one name.
      lattice c = let es = effects c in
        sort [v | (_,_,v) <- es] == sort (filter (S.member mapping) (S.toList (S.powerSet allCaps))) &&
        and [(a `S.member` ancestorsOf b) == (x `S.isSubsetOf` y) | (_,a,x) <- es,(_,b,y) <- es]
      opLaws c m = [refs | (LawRef (ClassOwner d) _,l) <- M.toList book,d == c,
                    let refs = [(k,n) | MethodRef k n <- toList l],(c,m) `elem` refs]
  unless (unique [n | (n,_,_) <- slots] && unique [(c,b) | (_,c,b) <- slots])
    (Left "Duplicate slot binding")
  resolved <- mapM (\(target,c,b) -> do
    let bad = invalid (target,c,b)
        finish xs extra = pure (target,xs,extra)
    case b of
      ViaEffect e -> do
        let v = caps e
            es = effects c
            -- Effect inclusion reverses on the traversal side.
            immediate y = v `S.isProperSubsetOf` y &&
              not (or [v `S.isProperSubsetOf` z && z `S.isProperSubsetOf` y | (_,_,z) <- es])
            xs = sort [p | (p,_,y) <- es, immediate y]
            existing = [p | (p,n,_) <- actual,n == target]
            ops = [m | (m,s) <- declared c,Just f <- [T.stripSuffix traversal s],caps f == allCaps,weakest (label c) f]
        unless (lattice c && length ops == 1 && (target == label c) == (v == allCaps) &&
                (null existing || traversals target == [e]) &&
                all (not . null . opLaws c) ops) bad
        -- Additional independent families can impose further
        -- prerequisites without altering these lattice covers.
        let other = [p | RequireParent p n <- ps, n == target, p `notElem` xs]
        finish xs (if null existing then [ParentsOf target (xs ++ other)] else [RequireParent p target | p <- xs,p `notElem` existing])
      _ -> do
        (op,ty) <- case [(m,s) | (m,s) <- declared c,s `elem` [application,pairing]] of
          [x] -> pure x
          _ -> bad
        base <- case [a | (a,d,_) <- actual,d == label c] of
          [a] -> pure a
          _ -> bad
        let mixed = any (any ((==base) . label . fst)) (opLaws c op)
            same k s = M.lookup k types == Just s && M.lookup k index == M.lookup (c,op) index
        supplied <- case b of
          ViaMethod d m | ty == application, same (d,m) ty,
                           not (any (\p -> p /= label d && has p ty) (ancestorsOf (label d))) -> pure (label d)
          -- A mixed compatibility law only consumes the operation.
          -- An unmixed family can require extra laws of its own on it.
          ViaZip z | [source] <- weakestPair, S.member source (ancestorsOf z),
                     not mixed || source == z -> pure z
          _ -> bad
        if mixed then case [n | (n,d,a,z) <- families,base==d,target==a || target==z] of
          [n] -> let xs = [n,supplied] in finish xs [ParentsOf target xs]
          _ -> bad
        else finish [base,supplied] [Retire target [base,supplied]]) slots
  -- Both refinements must factor through the same compatibility
  -- obligation. The join consumes the operation, the zip arm selects
  -- its weakest law-bearing refinement. The other arm selects Apply.
  rows <- mapM (\(n,c,a,z) -> do
    let bad = invalid n
        bound target = [xs | (k,xs,_) <- resolved,k==target]
        quantified = [(ref,l,v) | (target,name',v) <- paired, target==n,
                      let ref=LawRef (SetOwner (ExternalSet target)) name', Just l <- [M.lookup ref book]]
        usesBase (_,l,v) = v `elem` [x | ForAll vs <- premises l,x <- toList vs] &&
                           c `elem` [label d | MethodRef d _ <- toList l]
    case (pairSlots,weakestPair) of
      ([slot],[zipClass]) | explicit n == [[c,slot]] -> do
        let shape = [(a,[n,label C.Apply]),(z,[n,zipClass])]
            fits (k,vs) = (if null (bound k) then explicit k else bound k) == [vs]
        unless (not (null quantified) && all usesBase quantified && all fits shape) bad
        pure [(k,vs) | (k,vs) <- shape,null (bound k)]
      _ -> bad) families
  let bindings = [(k,xs) | (k,xs,_) <- resolved] ++ concat rows
  unless (unique (map fst bindings) && unique [n | (n,_,_,_) <- families] &&
          all (\(k,_,_) -> k `elem` providers pairing || k `elem` [n | (n,_,_,_) <- families]) paired)
    (Left "Ambiguous slot owner")
  pure (M.fromList bindings,concat [xs | (_,_,xs) <- resolved])

project :: [(Text,Text,Text)] -> Evidence -> [Observation] -> LawRecord -> Map LawRef Law -> MethodIndex -> MethodIndex -> [Text] -> [Arc] -> Either Text Projection
project paired evidence cases record book index types operations actual = do
  verdicts <- validateEvidence book (\_ _ -> True) record cases
  let entries' = editorial record ++ concatMap readingEntries (lawReadings record)
  unless (all (not . T.null . T.strip . docPassage) [e | e <- entries', Proposes{} <- [docDisposition e]])
    (Left "Missing proposal reason")
  (bindings,derived) <- instantiate paired book index types actual (facts record)
  let applications = [c | FillSlot _ c ViaMethod{} <- facts record]
  unless (M.keysSet (slotRuns record) == S.fromList [n | FillSlot n c _ <- facts record, c `elem` applications])
    (Left "Incomplete slot matrix")
  let ps = facts record ++ derived
      old = previous evidence
      validHex n t = T.length t == n && T.all isHexDigit t
      nonempty = not . T.null . T.strip
      unique xs = length xs == S.size (S.fromList xs)
      introduced = [(k,a) | Introduce k a <- ps]
      bases = [(n,role) | OperationSlot n role <- ps]
      named = M.fromList bases
      identity n = (if M.member n named then "slot/" else "class/") <> n
      meets = [(target,as) | Conjunction target as <- ps]
      lists = [(b,as) | ParentsOf b as <- ps]
      removed = [b | Retire b _ <- ps]
      params = parameters evidence
      allParams = M.union params (M.fromList [(k,["f"]) | (k,_) <- introduced])
      live = foldr M.delete allParams removed
      listed = map fst lists
      pair (a,b,_) = (a,b)
      explicit = [(a,b) | (b,as) <- lists, a <- as]
      published = [(a,b) | RequireParent a b <- ps]
      additions = nub (explicit ++ [(a,b) | (a,b) <- published, b `notElem` listed])
      withdrawn = [(a,b) | Withdraw a b <- ps]
      restated = [(a,b) | Restate a b <- ps]
      inherited = [e | e@(_,b,_) <- actual, b `notElem` listed, b `notElem` removed]
      issue msg x = Left (msg <> " " <> T.pack (show x))
  unless (validHex 40 (revision old) && validHex 64 (catalogueHash old) &&
          all nonempty (M.keys (levels old))) (Left "Invalid pinned comparison")
  unless (unique ps && unique listed && unique (map fst introduced) && unique removed &&
          unique explicit && unique (map snd introduced)) (Left "Duplicate hierarchy identity")
  let migrations = renames evidence
      previousClasses = S.fromList [n | k <- M.keys (levels old), Just n <- [T.stripPrefix "class/" k]]
      was n = S.member n previousClasses
      provided = [(n,op) | DerivesOperation n op <- ps] ++
        [(n,op) | ProvidesSlot n c m <- ps,Just op <- [M.lookup (c,m) index]]
  forM_ [(n,c,m) | ProvidesSlot n c m <- ps] $ \(n,c,m) ->
    unless (M.member (c,m) index) (issue "Unknown slot provider" (n,c,m))
  unless (unique (map fst migrations) && unique (map snd migrations)) (Left "Ambiguous proposal rename")
  let dates = M.fromList [(n,obsDate d) | EditorialStatement _ cs d <- ourStatements record,
                                            Proposes (Introduce n _) <- toList cs]
  forM_ (M.toList (introducedOn old)) $ \(n,day) ->
    let liveName = M.findWithDefault n n (M.fromList migrations)
    in when (maybe False (> day) (M.lookup liveName dates)) (issue "Lost proposal history" liveName)
  forM_ migrations $ \(before,after) ->
    unless (nonempty before && not (T.any (=='/') before) && ((was before && not (was after)) ||
            ((before,after) `elem` aliases old && was after)) &&
            M.notMember before allParams && after `elem` map fst introduced && M.member after live)
      (issue "Invalid proposal rename" (before,after))
  forM_ provided $ \(n,op) -> unless (n `elem` map fst introduced && op `elem` operations)
    (issue "Missing class or operation" (n,op))
  unless (M.size (translated evidence) == M.size (levels old)) (Left "Ambiguous previous claim")
  forM_ introduced $ \(n,alias) ->
    unless (nonempty n && nonempty alias && not (T.any (=='/') n) &&
            M.notMember n params && n `elem` listed && M.notMember alias params)
      (issue "Invalid proposed class" n)
  forM_ listed $ \b -> unless (M.member b live) (issue "Absent class" b)
  forM_ [(b,as) | Retire b as <- ps] $ \(b,as) ->
    unless ((M.member b params || was b) && b `notElem` map fst migrations && not (null as) && unique as && all (`M.member` live) as)
      (issue "Invalid replacement for" b)
  forM_ [(l,r) | Adjoints l r <- ps] $ \(l,r) ->
    unless (l /= r && M.member l live && M.member r live) (issue "Missing adjoint" (l,r))
  forM_ restated $ \(a,b) -> unless (a /= b && M.member a live && M.member b live)
    (issue "Invalid restatement" (a,b))
  (now,_) <- covering params actual
  let expand (a,b) = case [e | e <- actual, pair e == (a,b)] of
        [] -> [(a,b,M.findWithDefault [] b live)]
        es -> es
  (next,reachable) <- covering live (inherited ++ concatMap expand additions)
  let lost = [pair e | e@(_,b,_) <- actual, M.member b live, S.notMember e reachable]
      reached = S.map pair reachable
  -- zipWith ($) constructs an application. It does not identify the
  -- carrier's Apply dictionary. A mixed law can independently require
  -- one through its base (for example, Bind already requires Apply).
  let apply = D.classLabel C.Apply
      below p n = p == n || S.member (p,n) reached
      zipRoots = [p | ProvidesSlot p C.Zip "zip" <- ps, M.notMember p named]
      separate n = or [below z n && below apply base | PairFamily _ base _ z <- ps]
  forM_ [n | (a,n) <- S.toList reached, a == apply, any (\p -> below p n) zipRoots] $ \n ->
    unless (separate n && (apply,n) `notElem` additions)
      (issue "Zip refinement requires the carrier's Apply" n)
  unless (sort lost == sort withdrawn) (issue "Inconsistent withdrawals" (lost,withdrawn))
  forM_ published $ \ab -> unless (S.member ab reached) (issue "Lost publication" ab)
  let conversions = [(a,b,x,y) | WorksAs a b x y <- ps]
  forM_ conversions $ \(a,b,x,y) ->
    unless (nonempty a && nonempty b && a /= b && S.member (x,y) reached)
      (issue "Missing conversion prerequisite" (a,b))
  let byClass = M.fromListWith S.union $
        [(D.classLabel c,S.singleton op) | ((c,_),op) <- M.toList index] ++
        [(n,S.singleton op) | (n,op) <- provided]
      ops c = M.findWithDefault S.empty c byClass
      shared a b = S.toAscList (S.intersection (ops a) (ops b))
      changed = nub (published ++ [ab | ab <- additions, ab `notElem` map pair actual])
      typed = M.fromList ([(requirement a b,shared a b) | (a,b) <- changed] ++
                         [("restate/" <> a <> "/" <> b,shared a b) | (a,b) <- restated])
      claims = M.union typed $ M.fromList [(k,[op | (n,op) <- provided, k == identity n]) | k <-
          [identity k | (k,_) <- introduced] ++ ["retire/" <> k | k <- removed] ++
          ["withdraw/" <> a <> "/" <> b | (a,b) <- withdrawn] ++
          ["optics/" <> a <> "/" <> b | (a,b,_,_) <- conversions]]
      laws = [(k,a,b) | MapsLaw k a b <- ps]
  forM_ laws $ \(k,a,b) -> case (lawOwner a,lawOwner b,M.lookup a book,M.lookup b book) of
    (ClassOwner u,ClassOwner v,Just x,Just y)
      | k == requirement (D.classLabel u) (D.classLabel v), M.member k typed,
        not (null (typed M.! k)), mapped index x y -> pure ()
    _ -> issue "Unjustified law mapping" (k,a,b)
  let models = [(k,t) | t <- cases, ProposalSubject k <- [caseSubject t]]
  forM_ models $ \(k,t) ->
    unless (M.member k claims && (M.notMember k typed || not (null (typed M.! k))) &&
            caseInstance t /= [] && caseSupport t == T.intercalate "/" ("model":k:caseInstance t))
      (issue "Unsupported interpretation" (k,caseInstance t))
  let roles = M.fromList [(modelId k m,e) | Models k m e <- editorialClaims record]
      reused = [(k,w,e) | UsesWitness k w e <- ps]
      witnesses = M.fromListWith (++) [(caseSupport t,[t]) | t <- cases, LawSubject{} <- [caseSubject t]]
  forM_ reused $ \(k,w,_) -> unless (M.member k claims && M.member w witnesses)
    (issue "Unknown law witness or proposal" (k,w))
  -- A witness can be reused at several heads. Its results travel with
  -- their original identities. No experiment promotes the general claim.
  let allModels = [(k,t,roles M.! caseSupport t) | (k,t) <- models] ++
                  [(k,t,e) | (k,w,e) <- reused, t <- witnesses M.! w]
      byModel = M.fromListWith (M.unionWith (++))
        [(k,M.singleton (caseInstance t) [(e,t)]) | (k,t,e) <- allModels]
  forM_ (M.elems byModel >>= M.elems) $ \ts ->
    unless (length (nub (map fst ts)) == 1) (Left "Contradictory model expectations")
  -- Check the evaluated observations, including witnesses borrowed
  -- from the law book, before taking any per-carrier summary.
  forM_ [(k,t) | (k,t,Witness) <- allModels, caseOutcome t == Differs] $ \(k,t) ->
    issue "Failed proposal witness" (k,caseInstance t,caseSupport t)
  let judge base Witness ts = assessHead base ts
      -- A contrast asserts existence of a difference. An actual
      -- separating input suffices even when the search was sampled.
      judge base Contrast ts
        | any ((==Differs) . caseOutcome) ts = (Checked,Passed)
        | otherwise = (min ByType base,Falsified)
      level k matches
        | null matches = Stated
        | not (null mappedLevels) && all (>= ByLaws) mappedLevels = ByLaws
        | otherwise = ByType
        where
          mappedLevels = [min (mappingLevel (verdicts M.! a)) (mappingLevel (verdicts M.! b))
                         | (j,a,b) <- laws, k == j]
      priorKeys = translated evidence
      delta k = case M.lookup k priorKeys of
        Nothing -> New
        Just prior | prior == k -> Kept
                   | otherwise -> Renamed prior
      comparison = M.union (M.mapWithKey (\k _ -> delta k) claims)
        (M.fromList [(k,Dropped) | (target,k) <- M.toList priorKeys, M.notMember target claims])
      compareLevel = transition evidence
      assess k matches =
        let (base,prev) = compareLevel k (level k matches)
            findings = [(h,l,f,e) | (h,ts@((e,_):_)) <- M.toAscList (M.findWithDefault M.empty k byModel),
                                   let (l,f) = judge base e (map snd ts)]
        in (base,prev,matches,findings)
      assessed = M.mapWithKey assess claims
      -- The previous policy promoted any passing model, and counted
      -- a term mapping even with a known violation. Require surviving
      -- evidence before attributing a lower level to either rule.
      changedRule k (l,Just "Supported",_,ts)
        | l < Checked, or [ (j,h) `elem` passedModels old
                          | (h,_,Passed,Witness) <- ts, Just j <- [M.lookup k priorKeys]
                          , (key,t,Witness) <- allModels, key == k, caseInstance t == h
                          , assessHead l [t] == (Checked,Passed) ] = Just "ModelScope"
      changedRule k (ByType,Just "ByLaws",_,_)
        | or [h `elem` violations (verdicts M.! r)
             | (j,r,h) <- mappedFailures old, M.lookup k priorKeys == Just j,
               (edge,a,b) <- laws, edge == k, r == a || r == b] = Just "BindingViolation"
      changedRule _ _ = Nothing
      rules = M.mapMaybeWithKey changedRule assessed
  when (M.null claims) (Left "Missing hierarchy statements")
  let familyLaws n c = [ref | (ref@(LawRef who _),l) <- M.toList book,
            let uses = [D.classLabel cls | MethodRef cls _ <- toList l],
            c `elem` uses, case who of
              SetOwner (ExternalSet target) -> target == n
              _ -> False]
      groups = M.fromList [(n,(c,a,z,familyLaws n c)) | PairFamily n c a z <- ps]
      isSlot (a,b,_) = M.member a named || M.member b named
      -- A slot incidence states an argument of the join. Class reachability
      -- via another parameter cannot supply that argument.
      direct = concat [expand (p,n) | (p,n) <- additions,M.member p named,M.member n groups]
      deltaEdges = nub (next ++ direct) \\ now
  forM_ meets $ \(n,xs) -> unless (length xs >= 2 && lookup n lists == Just xs)
    (issue "Unjustified conjunction" n)
  forM_ (M.toList groups) $ \(n,(_,a,z,refs)) ->
    unless (not (null refs) && all (\b -> (n,b) `S.member` reached) [a,z])
      (issue "Missing compatibility laws" n)
  forM_ bases $ \(n,role) ->
    unless (nonempty role && n `elem` map fst introduced &&
            length [() | ProvidesSlot m _ _ <- ps, m==n] == 1)
      (issue "Missing operation type for slot" n)
  unless (unique (map fst bases)) (Left "Conflicting slot roles")
  pure (Projection (actual \\ now) (now \\ next) (filter (not . isSlot) deltaEdges) named (filter isSlot deltaEdges) bindings groups (M.fromList meets) rules comparison assessed)
