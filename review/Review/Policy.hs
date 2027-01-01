{-# LANGUAGE OverloadedStrings #-}
-- | Declarations license a single adjacent transition. No later commit
-- can explain a change, even if the final range diff is empty.
module Review.Policy (assess) where

import Control.Monad (unless, when)
import Data.Aeson
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import Review.Print

assess :: Layers -> Layers -> Text -> Either String Text
assess before after trailers = do
  intent <- case S.toList (S.fromList (T.words trailers)) of
    [] -> pure "content"
    [x] | x `elem` ["interpretation","content","refactor"] -> pure x
        | otherwise -> Left ("Unknown Catalogue-Change: " ++ T.unpack x)
    _ -> Left "Conflicting Catalogue-Change declarations"
  let layer side k = M.findWithDefault "" k side
      difference k = layer before k /= layer after k
      added = any difference ["record","judgements"]
      editorial = difference "content"
      changed = difference "interpretation"
      unused = intent == "interpretation" && (not changed || added) ||
               intent == "content" && not (T.null (T.strip trailers)) && not added && not editorial
      retain k = let prior side = S.fromList (T.lines (layer side k))
                 in case S.lookupMin (prior before S.\\ prior after) of
                   Nothing -> Right ()
                   Just line -> Left (T.unpack ("Removed or edited " <> k <> " fact " <> T.takeWhile (/='\t') line))
  mapM_ retain ["record","judgements"]
  rows <- parseRows (layer after "judgements")
  let revisions = M.fromListWith (++)
        [(key,[(n,maybe 0 decodeAs (opt (get decision "decision") "supersedes") :: Int)])
        | ([String "judgement",key,n],decision) <- rows]
  mapM_ (\(key,ns) -> do
    unless (all (\(n,replaces) -> n == toJSON (replaces+1)) ns) (Left "Wrong judgement revision")
    let known = S.fromList (map fst ns)
    unless (all (\(_,i) -> i == 0 || S.member (toJSON i) known) ns)
      (Left ("Missing judgement predecessor " ++ show key))) (M.toList revisions)
  when (intent == "refactor" && (changed || added || editorial))
    (Left "Refactor changed catalogue facts")
  when (intent == "refactor" && difference "export") (Left "Refactor changed exported fields")
  when (changed && not added && intent /= "interpretation")
    (Left "Interpretation changed without new sources or judgements. Explain the change and declare Catalogue-Change: interpretation.")
  pure $ T.intercalate ", " $ [intent] ++ ["editorial content changed" | editorial]
    ++ ["new source or judgement" | added] ++ ["interpretation changed" | changed]
    ++ ["unused declaration" | unused]
