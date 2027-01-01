{-# LANGUAGE OverloadedStrings #-}
-- | Compare the released record with the single candidate.
module Review.Policy (assess) where

import Control.Monad (unless, when)
import Data.Aeson
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Law.Record (Judgement(..))
import Review.Stored (readRevision)
import Review.Print

assess :: Layers -> Layers -> [Text] -> Either String Text
assess before after trailers = do
  intent <- case S.toList (S.fromList trailers) of
    [] -> pure Nothing
    [t] | t `elem` ["refactor","interpretation","content"] -> pure (Just t)
        | otherwise -> Left ("Unknown Catalogue-Change: " ++ T.unpack t)
    _ -> Left "Conflicting Catalogue-Change declarations"
  let layer side k = M.findWithDefault "" k side
      difference k = layer before k /= layer after k
      added = any difference ["record","judgements"]
      editorial = difference "content"
      changed = difference "interpretation"
      retain k = let prior side = S.fromList (T.lines (layer side k))
                 in case S.lookupMin (prior before S.\\ prior after) of
                   Nothing -> Right ()
                   Just line -> Left (T.unpack ("Removed or edited " <> k <> " fact " <> T.takeWhile (/='\t') line))
  mapM_ retain ["record","judgements"]
  rows <- parseRows (layer after "judgements")
  let revision (["judgement",key,n],body) = do
        Judgement _ previous _ _ <- readRevision key body
        pure [(key,[(n,maybe 0 id previous)])]
      revision (["batch",_],_) = Right []
      revision _ = Left "Malformed judgement row"
  revisions <- M.fromListWith (++) . concat <$> traverse revision rows
  mapM_ (\(key,ns) -> do
    unless (all (\(n,replaces) -> n == toJSON (replaces+1)) ns) (Left "Wrong judgement revision")
    let known = S.fromList (map fst ns)
    unless (all (\(_,i) -> i == 0 || S.member (toJSON i) known) ns)
      (Left ("Missing judgement predecessor " ++ show key))) (M.toList revisions)
  when (intent == Just "refactor" && (changed || added || editorial))
    (Left "Refactor changed catalogue facts")
  when (intent == Just "refactor" && difference "export") (Left "Refactor changed exported fields")
  when (changed && not added && intent /= Just "interpretation")
    (Left "Interpretation changed without new sources or judgements. Explain it and declare Catalogue-Change: interpretation.")
  let unused = intent == Just "interpretation" && (added || not changed)
            || intent == Just "content" && not (added || editorial)
      changes = ["new source or judgement" | added] ++ ["editorial content changed" | editorial]
             ++ ["interpretation changed" | changed] ++ ["export changed" | difference "export"]
      report = if null changes then ["unchanged"] else changes
      declaration t = (if unused then "unused declaration " else "declared ") <> t
  pure (T.intercalate ", " (report ++ map declaration (maybe [] pure intent)))
