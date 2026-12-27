module Main where
import Control.Monad (unless, forM_)
import Data.List (nub)
import Functorium.Declarations
import Functorium.ProposalEvidence

main :: IO ()
main = do
  let singleton = checkInputs [False,False] not
      rejected = checkInputs [False,False,True] not
      arrows = experiments (\_ _ _ t -> contrasts t)
  unless (passed singleton && contrasts singleton == ["False"] &&
          counts singleton == (2,2) && counts (checkInputs [True,False,True] not) == (1,3) &&
          not (passed rejected) && contrasts rejected == ["False","True"])
    (fail "Contrast and predicate used different inputs")
  unless (["(False,False)","(False,True)"] `elem` arrows &&
          ["Left False","Left True"] `elem` arrows)
    (fail "A Boolean alone cannot witness a pair or sum comparison")
  let ids = map classId declarations
  unless (not (null ids) && ids == nub ids) (fail "Empty or ambiguous declarations")
  forM_ declarations $ \d -> do
    either (fail . show) pure (checkDeclaration d)
    unless (all (\(Super _ c _) -> c `elem` ids) (parents d)) (fail "Missing superclass")
