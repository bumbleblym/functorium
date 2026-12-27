{-# LANGUAGE OverloadedStrings #-}
module Main where
import Control.Monad (unless)
import Data.Either (isLeft)
import Functorium.Law
import Functorium.Laws

main :: IO ()
main = do
  let claims = [(LawRef who (name l),equation l) | (who,_,ls) <- book, l <- ls]
      check = validateReadings bookRecord
  either (fail . show) pure (check claims)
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
