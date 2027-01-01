{-# LANGUAGE OverloadedStrings #-}
module Main where
import System.Environment (lookupEnv)
import Control.Monad (unless)
import qualified Data.Text as Text
import Data.Either (isLeft)
import Functorium.Law
import Functorium.Identifiers (ClassId(Functor,Alt,Plus,Inalt,Inplus,Alternative), packageName)
import Functorium.Declarations (declaration,instanceDecls,headLabel,headKey)
import Data.List.NonEmpty (NonEmpty(..))
import Functorium.Laws
import qualified Functorium.Law.Facts as F
import qualified Functorium.Law.Record as R
import qualified Data.Map.Strict as M
import qualified Data.Aeson.KeyMap as KM
import Data.Aeson (Value(..), ToJSON(..), FromJSON(..), fromJSON, Result(..), object, (.=))
import Data.Aeson.Types (parseEither)

main :: IO ()
main = do
  directory <- maybe "." (++ "/src/laws") <$> lookupEnv "FUNCTORIUM_DATA"
  (bookRecord,lawCases) <- loadBook directory
  let key = R.Address "passage"
      window = R.Window key "verbatim" Nothing
      tree = R.Record [LocalReading [Dated "2026-01-01" Nothing Nothing window]] [] []
      entry = R.Coverage (Summary Functor)
      receipt day = R.Judged "record reader" (day <> "T10:30:00Z")
      judge previous body = R.Judgement key previous body (receipt "2026-01-01")
      batch day row = R.Batch "reader" day "reviewed the source"
                        (row {R.recorded=receipt day} :| [])
      begin = batch "2026-01-01" (judge Nothing (entry :| []))
      revise n = batch "2026-01-02" (judge (Just n) (R.Coverage (Explains Functor) :| []))
      audit t = parseEither (F.interpretRecord M.empty [] t)
      invalidReview = isLeft . audit tree
      empty = R.Record [] [] []
      withReceipt r = begin {R.judgements=fmap (\x -> x {R.recorded = r}) (R.judgements begin)}
      history :: [R.Batch (F.Proposition,F.CreditF F.Selection)]
      history = [begin,revise 1]
  unless (isLeft (parseEither (F.interpretRecord (M.singleton "unused" "old") [] tree) history))
    (fail "Accepted an orphan migration target")
  let rejects :: (FromJSON a, ToJSON a) => a -> Bool
      rejects row = case toJSON row of
        Object fields ->
          let accepts x = case fromJSON (Object x) `asTypeOf` Success row of
                Success _ -> True
                Error _ -> False
          in accepts fields && not (accepts (KM.insert "unknown" Null fields))
        _ -> False
  unless (and [rejects (R.Judged "reviewer" "now"),rejects (R.Assertion (1 :: Int)),
               rejects (F.ModelAt "proposal" "carrier"),rejects DesignNotes,
               rejects (Within (DocumentTarget "paper") (Section "law")),
               rejects (Restated "review")])
    (fail "Unknown field accepted on an authored constructor")
  unless (all invalidReview [[],[begin,begin],[revise 1],[begin,revise 2],history ++ [revise 1],
          [begin,(revise 1) {R.date="2025-01-01"}],[begin {R.reviewer=""}],[begin {R.reason=""}],
          [withReceipt (R.Judged "" "2026-01-01T01:02:03Z")],
          [withReceipt (R.Judged "reader" "2026-01-01")],
          [withReceipt (R.Repository (Text.replicate 40 "a") "2026-01-02T01:02:03Z")],
          [withReceipt (R.Repository "unknown" "2026-01-01T01:02:03Z")],
          [batch "2026-01-01" (judge Nothing (entry :| [entry]))],
          [batch "2026-01-01" (judge Nothing (R.Coverage (Proposes (Retire "X" [])) :| []))]] &&
          isLeft (audit empty [begin]) && isLeft (audit tree {R.archive=R.readings tree} [begin]))
    (fail "Invalid revision or lost statement passed the reading audit")
  case parseEither (R.resolve tree) history of
    Right [LocalReading [Dated _ _ _ (w,R.Revision 2 _ (R.Coverage (Explains Functor) :| []))]]
      | w == window -> pure ()
    _ -> fail "The latest judgement must resolve to the original verbatim passage"
  unless shapeControl (fail "Count, position and dependent family controls failed")
  -- Resolve the coherence equations by the methods related, then check
  -- coverage by full owner and name. Two sets can have the same title.
  let coherence =
        [(slot, cls, MethodRef cls operation, other)
        | (slot,cls,operation,others) <-
            [("Sum",Alt,"<!>",[MethodRef Inalt "swerved",MethodRef Alternative "<|>"]),
             ("Zero",Plus,"zero",[MethodRef Inplus "reject",MethodRef Alternative "empty"])]
        , other <- others]
      refs left right =
        [LawRef owner (name l) | (owner,_,ls) <- book, l <- ls,
          all (`elem` identifiers l) [left,right]]
      tested cls ref trials =
        or [n > 0 | (r,h,n,_) <- trials, r == ref,
                    i <- instanceDecls (declaration cls), headLabel i == ["[]"], headKey i == Just h]
  mapM_ (\(slot,cls,left,right) -> case refs left right of
      [ref] | lawOwner ref == SetOwner (ExternalSet slot) ->
        let foreignOwner (r,h,n,w) = (if r == ref then r {lawOwner=ClassOwner cls} else r,h,n,w)
        in unless (tested cls ref probeCoverage &&
                   not (tested cls ref (map foreignOwner probeCoverage)))
           (fail ("No real list applications for " ++ show ref))
      found -> fail ("Expected one slot law for " ++ show (left,right,found))) coherence
  let claims = [(LawRef who (name l),equation l) | (who,_,ls) <- book, l <- ls]
      check = validateReadings bookRecord
  either (fail . show) pure (check claims)
  let accepts fact = validateReadings bookRecord
        {ourStatements=ourStatements bookRecord ++
          [EditorialStatement "Declaration test" (fact :| []) (Dated "2026-12-31" Nothing Nothing ("test",1))]} claims
  unless (accepts (StatedType Functor "fmap") == Right () &&
          isLeft (accepts (StatedType Functor "pure")) &&
          isLeft (accepts (StatedInstance Functor ["Missing.Instance"])))
    (fail "Statement did not resolve uniquely at its declaring class")
  let atFile whereAt = validateReadings bookRecord {recordReadings=map place (recordReadings bookRecord)} claims
        where place (DocumentReading d@Document{pin=ReleaseFile{}}) = DocumentReading d
                {entries=[(whereAt,ps) | (_,ps) <- entries d]}
              place r = r
  unless (all (isLeft . atFile) [File "../other", Issue 0, Comment (-1)]) (fail "A file location must stay inside its source")
  (subject,_):_ <- pure claims
  let expected = [(subject,[h],1,Nothing) | h <- ["A","B"]]
      at n = [(subject,["A"],1),(subject,["B"],n)]
  unless (null (coverageGaps expected (at 1)) &&
          all ((==[(subject,["B"])]) . coverageGaps expected) [take 1 (at 1),at 0])
    (fail "Another carrier cannot stand in for a missing or empty generic run")
  let termsByRef = termIndex [(owner,ls) | (owner,_,ls) <- book]
      sample r h a b = Observation (LawSubject r) [h] "input" "ref" a b Sampled
      positive = sample subject "A" "1" "1"
  -- Use an actual unrestricted law for the ordered list of failures.
  base <- either (fail . show) pure (decisions termsByRef bookRecord [])
  unrestricted:_ <- pure [k | (k,d) <- M.toList base, obligation d == AllInstances,
                    null (violations d), k /= subject]
  let failure h = sample unrestricted h "1" "2"
      observations = [failure "Z",positive,failure "B",(failure "Z") {caseLeft="2",caseInput="another"}]
  ds <- either (fail . show) pure (decisions termsByRef bookRecord observations)
  unless (violations (ds M.! unrestricted) == [["Z"],["B"]] &&
          snd (atCarrier (ds M.! unrestricted) ["Z"]) == Falsified &&
          snd (atCarrier (ds M.! subject) ["A"]) == SampleOnly)
    (fail "Lost or reordered interleaved evidence")
  t:_ <- pure lawCases
  let evidence = validateEvidence termsByRef (\_ _ -> True) bookRecord
      -- Both paths call assess. Check the decisions against the actual
      -- observations too, so even identical errors or omissions fail.
      lawOutcomes = [(r,caseInstance o,caseLeft o /= caseRight o)
                    | o <- lawCases, LawSubject r <- [caseSubject o]]
      accounted rules (r,h,differs) = case M.lookup r rules >>= M.lookup h . carrierLevels of
        Just (_,finding) -> finding /= Untested && (not differs || finding == Falsified)
        Nothing -> False
      agrees (Right verified) (Right projected) =
        verified == projected && M.keysSet verified == M.keysSet termsByRef &&
        all (accounted verified) lawOutcomes
      agrees _ _ = False
      validated = evidence lawCases
  unless (agrees validated (decisions termsByRef bookRecord lawCases))
    (fail "Law decisions lost an observation or its counterexample")
  -- Recompute the projection after losing a run or reporting a passing
  -- sample in its place. Pick a head without a separate documented result.
  (failedLaw,carrier):_ <- pure [(r,h) | (r,h,True) <- lawOutcomes,
                                M.notMember h (carrierLevels (base M.! r))]
  let thisCarrier o = caseSubject o == LawSubject failedLaw && caseInstance o == carrier
      remaining = filter (not . thisCarrier) lawCases
      pass = Observation (LawSubject failedLaw) carrier "input" "ref" "1" "1" Sampled
      recompute = decisions termsByRef bookRecord
  Right missing <- pure (recompute remaining)
  Right hidden <- pure (recompute (pass:remaining))
  unless (not (agrees (Right hidden) (Right hidden) || agrees (Right missing) (Right missing)))
    (fail "Matching decisions concealed an observed failure")
  unless (evidence (lawCases ++ [t]) == Left "Duplicate observation")
    (fail "Duplicate observation key lost during indexing")
  -- A malformed link must fail before the finite trial or proof is
  -- inspected. A generic probe is itself invalid on a proposal.
  let claim = "example"
      ident = modelId claim "M"
      own = EditorialStatement "test" (Models claim "M" Witness :| []) (Dated "2000-01-01" Nothing Nothing ("test",1))
      model = Observation (ProposalSubject claim) ["M"] "input" ident "0" "0" Sampled
      modelRecord = assemble [] [] [own] []
      trial row = validateEvidence termsByRef (\_ _ -> True) modelRecord [row]
      malformed = model { caseScope = GenericProbe }
      invalid = trial malformed
      rejected = decisions termsByRef modelRecord [malformed]
  unless (invalid == rejected && not (agrees invalid rejected))
    (fail "Identical validation errors passed as decisions")
  unless (trial model == Right M.empty &&
          trial model { caseInstance = ["other"] } == Left ("Invalid model identity for " <> ident) &&
          invalid == Left "Generic observations record law differences only" &&
          trial malformed { caseSupport = "" } == Left "Invalid observation support" &&
          trial malformed { caseInstance = ["other"] } == Left ("Invalid model identity for " <> ident) &&
          trial malformed { caseSubject = ProposalSubject "other" } == Left ("Invalid model identity for " <> ident))
    (fail "The evidence checker must authenticate the model before evaluating its scope")
  let named hs = F.intern (F.LawAt subject (Heads hs) Strictly)
  unless (named [["Z","A"],["B"]] == named [["B"],["Z","A"]] &&
          named [["Z","A"]] /= named [["A","Z"]]) (fail "Carrier order changed identity")
  unless (isLeft (check (drop 1 claims))) (fail "An incomplete book passed")
  let draft fields extras = parseEither parseJSON (object
        (["attitude" .= F.Requires, "polarity" .= F.Holds, "review" .= object
          (["reasons" .= ([] :: [Reason]), "excerpt" .= [0,1 :: Int]] ++ fields)] ++ extras))
        :: Either String (F.CreditF F.Selection)
  unless (not (isLeft (draft [] [])) &&
          all (\k -> isLeft (draft [k .= ("stale" :: String)] [])) ["raw","rendered","printed"] &&
          isLeft (draft [] ["disposition" .= NotRequired]))
    (fail "A computed text or a duplicate disposition entered credit")
  let quoted = "@'fmap' 'id'@ = 'id'"
      reviewed = Review [] quoted "fmap id = id" "fmap id ≡ id"
      review = validateReview (ModuleHeader "X") quoted "fmap id ≡ id"
  let select = parseEither (F.excerptReview renderHaddock ("🪐" <> quoted <> "…") "fmap id ≡ id")
      excerptAt offset size = select (F.Selection [] (offset,size))
  unless (excerptAt 1 (Text.length quoted) == Right reviewed &&
          all isLeft [excerptAt (-1) 1,excerptAt 0 0,excerptAt 1 (Text.length quoted + 2)])
    (fail "Excerpt address lost its exact window, markup or book rendering")
  unless (review reviewed == Right () && isLeft (review reviewed { rendered = quoted }))
    (fail "Invalid rendering check")
  let publication = Publication (Citation "Paper" [] Nothing "url") (Page 2)
      paper = validateReview publication quoted quoted
  unless (paper (Review [] quoted quoted quoted) == Right () && isLeft (paper reviewed { printed = quoted }))
    (fail "Paper text was interpreted as Haddock")
  let stale p = case site p of
        Site n (Just (ModuleSource pkg _ m)) ->
          p { site = Site n (Just (ModuleSource pkg "0" m)) }
        _ -> p
      changed = bookRecord { recordReadings = map (fmap stale) (recordReadings bookRecord) }
  unless (isLeft (validateReadings changed claims)) (fail "Stale re-export source version passed")

  let ix = F.indexRecord bookRecord lawCases
      rows = F.propositions ix
      parse = parseEither F.project
      bad rs = isLeft (parse ix {F.propositions = rs})
      versions = M.fromList [(packageName (pkgName p),pkgVersion p) | p <- recordPackages bookRecord]
      later c = c { F.about = Just (M.singleton "comonad" "0") }
      other r = r { F.attributions = [(i,later c) | (i,c) <- F.attributions r] }
      results = map (F.agreement versions) rows
      statuses = [r | r <- rows,F.agreement versions r == Just F.Reproduced]
  unless (parse ix == Right (bookRecord,lawCases) && bad (rows ++ rows) &&
          bad [r { F.evidence = [] } | r <- rows] &&
          bad [r { F.attributions = [] } | r <- rows]) (fail "Invalid proposition index passed")
  unless (not (null statuses) && Just F.Unreported `elem` results &&
          all (\r -> F.agreement versions (other r) == Just F.Unreported &&
                     F.agreement versions r {F.evidence=[]} == Just F.NotReproduced) statuses)
    (fail "Reports and trials were conflated")
  let invalidStamp replace = isLeft (parse ix {F.readings = map change (F.readings ix)})
        where change (LocalReading (x:xs)) = LocalReading (replace x:xs)
              change r = r
  unless (invalidStamp (\x -> x {obsDate="invalid"}))
    (fail "Each local entry needs its own observation pin")
  let proposal day q = EditorialStatement "An example" (Proposes q :| []) (Dated day Nothing Nothing (day,1))
      intro = proposal "2002-01-01" (Introduce "A" "first")
      first = intro { observed = (observed intro) { obsBasis = Just DesignNotes } }
      reference day = proposal day (ParentsOf "B" ["A"])
      dated day = checkHistory [reference day,first]
  unless (isLeft (checkHistory [intro]) && dated "2002-01-01" == Right () && isLeft (dated "2001-12-31") &&
          isLeft (checkHistory [first,proposal "2001-12-31" (FillSlot "B" Functor (ViaEffect "A"))]))
    (fail "An assertion predates a named class")
  let correction j day = let s = reference day in s { observed = (observed s) {obsSupersedes=Just j} }
      change = correction "2002-01-01" "2002-01-02"
      old = reference "2002-01-01"
      live = [old,change]
      mixed = first {conclusions = Proposes (Introduce "A" "first") :| [Proposes (ParentsOf "A" ["C"])]}
      replacement = change {conclusions = Proposes (ParentsOf "A" ["D"]) :| []}
      corrected = [mixed,replacement]
  unless (checkHistory [old,correction "2002-01-01" "2002-01-01T12:00:00Z"] == Right () &&
          isLeft (checkHistory [old,correction "2002-01-01" "2002-01-01T24:00:00Z"]) &&
          checkHistory live == Right () && activeEntries observed live == [change] &&
          activeEntries observed (reference "2003-01-01":live) == [reference "2003-01-01",change] &&
          isLeft (checkHistory [old,correction "missing" "2003-01-01"]) &&
          checkHistory corrected == Right () &&
          editorialClaims bookRecord {ourStatements=corrected} ==
            [Proposes (Introduce "A" "first"),Proposes (ParentsOf "A" ["D"])] &&
          all (isLeft . checkHistory) [[change],live ++ [change],[old,correction "2002-01-01" "2002-01-01"]])
    (fail "Invalid correction history")
  (row, (i,c)) <- case [(r,a) | r <- rows, a@(_,v) <- F.attributions r, F.polarity v == Holds] of
    x:_ -> pure x
    [] -> fail "No positive attribution"
  let add a = F.conflict versions row {F.attributions=[(i,c),(i,a)]}
  unless (add c {F.polarity=Fails} && not (add c {F.attitude=Recommends}) &&
          not (add (later c) {F.polarity=Fails})) (fail "Polarity or version ignored")
