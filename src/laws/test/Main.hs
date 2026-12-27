{-# LANGUAGE OverloadedStrings #-}
module Main where
import Control.Monad (unless)
import Data.Either (isLeft)
import Functorium.Law
import Functorium.Identifiers (ClassId(Functor))
import Data.List.NonEmpty (NonEmpty(..))
import Functorium.Laws
import qualified Functorium.Law.Facts as F
import qualified Data.Map.Strict as M
import Data.Aeson.Types (parseEither)

main :: IO ()
main = do
  let claims = [(LawRef who (name l),equation l) | (who,_,ls) <- book, l <- ls]
      check = validateReadings bookRecord
  either (fail . show) pure (check claims)
  (subject,_):_ <- pure claims
  let named hs = F.intern (F.LawAt subject (Heads hs) Strictly)
  unless (named [["Z","A"],["B"]] == named [["B"],["Z","A"]] &&
          named [["Z","A"]] /= named [["A","Z"]]) (fail "Carrier order changed identity")
  unless (isLeft (check (drop 1 claims))) (fail "An incomplete book passed")
  let quoted = "@'fmap' 'id'@ = 'id'"
      reviewed = Review [] quoted "fmap id = id" "fmap id ≡ id"
      review = validateReview (ModuleHeader "X") quoted "fmap id ≡ id"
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
      versions = M.unions [vs | LocalReading xs <- F.readings ix, Dated _ vs _ <- xs]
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
  unless (invalidStamp (\x -> x {obsDate="invalid"}) && invalidStamp (\x -> x {obsVersions=M.empty}))
    (fail "Each local entry needs its own observation pin")
  let edition = M.singleton "example" "1.0"
      proposal day q = EditorialStatement "An example" (Proposes q :| []) (Dated day edition ())
      first = proposal "2002-01-01" (Introduce "A" "first")
      reference day = proposal day (ParentsOf "B" ["A"])
      dated day = checkHistory [reference day,first]
  unless (dated "2002-01-01" == Right () && isLeft (dated "2001-12-31") &&
          isLeft (checkHistory [first,proposal "2001-12-31" (FillSlot "B" Functor (ViaEffect "A"))]))
    (fail "An assertion predates a named class")
  let archived = bookRecord {ourStatements = [s { observed = (observed s) {obsVersions=edition} }
                                              | s <- ourStatements bookRecord]}
  either (fail . show) pure (validateReadings archived claims)
  (row, (i,c)) <- case [(r,a) | r <- rows, a@(_,v) <- F.attributions r, F.polarity v == Holds] of
    x:_ -> pure x
    [] -> fail "No positive attribution"
  let add a = F.conflict versions row {F.attributions=[(i,c),(i,a)]}
  unless (add c {F.polarity=Fails} && not (add c {F.attitude=Recommends}) &&
          not (add (later c) {F.polarity=Fails})) (fail "Polarity or version ignored")
