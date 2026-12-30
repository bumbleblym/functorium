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
  unless (E.validate E.trials && not (E.validate []))
    (fail ("Unexpected research observations " ++ show [t | t@(E.Experiment _ _ _ v b) <- E.trials, b /= (v==Nothing)]))
  -- Preserve every other result. Flipping the entire table together
  -- would let a validator that only inspects its first row pass.
  forM_ E.trials $ \row@(E.Experiment k d n failure expected) -> do
    let substitute replacement = [if t == row then replacement else t | t <- E.trials]
    unless (all (not . E.validate)
      [row:E.trials, substitute (E.Experiment k d 0 failure expected),
       substitute (E.Experiment k d n failure (not expected))])
      (fail ("Ignored experiment " ++ show k))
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
  let focus project = getConst (C.to project collect (True,False)) == [True]
      visits run = run bits == bits && null (run [])
      folded = getConst . C.folded collect
  unless (focus fst && not (focus snd) && visits folded &&
          all (not . visits) [reverse . folded, take 1 . folded, const bits])
    (fail "Getter must visit its focus and Fold must collect zero or more in order")
  let pairs = [(s,a) | s <- [False,True],a <- [False,True]]
      shapes = map Left [False,True] ++ map Right pairs
      point = Just
      f a = if a then Just False else Nothing
      g a = [a,not a]
      natural = maybe [] (:[])
      affine = C.affineTraverse point
  let singletonLaw duplicate walk x@(s,a) =
        duplicate x == (s,x) &&
        C.singletonTraverse Identity x == Identity x &&
        C.singletonTraverse (Compose . fmap g . f) x ==
          Compose (fmap (C.singletonTraverse g) (walk x)) &&
        natural (walk x) == C.singletonTraverse (natural . f) x &&
        C.fromReader (C.toReader id) x == x && C.toReader (C.fromReader (,)) a s == (a,s)
      affineLaw walk x =
        C.affineTraverse Identity Identity x == Identity x &&
        C.affineTraverse (Compose . Just . (:[])) (Compose . fmap g . f) x ==
          Compose (fmap (C.affineTraverse (:[]) g) (walk x)) &&
        natural (walk x) == C.affineTraverse (:[]) (natural . f) x &&
        walk x == traverse (C.singletonTraverse f) x
      singletonHolds duplicate walk = all (singletonLaw duplicate walk) pairs
      affineHolds walk = all (affineLaw walk) shapes
      realWalk = C.singletonTraverse f
  unless (singletonHolds C.duplicateSingleton realWalk &&
          not (singletonHolds (\x -> (snd x,x)) realWalk) &&
          not (singletonHolds C.duplicateSingleton Just))
    (fail "Singleton traversal, duplication or adjunction")
  unless (affineHolds (affine f) && not (affineHolds Just) &&
          not (affineHolds (either (const Nothing) (affine f . Right))))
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
