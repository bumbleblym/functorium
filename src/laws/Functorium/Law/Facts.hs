{-# LANGUAGE DeriveGeneric, DeriveFunctor, DeriveFoldable, DeriveTraversable, OverloadedStrings #-}
-- These generic interchange codecs run once per build. Avoid specialising Aeson.
{-# OPTIONS_GHC -O0 #-}
module Functorium.Law.Facts
  ( Authored, Result(..), WordsAt(..), interpretRecord, Normal(..), Proposition(..), mapRoutes, Row(..), Credit, CreditF(..), Selection(..), excerptReview, Attitude(..), Polarity(..)
  , compile, intern, project, indexRecord, conflict, agreement, Agreement(..) ) where

import Control.Monad (unless,forM_)
import Data.Aeson hiding (Result)
import Data.Aeson.Types (Parser)
import Data.Foldable (toList)
import Data.List (sort,nub)
import qualified Data.List.NonEmpty as NE
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import qualified Functorium.Law.Record as R
import Functorium.Law.Reading
import Functorium.Declarations (classLabel)
import Functorium.Identifiers (ClassId, classKey)
import qualified Functorium.Identifiers as I
import qualified Functorium.ProposalEvidence as P
import GHC.Generics (Generic)

-- A signed proposition is (polarity, proposition). Intern the unsigned
-- part, so contradictory testimony and failed trials meet in one row.
data Proposition = LawAt LawRef Extent Precision | Hierarchy Proposal | ModelAt Text Text
                 | MethodType ClassId Text | InstanceAt ClassId [Text]
  deriving (Eq,Ord,Show,Generic)
-- The judgement selects a span by Unicode code points. Only the public
-- review includes the three texts obtained from the source and law.
data Selection = Selection { selectedReasons :: [Reason], excerpt :: (Int,Int) }
  deriving (Eq,Show,Generic)
selectionFields :: Options
selectionFields = opts { fieldLabelModifier = rename }
    where rename "selectedReasons" = "reasons"
          rename x = x
instance FromJSON Selection where parseJSON = genericParseJSON selectionFields
instance ToJSON Selection where toJSON = genericToJSON selectionFields

type Credit = CreditF Review
data CreditF a = Credit
  { attitude :: Attitude, polarity :: Polarity, review :: Maybe a
  , witness :: Maybe Text, original :: Maybe (Provenance,LawKind)
  , about :: Maybe (M.Map Text Text) }
  deriving (Eq,Show,Generic,Functor,Foldable,Traversable)

-- These are derived projections. No inline passage is accepted as input.
data WordsAt = WordsAt { sourceRef :: (Text, Int), quotationTextAt :: Text, position :: Maybe Site
                       , references :: [(Target,Text)], coverageNotes :: [ReadingItem] }
  deriving (Eq,Show,Generic)
data Inline = Inline WordsAt [(Proposition,Credit)]
data Authored = Authored [Reading Inline] [(Text,Pin)]
data Result = Result Text Text Text Text WitnessScope deriving (Eq,Show,Generic)
data Row = Row { proposition :: Proposition, attributions :: [(Text,Credit)], evidence :: [Result], candidates :: Maybe (M.Map Text SlotTrial) }
  deriving (Eq,Show,Generic)
data Normal = Normal { readings :: [Reading WordsAt], propositions :: [Row], pending :: [(Text,Pin)] }
  deriving (Eq,Show,Generic)

-- Resolve provenance before interning propositions. In particular, a
-- reference, coverage note or judgement on a rejected instance cannot be
-- silently dropped by an assertion-only join.
interpretRecord :: [(LawRef,Text)] -> R.Record -> [R.Batch (Proposition,CreditF Selection)] -> Parser Authored
interpretRecord book record batches = do
  resolved <- R.resolve record batches
  rs <- traverse interpretReading resolved
  let refs = [fst (sourceRef w) | r <- rs, Inline w _ <- toList r]
      shorten (LocalReading xs) = LocalReading [x {obsSupersedes = shortenKey <$> obsSupersedes x} | x <- xs]
      shorten x = x
  unless (length refs == M.size (M.fromList [(k,()) | k <- refs])) (fail "Ambiguous passage address")
  pure (Authored (map shorten rs) (R.unread record))
  where
    -- Public addresses abbreviate the SHA-256 keys. Reject collisions
    -- before export and check full correction targets in the stored tree.
    shortenKey = T.take 16
    laws = M.fromList book
    interpretReading r = traverse (interpretWindow renderer) r
      where renderer = case r of
              ModuleReading{} -> Just renderHaddock
              DocumentReading{} -> Just id
              LocalReading{} -> Nothing
    interpretWindow renderer (w,R.Revision revision _ claimsAt) = do
      let key@(R.Address full) = R.address w
          add s (claims,refs,notes) = case s of
            R.Assertion (p,c) -> ((p,c {witness=trialRoute p <$> witness c}):claims,refs,notes)
            R.Reference target why -> (claims,(target,why):refs,notes)
            R.Coverage note -> (claims,refs,note:notes)
          (claimsHere,links,ns) = foldr add ([],[],[]) claimsAt
          derive p selection = case (renderer,p) of
            (Just render, LawAt ref _ _) | Just equation <- M.lookup ref laws ->
              excerptReview render (R.quotationText w) equation selection
            _ -> fail ("Missing source or law for excerpt at " ++ show key)
          materialise (p,c) = (,) p <$> traverse (derive p) c
      cs <- traverse materialise claimsHere
      -- Validate the inverse at the judgement address, before any
      -- experiments can add evidence to a proposition.
      entities <- mapM interpret cs
      let allItems = entities ++ map (uncurry Refers) links ++ ns
      unless (length (nub allItems) == length claimsAt && all coverage ns)
        (fail ("Lost or duplicate statement at " ++ show key))
      pure (Inline (WordsAt (shortenKey full,revision) (R.quotationText w) (R.site w) links ns) cs)

excerptReview :: (Text -> Text) -> Text -> Text -> Selection -> Parser Review
excerptReview render passage law (Selection why (start,count)) = do
  let quote = T.take count (T.drop start passage)
  unless (start >= 0 && count > 0 && T.length quote == count)
    (fail "Excerpt outside passage")
  pure (Review why quote (render quote) law)

-- A disposition classifies a probe failure whose witness is already
-- credited. It does not constitute a second report of the failure.
coverage :: ReadingItem -> Bool
coverage Judges{} = True
coverage Outside{} = True
coverage Omitted{} = True
coverage Summary{} = True
coverage Explains{} = True
coverage _ = False

-- A hierarchy vertex can also denote a proposed class. For a claim
-- about a class itself, retain the claim's class/ discriminator.
classRoute :: Text -> Text
classRoute = I.classRoute . T.intercalate "/" . local . T.splitOn "/"
  where
    local ("class":"functorium":"Functorium.Hierarchy":n:rest) = n : local rest
    local (x:xs) = x : local xs
    local [] = []

claimRoute :: Text -> Text
claimRoute k | "class/" `T.isPrefixOf` k, let name = classRoute k, name /= k = "class/" <> name
             | otherwise = classRoute k

-- Evaluate an authored address using this build's dictionary. The law
-- and model names after the owner are opaque, including any slashes.
trialRoute :: Proposition -> Text -> Text
trialRoute (ModelAt k m) w
  | Just path <- T.stripPrefix "model/" w >>= T.stripSuffix ("/" <> m)
  , claimRoute path == k = modelId k m
trialRoute (LawAt (LawRef (ClassOwner c) _) _ _) w
  | Just rest <- T.stripPrefix ("search/" <> classKey c <> "/") w =
      "search/" <> classLabel c <> "/" <> rest
  | Just rest <- T.stripPrefix ("positions/" <> classKey c <> "/") w =
      "positions/" <> T.pack (show (ClassOwner c)) <> "/" <> rest
trialRoute _ w = w

instance ToJSON Proposition where toJSON = genericToJSON opts
instance FromJSON Proposition where
  parseJSON v = mapRoutes classRoute claimRoute id <$> closedTag (genericParseJSON opts) v

-- The decoder and the edition review traverse exactly the same addresses
-- in opposite directions. Descriptions, model names and law names are data.
mapRoutes :: (Text -> Text) -> (Text -> Text) -> (ClassId -> ClassId) -> Proposition -> Proposition
mapRoutes vertex address cls p = case p of
  Hierarchy x -> Hierarchy (routes x)
  ModelAt key m -> ModelAt (address key) m
  LawAt r e precision -> LawAt (ref r) e precision
  MethodType c m -> MethodType (cls c) m
  InstanceAt c h -> InstanceAt (cls c) h
  where
    ref (LawRef owner name) = LawRef (case owner of
      ClassOwner c -> ClassOwner (cls c)
      PresentationOwner f -> PresentationOwner f
      SetOwner k -> SetOwner k) name
    routes (Introduce n description) = Introduce (vertex n) description
    routes (OperationSlot n description) = OperationSlot (vertex n) description
    routes (ParentsOf n ns) = ParentsOf (vertex n) (map vertex ns)
    routes (Conjunction n ns) = Conjunction (vertex n) (map vertex ns)
    routes (Retire n ns) = Retire (vertex n) (map vertex ns)
    routes (RequireParent a b) = RequireParent (vertex a) (vertex b)
    routes (Withdraw a b) = Withdraw (vertex a) (vertex b)
    routes (Restate a b) = Restate (vertex a) (vertex b)
    routes (Adjoints a b) = Adjoints (vertex a) (vertex b)
    routes (FillSlot n c b) = FillSlot (vertex n) (cls c) (case b of
        ViaEffect e -> ViaEffect (vertex e)
        ViaZip z -> ViaZip (vertex z)
        ViaMethod owner method -> ViaMethod (cls owner) method)
    routes (ProvidesSlot n c m) = ProvidesSlot (vertex n) (cls c) m
    routes (PairFamily a b c d) = PairFamily (vertex a) (vertex b) (vertex c) (vertex d)
    routes (WorksAs a b c d) = WorksAs a b (vertex c) (vertex d)
    routes (MapsLaw k a b) = MapsLaw (address k) (ref a) (ref b)
    routes (DerivesOperation n a) = DerivesOperation (vertex n) a
    routes (UsesWitness k a b) = UsesWitness (address k) a b

instance ToJSON a => ToJSON (CreditF a) where toJSON = genericToJSON opts
instance FromJSON a => FromJSON (CreditF a) where parseJSON = presentFields $ genericParseJSON opts
instance ToJSON WordsAt where toJSON = genericToJSON opts
instance FromJSON WordsAt where parseJSON = presentFields $ genericParseJSON opts
instance ToJSON Result where toJSON = genericToJSON opts
instance FromJSON Result where parseJSON = genericParseJSON opts
instance ToJSON Row where toJSON = genericToJSON opts
instance FromJSON Row where parseJSON = presentFields $ genericParseJSON opts
instance ToJSON Normal where toJSON = genericToJSON opts
instance FromJSON Normal where parseJSON = genericParseJSON opts

-- Bind trials to the credited slot, independently of whether anyone
-- proposed the carrier as a witness. A failed interpretation need not be a
-- model. It remains evidence, with its full domain, on the slot itself.
compile :: Authored -> [Observation] -> [(P.Operation,Text,Text,P.Trial)] -> Normal
compile authored@(Authored rs _) direct trials = indexFrom authored (direct ++ models) runs
  where
    active (LocalReading xs) = LocalReading (activeEntries (fmap (\(Inline w _) -> sourceRef w)) xs)
    active r = r
    props = [p | r <- map active rs,Inline _ cs <- toList r,(p,_) <- cs]
    links = [(target,op,k) | Hierarchy (FillSlot target c b) <- props,
             any (\p -> case p of Hierarchy (FillSlot _ d ViaMethod{}) -> d == c; _ -> False) props,
             (op,k) <- case b of
               ViaMethod d _ -> [(P.Declared,"edge/" <> classLabel d <> "/" <> target)]
               ViaZip _ -> [(P.Zipped,"class/" <> target)]
               _ -> []]
    results = [(target,n,t,ModelAt k n `elem` props) | (target,op,k) <- links, (b,n,domain,test) <- trials,
               op == b, let t = exhaustive (ProposalSubject k) [n] domain (modelId k n) test]
    models = [t | (_,_,t,True) <- results]
    runs = M.fromListWith M.union [(target,M.singleton n (if linked then Reuses (caseSupport t)
            else Measured (caseInput t) (caseLeft t) (caseRight t) (caseScope t))) | (target,n,t,linked) <- results]

-- The order of carriers in a statement is immaterial. The arguments
-- within a carrier are positional and must never be reordered.
intern :: Proposition -> Proposition
intern (LawAt r (Heads hs) q) = LawAt r (Heads (sort hs)) q
intern p = p

indexFrom :: Authored -> [Observation] -> M.Map Text (M.Map Text SlotTrial) -> Normal
indexFrom (Authored rs waiting) cases runs = Normal (map (fmap wordsAt) rs) rows waiting
  where
    wordsAt (Inline w _) = w
    credits = M.fromListWith (flip (++)) [(intern p,[(fst (sourceRef w),c)]) | r <- rs,
              Inline w cs <- toList r,(p,c) <- cs]
    results = M.fromListWith (flip (++))
      [(subject t,[Result (caseSupport t) (caseInput t) (caseLeft t) (caseRight t) (caseScope t)]) | t <- cases]
    subject t = case caseSubject t of
      LawSubject r -> LawAt r (Heads [caseInstance t]) Strictly
      ProposalSubject k -> ModelAt k (T.unwords (caseInstance t))
    matrix (Hierarchy (FillSlot target _ _)) = M.lookup target runs
    matrix _ = Nothing
    rows = [Row p (M.findWithDefault [] p credits) (M.findWithDefault [] p results) (matrix p)
           | p <- M.keys (M.union (fmap (const ()) credits) (fmap (const ()) results))]

project :: Normal -> Parser (LawRecord,[Observation])
project index = do
  let rows = propositions index
      sources = readings index
      ids = [fst (sourceRef w) | r <- sources, w <- toList r]
      bySource = M.fromListWith (flip (++))
        [(i,[(p,c)]) | Row p cs _ _ <- rows, (i,c) <- cs]
      items (WordsAt (i,rev) t loc refs notes) = do
        unless (not (T.null i) && rev > 0) (fail "Missing judgement address")
        unless (all coverage notes) (fail "Only coverage notes belong here")
        cs <- mapM interpret (M.findWithDefault [] i bySource)
        xs <- maybe (fail "Empty passage") pure (NE.nonEmpty (cs ++ map (uncurry Refers) refs ++ notes))
        pure (t,loc,xs)
      external x = do
        (t,at,xs) <- items x
        maybe (fail "Missing quotation site") (\l -> pure (Passage t l xs (sourceRef x))) at
      local stamp = do
        (t,at,xs) <- items (obsEntry stamp)
        unless (at == Nothing) (fail "Local claim marked as a quotation")
        pure (EditorialStatement t xs (sourceRef <$> stamp))
  unless (length ids == M.size (M.fromList [(k,()) | k <- ids])) (fail "Duplicate source address")
  let keys = map proposition rows
  unless (keys == M.keys (M.fromList [(k,()) | k <- keys])) (fail "Duplicate or unordered proposition")
  forM_ rows $ \(Row p cs ts _) -> do
    unless (not (null cs) && nub cs == cs) (fail ("Missing or duplicate attribution for " ++ show p))
    case p of
      LawAt _ (Heads hs) _ -> unless (sort (nub hs) == hs && not (null hs) && all (\h -> not (null h) && all portableAddress h) hs)
        (fail "Invalid proposition heads")
      _ -> pure ()
    forM_ [vs | (_,c) <- cs, Just vs <- [about c]] $ \vs ->
      unless (not (M.null vs) && all (validPin . uncurry Release) (M.toList vs)) (fail "Invalid report edition")
    forM_ ts $ \(Result k _ _ _ _) ->
      unless (any ((== Just k) . witness . snd) cs) (fail ("Unlinked observation " ++ show k))
  let rs = [r | r <- sources, case r of LocalReading{} -> False; _ -> True]
  os <- case [xs | LocalReading xs <- sources] of
    [xs] | not (null xs) -> pure xs
    _ -> fail "Missing Functorium reading"
  tree <- traverse (traverse external) rs
  own <- traverse local os
  either (fail . T.unpack) pure (checkHistory own)
  cases <- concat <$> mapM outcomes rows
  let runs = M.fromList [(target,xs) | Row (Hierarchy (FillSlot target _ _)) _ _ (Just xs) <- rows]
      record = LawRecord (tree ++ [LocalReading []]) own (pending index) runs
      byId = M.fromList [(caseSupport t,t) | t <- cases]
  unless (not (any M.null (M.elems runs))) (fail "Empty slot trials")
  forM_ [(k,n) | Row (ModelAt k n) _ _ _ <- rows,
                   M.member (snd (T.breakOnEnd "/" k)) runs] $ \(k,n) ->
    unless (M.lookup n (runs M.! snd (T.breakOnEnd "/" k)) == Just (Reuses (modelId k n)))
      (fail "Missing model in slot trials")
  forM_ (M.toList runs) $ \(target,xs) -> forM_ (M.toList xs) $ \(n,x) -> case x of
    Reuses k | Just t <- M.lookup k byId, caseInstance t == [n],
               ProposalSubject claim <- caseSubject t, snd (T.breakOnEnd "/" claim) == target -> pure ()
    _ | validMeasurement x -> pure ()
    _ -> fail "Invalid slot evidence"
  unless (indexRecord record cases == index) (fail "Noncanonical proposition, attribution or evidence")
  pure (record,cases)
  where
    outcomes (Row p _ ts _) = mapM (outcome p) ts
    outcome p (Result k x a b s) = case p of
      LawAt r (Heads [h]) Strictly -> pure (Observation (LawSubject r) h x k a b s)
      ModelAt key m -> pure (Observation (ProposalSubject key) [m] x k a b s)
      _ -> fail "An experiment must name its carrier"

-- These are views for the article, hierarchy and audit queries. None is
-- accepted as an authored assertion or published as an independent fact.
interpret :: (Proposition,Credit) -> Parser ReadingItem
interpret (p,Credit mode sign reviewed link own versions) = case p of
  MethodType c k -> pure (StatedType c k)
  InstanceAt c h -> pure (StatedInstance c h)
  Hierarchy UsesWitness{} -> fail "A witness belongs to an attribution"
  Hierarchy claim -> pure (Proposes claim)
  ModelAt k m | Just w <- link, w /= modelId k m ->
    pure (Proposes (UsesWitness k w (if sign == Holds then Witness else Contrast)))
  ModelAt k m -> pure (Models k m (if sign == Holds then Witness else Contrast))
  LawAt r extent precision -> case (own,reviewed,link) of
    (Just (o,k),Nothing,Nothing) -> pure (Original r o k)
    -- Superseded observations retain their historical heads even after
    -- a law moves and its live witness gets a new identity.
    (_,Nothing,Just w) | Heads [h] <- extent -> pure (ExpectationFor w (LawSubject r) (if sign == Holds then Agrees else Differs) h)
    (_,Just rev,_) -> do
      let names hs = do
            xs <- mapM named hs
            maybe (fail "No named heads") pure (NE.nonEmpty xs)
          named [h] | n:args <- T.words h = pure (NamedHead n args)
          named _ = fail "Expected a unary class head"
      wording <- case (mode,extent,precision,sign,link) of
        (Requires,Every,Strictly,Holds,Nothing) -> pure Required
        (Recommends,Every,Strictly,Holds,Nothing) -> pure Ideal
        (Requires,Heads hs,Strictly,Holds,Nothing) -> Only <$> names hs
        (Requires,Heads hs,Strictly,Fails,Nothing) -> FailsAt <$> names hs
        (Requires,Heads hs,ModuloLaziness,Holds,Nothing) -> UpToLaziness <$> names hs
        (States,Heads [_],Strictly,Fails,Just w) -> pure (Counterexample w)
        (_,_,_,_,Nothing) -> pure (Testimony mode sign extent precision versions)
        _ -> fail "Invalid assertion"
      pure (Written r wording rev)
    _ -> fail "Missing attribution"

indexRecord :: LawRecord -> [Observation] -> Normal
indexRecord record cases = indexFrom (Authored (map source (recordReadings record)) (unread record)) cases (slotRuns record)
  where
    source (LocalReading _) = LocalReading
      [inline (obsEntry stamp) t Nothing (toList ds) <$ stamp | EditorialStatement t ds stamp <- ourStatements record]
    source r = fmap (\(Passage t l ds key) -> inline key t (Just l) (toList ds)) r
    inline key t loc ds = Inline (WordsAt key t loc [(k,v) | Refers k v <- ds] (filter coverage ds))
                             [a | d <- ds, Just a <- [attribute d]]
    heads = Heads . sort . map namedKey . toList
    carriers = M.fromList [(caseSupport t,caseInstance t) | t <- cases]
    carrier w = Heads [M.findWithDefault [] w carriers]
    plain = Credit States Holds Nothing Nothing Nothing Nothing
    attribute d = case d of
      StatedType c k -> Just (MethodType c k,plain)
      StatedInstance c h -> Just (InstanceAt c h,plain)
      Proposes (UsesWitness k w role) -> Just (ModelAt k (T.unwords (M.findWithDefault [] w carriers)),
        plain { polarity = if role == Witness then Holds else Fails, witness = Just w })
      Proposes x -> Just (Hierarchy x,plain)
      Models k m role -> Just (ModelAt k m,plain { polarity = if role == Witness then Holds else Fails,
                                                    witness = Just (modelId k m) })
      Original r o k -> Just (LawAt r Every Strictly,plain { original = Just (o,k) })
      ExpectationFor w (LawSubject r) result h -> Just (LawAt r (Heads [h]) Strictly,
        plain { witness = Just w, polarity = if result == Agrees then Holds else Fails })
      Written r f rev ->
        let credit = plain { review = Just rev, attitude = Requires }
            write e c = Just (LawAt r e Strictly,c)
        in case f of
          Required -> write Every credit
          Ideal -> write Every credit { attitude = Recommends }
          Only ns -> write (heads ns) credit
          FailsAt ns -> write (heads ns) credit { polarity = Fails }
          UpToLaziness ns -> Just (LawAt r (heads ns) ModuloLaziness,credit)
          Counterexample w -> write (carrier w) credit { attitude = States, polarity = Fails, witness = Just w }
          Testimony mode sign extent precision versions -> Just (LawAt r extent precision,
            credit { attitude = mode, polarity = sign, about = versions })
      _ -> Nothing

data Agreement = Reproduced | NotReproduced | Unreported | OtherVersion deriving (Eq,Show)

applies :: M.Map Text Text -> Credit -> Bool
applies versions c = maybe True (`M.isSubmapOf` versions) (about c)

-- Evidence and reporting are separate. Failure to reproduce says nothing
-- about the validity of the source's example at an older version.
agreement :: M.Map Text Text -> Row -> Maybe Agreement
agreement versions (Row (LawAt _ Heads{} _) cs ts _)
  | any (applies versions) reports = Just (if failed then Reproduced else NotReproduced)
  | failed = Just Unreported
  | not (null reports) = Just OtherVersion
  where
    reports = [c | (_,c) <- cs, review c /= Nothing, polarity c == Fails]
    failed = any (\(Result _ _ l r _) -> l /= r) ts
agreement _ _ = Nothing

conflict :: M.Map Text Text -> Row -> Bool
conflict versions (Row _ cs ts _) = length (nub signs) > 1
  where
    signs = [polarity c | (_,c) <- cs, applies versions c] ++
            [if l == r then Holds else Fails | Result _ _ l r _ <- ts]
