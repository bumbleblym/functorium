{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | Derive the findings of this edition from its typed propositions,
-- verdicts and research selectors. The web reader has no part in review.
module Review.Findings (Verdict, findingFacts, carrierFacts, backings, slotClaims) where

import Control.Monad (unless)
import Data.Aeson
import Data.Aeson.Types (Pair)
import Data.Foldable (toList)
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, isJust, maybeToList)
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import qualified Functorium.Findings as N
import qualified Functorium.Hierarchy as H
import qualified Functorium.Law.Facts as F
import qualified Functorium.LawExchange as X
import qualified Functorium.Laws as L
import qualified Functorium.Model as C
import qualified Functorium.Research as R
import Review.Addresses (unmark)
import qualified Functorium.Parallel as P

type Verdict = (C.LawRef,C.ScopeRule,[[Text]],C.Level,[([Text],C.Level,C.Finding)])
type Ref = (Text,Int)

-- A source about one head cannot back a judgement at another.
data Subject = Claim Text | Carrier C.LawRef (Maybe [Text]) | Model Text Text | Proposal Text
  deriving (Eq,Ord)
type Traces = M.Map Subject (S.Set Ref)

refs :: Traces -> [Subject] -> S.Set Ref
refs traces = S.unions . map (\k -> M.findWithDefault S.empty k traces)

carrierRefs :: Traces -> C.LawRef -> [Text] -> S.Set Ref
carrierRefs traces law h = refs traces [Carrier law Nothing, Carrier law (Just h)]

owner :: C.LawRef -> Text
owner law = case C.lawOwner law of
  C.ClassOwner c -> C.conceptName (C.Class c)
  C.PresentationOwner p -> C.conceptName (C.Form p)
  C.SetOwner s -> T.pack (show s)

lawId :: C.LawRef -> Text
lawId r = cite (owner r,C.lawName r)

cite :: (Text,Text) -> Text
cite (c,n) = "law/" <> c <> "/" <> n

-- Bind an assertion to the same arcs as the hierarchy projection.
proposals :: H.Projection -> C.Proposal -> [Text]
proposals g p = filter (\k -> M.member k (H.assessments g)) $ case p of
  C.Introduce a _ -> [(if M.member a (H.operationSlots g) then "slot/" else "class/") <> a]
  C.OperationSlot a _ -> ["slot/" <> a]
  C.PairFamily a _ b c -> map (H.requirement a) [b,c]
  C.FillSlot a _ _ -> ("retire/" <> a) : parents a (H.slotParents g M.! a)
  C.ParentsOf a ps -> parents a ps
  C.RequireParent a b -> [H.requirement a b]
  C.Withdraw a b -> ["withdraw/" <> a <> "/" <> b]
  C.Retire a _ -> ["retire/" <> a]
  C.Restate a b -> ["restate/" <> a <> "/" <> b]
  C.MapsLaw k _ _ -> [k]
  C.WorksAs a b _ _ -> ["optics/" <> a <> "/" <> b]
  C.Conjunction{} -> []
  C.ProvidesSlot{} -> []
  C.Adjoints{} -> []
  C.DerivesOperation{} -> []
  C.UsesWitness{} -> []
  where parents a = map (`H.requirement` a)

-- Superseded statements keep their entry in the reading. An introduction
-- remains the basis for the date until a correction supplies another.
active :: F.Normal -> ([(Text,F.WordsAt)], [F.Row])
active (F.Normal readings rows _) =
  ([(k,w) | reading <- readings, w <- toList reading, let k = fst (F.sourceRef w), M.notMember k retired],
   [r {F.attributions = [(k,c) | (k,c) <- F.attributions r, keep (F.proposition r) k]} | r <- rows])
  where
    retired = M.fromList [(k,C.obsBasis x) | C.LocalReading us <- readings, x <- us, Just k <- [C.obsSupersedes x]]
    keep (F.Hierarchy C.Introduce{}) k = maybe True (not . isJust) (M.lookup k retired)
    keep _ k = M.notMember k retired

backings :: H.Projection -> F.Normal -> Traces
backings graph normal = M.fromListWith S.union $
  [(s,S.singleton (references M.! k)) | F.Row p cs _ _ <- rows, (k,c) <- cs, s <- claims p c] ++
  [(s,S.singleton (F.sourceRef w)) | (_,w) <- live, note <- F.coverageNotes w, s <- coverage note]
  where
    (live,rows) = active normal
    references = M.fromList [(fst ref,ref) | w <- concatMap toList (F.readings normal),let ref = F.sourceRef w]
    claims (F.LawAt r extent _) _ = Claim (lawId r) : case extent of
      C.Heads hs -> map (Carrier r . Just) hs
      C.Every -> [Carrier r Nothing]
      C.Some -> [Carrier r Nothing]
    claims (F.ModelAt k _) c = Claim k : [Model k w | Just w <- [F.witness c]]
    claims (F.Hierarchy p) _ = map Proposal (proposals graph p)
    claims F.InstanceAt{} _ = []
    claims F.MethodType{} _ = []
    coverage (C.Judges r h _) = [Claim (lawId r),Carrier r (Just h)]
    coverage (C.Explains c) = [Claim ("explains/" <> C.conceptName (C.Class c))]
    coverage _ = []

-- Local statements may reuse a law's witness at several heads. A model
-- gets the proposal's sources and the evidence for this head only.
modelRefs :: Traces -> [F.Row] -> M.Map (Text,[Text]) (S.Set Ref)
modelRefs traces rows = M.fromListWith S.union $
  [((k,[h]),refs traces [Model k w]) | F.Row (F.ModelAt k h) _ ts _ <- rows, F.Result w _ _ _ _ <- ts] ++
  [((k,h),S.union (refs traces [Model k w]) (carrierRefs traces law h))
    | F.Row (F.ModelAt k _) cs _ _ <- rows, (_,c) <- cs, Just w <- [F.witness c],
      (law,h) <- M.findWithDefault [] w reused]
  where
    reused = M.fromListWith (++) [(w,[(law,h)]) | F.Row (F.LawAt law (C.Heads [h]) _) _ ts _ <- rows,
                                  F.Result w _ _ _ _ <- ts]

errata :: F.Normal -> [(Text,C.LawRef,Ref)]
errata normal =
  [(T.intercalate "/" (["erratum",owner law,C.lawName law] ++ parts pin ++ [T.pack (show line)]),law,ref)
  | F.Row (F.LawAt law _ _) cs _ _ <- snd (active normal), (k,c) <- cs,
    Just review <- [F.review c], any erratum (C.reasons review),
    let (ref,pin,line) = sites M.! k]
  where
    sites = M.fromList [(fst ref,(ref,fromMaybe origin via,line))
                       | r <- F.readings normal, origin <- source r, w <- toList r,
                         let ref=F.sourceRef w, Just (C.Site line via) <- [F.position w]]
    source (C.ModuleReading pkg v m) = [C.ModuleSource (C.packageName pkg) v (C.modName m)]
    source (C.DocumentReading d) = [C.pin d]
    source C.LocalReading{} = []
    parts p = case p of
      C.ModuleSource a b c -> [a,b,c]
      C.ReleaseFile a b c -> [a,b,c]
      C.Doi a b -> [a,b]
      C.ArXiv a b -> [a,b]
      C.GitRevision a b c -> [a,b,c]
      C.Retrieved a b c d -> [a,b,fromMaybe "" c,d]
      C.Release a b -> [a,b]
    erratum C.Erratum{} = True
    erratum _ = False

row :: Value -> S.Set Ref -> [Pair] -> Either String Value
row k origins fields'
  | S.null origins = Left ("No judgement for " ++ show k)
  | otherwise = Right (object (["id" .= k,"sourceRefs" .= S.toList origins] ++ fields'))

carrierFacts :: Traces -> [Verdict] -> Either String [Value]
carrierFacts traces verdicts = sequence
  [row (unmark (toJSON (law,h))) (carrierRefs traces law h) ["level" .= level,"status" .= status]
   | (law,_,_,_,hs) <- verdicts,(h,level,status) <- hs]

-- Resolve each trial against the evaluated methods at that carrier, keeping
-- argument order. A text match on the law name alone is insufficient.
slotClaims :: P.Report -> R.Trial -> Either String Text
slotClaims report = selectTrial
  where
    results = M.fromList
      [((carrier,C.lawName law,methods),lawId law)
      | slot <- M.elems (P.reportSlots report)
      , P.Trial methods (P.TrialDomain carrier _ _ _) law _ _ _ _ <- P.slotTrials slot]
    key (R.Single h n a) = (h,n,[a])
    key (R.Paired h n a b) = (h,n,[a,b])
    selectTrial t = maybe (Left ("Missing trial for " ++ show t)) Right (M.lookup (key t) results)

findingFacts :: C.Catalogue -> X.Exchange -> H.Projection -> [Verdict] -> Either String Value
findingFacts catalogue book graph verdicts = do
  let missing = [k | k <- M.keys (H.assessments graph), M.notMember (Proposal k) traces]
  unless (null missing) (Left ("Missing proposal source: " ++ show missing))
  carriers <- carrierFacts traces verdicts
  models <- sequence
    [row (toJSON (k,h)) (S.union (refs traces [Proposal k]) (M.findWithDefault S.empty (k,h) actual))
      ["level" .= level,"status" .= status,"role" .= role]
     | (k,(_,_,_,hs)) <- M.toList (H.assessments graph),(h,level,status,role) <- hs]
  research <- sequence $ map note notes ++
    [finding key "Class" k [key] "Checked" (sources [key]) |
     (k,r) <- M.toList relations,R.model r == Just True,let key="class/" <> k] ++
    [finding key "Law" (owner r) [key] "Checked" (sources [key]) |
     r <- S.toList failed, let key=lawId r,S.notMember key checkedLaws] ++
    [finding k "LawErratum" (owner law) [lawId law] "Argued" (S.singleton ref) | (k,law,ref) <- errata normal]
  pure (object ["carriers" .= carriers,"models" .= models,"research" .= research])
  where
    normal = X.facts book
    traces = backings graph normal
    rows = snd (active normal)
    actual = modelRefs traces rows
    sources keys = refs traces (map Claim keys ++ map Proposal keys)
    finding k kind subject claims status origins = row (String k) origins
      ["kind" .= String kind,"subject" .= subject,"claims" .= claims,"status" .= String status]
    relations = R.relations review
    select n f = M.lookup (N.slug n) relations >>= f
    list n f = fromMaybe [] (select n f)
    laws n = map cite (list n R.laws)
    checkedLaws = S.fromList (concatMap laws notes)
    contexts = M.fromListWith (++) [(k,N.cites n) | n <- notes,N.ContextAt k <- [N.place n]]
    versions = M.mapKeys C.packageName (C.packages catalogue)
    failed = S.fromList [r | t <- C.lawCases catalogue,C.LawSubject r <- [C.caseSubject t],C.caseOutcome t == C.Differs]
      `S.intersection` S.fromList [r | t@(F.Row (F.LawAt r _ _) _ _ _) <- rows,
                                  Just report <- [F.agreement versions t],report /= F.NotReproduced]
    shapes = S.fromList [lawId r | L.Report r _ _ _ _ _ _ <- X.shapeTrials book]
    N.Publication review _journey _counts notes proofs exhibits = C.findings catalogue
    trial = slotClaims (C.atlasParallel (C.atlas catalogue))
    note n = do
      tested <- traverse trial (list n R.trials)
      let key = N.slug n
          kind = case N.place n of N.Erratum -> "ClassErratum"; _ -> N.category n
          positions = map cite (list n R.positions)
          models = maybeToList (select n R.modelsFor)
          claims = S.toList . S.fromList $ N.cites n ++ laws n ++ tested ++ positions ++ models ++
                   M.findWithDefault [] key contexts
          status | maybe False (not . null) (M.lookup key proofs) = "Proved"
                 | any (`M.member` exhibits) (N.evidence n) || not (null (laws n ++ tested ++ models)) ||
                   any (`S.member` shapes) positions || select n R.axes == Just True = "Checked"
                 | N.basis n == "Argument" = "Argued"
                 | otherwise = "Conjectured"
      finding ("note/" <> key) kind (N.subject n) claims status (sources claims)
