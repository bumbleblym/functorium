module Main where
import qualified Functorium.Experiments as E
import Control.Monad (unless, forM_)
import Data.Functor.Identity (Identity(..))
import Data.Functor.Compose (Compose(..))
import Data.Functor.Const (Const (..))
import qualified Functorium.Constructions as C
import Data.List (nub)
import Functorium.Declarations
import Functorium.ProposalEvidence
import qualified Functorium.Slots as S

main :: IO ()
main = do
  unless (E.validate E.trials && not (E.validate [E.Experiment k d n f (not ok) | E.Experiment k d n f ok <- E.trials]))
    (fail ("Unexpected research observations " ++ show [t | t@(E.Experiment _ _ _ v b) <- E.trials, b /= (v==Nothing)]))
  -- A walk that samples one action ignores both the keys and their values.
  unless (not (E.validate (E.keyedTrials (\f x -> x <$ f False))))
    (fail "An invalid outer walk passed before composition")
  let table f = [f n m | n <- S.axis,m <- S.axis]
  unless (map (S.classify . table) [(*),(+),min,max,const] ==
    [Just S.Times,Just S.Plus,Just S.Minimum,Just S.Maximum,Nothing] &&
    S.classify (drop 1 (table min)) == Nothing)
    (fail "Count functions must identify a unique complete table")
  let singleton = checkInputs [False,False] not
      rejected = checkInputs [False,False,True] not
      arrows = experiments (\_ _ _ t -> contrasts t)
      prod = checkDomain (axis [False,True] `cross` axis [True]) (uncurry (==))
  unless (domainValues prod == [["False","True"],["True"]] &&
          counts prod == (1,2) && contrasts prod == [["False","True"],["True","True"]])
    (fail "Product inputs do not describe the evaluated table")
  unless (passed singleton && contrasts singleton == [["False"]] &&
          counts singleton == (2,2) && counts (checkInputs [True,False,True] not) == (1,3) &&
          not (passed rejected) && contrasts rejected == [["False"],["True"]])
    (fail "Contrast and predicate used different inputs")
  unless ([["(False,False)"],["(False,True)"]] `elem` arrows &&
          [["Left False"],["Left True"]] `elem` arrows)
    (fail "A Boolean alone cannot witness a pair or sum comparison")
  let collect a = Const [a]
      bits = [True,False,False]
  unless (getConst (C.to fst collect (True,False)) == [True] &&
          getConst (C.folded collect bits) == bits &&
          null (getConst (C.folded collect ([] :: [Bool]))))
    (fail "Getter must visit its focus and Fold must collect zero or more in order")
  let pairs = [(s,a) | s <- [False,True],a <- [False,True]]
      shapes = map Left [False,True] ++ map Right pairs
      point = Just
      f a = if a then Just False else Nothing
      g a = [a,not a]
      natural = maybe [] (:[])
      affine = C.affineTraverse point
  forM_ pairs $ \x@(s,a) -> do
    unless (C.duplicateSingleton x == (s,x) &&
            C.singletonTraverse Identity x == Identity x &&
            C.singletonTraverse (Compose . fmap g . f) x ==
              Compose (fmap (C.singletonTraverse g) (C.singletonTraverse f x)) &&
            natural (C.singletonTraverse f x) == C.singletonTraverse (natural . f) x &&
            C.fromReader (C.toReader id) x == x && C.toReader (C.fromReader (,)) a s == (a,s))
      (fail "Singleton traversal, duplication or adjunction")
  forM_ shapes $ \x ->
    unless (C.affineTraverse Identity Identity x == Identity x &&
            C.affineTraverse (Compose . Just . (:[])) (Compose . fmap g . f) x ==
              Compose (fmap (C.affineTraverse (:[]) g) (affine f x)) &&
            natural (affine f x) == C.affineTraverse (:[]) (natural . f) x &&
            affine f x == traverse (C.singletonTraverse f) x)
      (fail "Affine traversal must preserve the empty shape and visit every occupied position")
  -- Audit each declaration here. The catalogue suite independently
  -- checks how GHC declarations project to public classes and edges.
  let unique xs = nub xs == xs
      coherent ds = not (null ds) && unique ids && all valid ds
        where
          ids = map classId ds
          valid d = unique [m | MethodDecl m _ <- methods d] &&
                    all (\(Super _ c _) -> c `elem` ids) (parents d) &&
                    checkDeclaration d == Right ()
      -- Break different fields on real declarations, preserving all
      -- other rows. An omitted superclass argument must fail kinding.
      corrupt transform = map transform declarations
      duplicate d = d {methods = methods d ++ take 1 (methods d)}
      unapply d = d {parents = [Super bs c [] | Super bs c _ <- parents d]}
  unless (coherent declarations && all (not . coherent)
           [[], declarations ++ take 1 declarations, corrupt duplicate, corrupt unapply])
    (fail "Missing, repeated or ill-kinded declarations")
