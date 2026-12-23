{-# LANGUAGE TemplateHaskell #-}

module Check (checkProvisions) where

import Control.Monad (forM, forM_, unless, when)
import Data.List (intersect, nub)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Data.Zip
import Derivation (checkBody)
import qualified Functorium as C
import Functorium.Evidence
import Functorium.Operations (Operation (..), Orientation (..), Side (..), binaryOperations, operationTerm, unitTerm)
import qualified Functorium.Term as T
import Language.Haskell.TH
import Methods

-- Run after the witness declaration group, so reify sees GHC's checked types.
checkProvisions :: Q [Dec]
checkProvisions = do
  index <- methodIndex
  let cells = [f op | op <- binaryOperations, f <- [operationTerm,unitTerm]]
      classify = matchCells cells index
      check = checkWitness classify
      assignments = Map.fromListWith Set.union
        [(t,Set.singleton m) | (ks,ms) <- Map.toList index, m@(c,_) <- Set.toList ms, t <- classify c ks]
      expected t = Map.findWithDefault Set.empty t assignments
  checked <- forM provisions $ \p@(Provision cls t (WitnessName label)) -> do
    (method,inherited) <- check p
    unless (null inherited) $ reportError $
      Text.unpack label ++ " (" ++ show cls ++ ") at " ++ Text.unpack (T.renderTerm t)
      ++ " is already provided by " ++ show inherited
    pure (cls,t,method)
  unique "provision" checked
  let declared = [(t,(c,n)) | (c,t,Just n) <- checked]
      actual t = Set.fromList [m | (u,m) <- declared, u == t]
  forM_ cells $ \t -> exact t (expected t) (actual t)
  forM_ [(c,t) | (c,t,Nothing) <- checked] $ \(c,t) ->
    when (any (\(u,(d,_)) -> u == t && c == d) declared) $
      fail ("redundant derivation for " ++ show (c,t))
  runIO (putStrLn ("Indexed " ++ show (sum (map Set.size (Map.elems index))) ++ " methods"))

  -- Each change isolates one mismatch while leaving a real witness in scope.
  let pair = operationTerm (Operation (Side Id T.Product) (Side Id T.Product))
      tagged = operationTerm (Operation (Side Id T.Sum) (Side Id T.Sum))
      split = operationTerm (Operation (Side Dual T.Product) (Side Dual T.Product))
      choice = operationTerm (Operation (Side Id T.Sum) (Side Id T.Product))
      zero = unitTerm (Operation (Side Id T.Sum) (Side Id T.Product))
      counit = unitTerm (Operation (Side Dual T.Sum) (Side Dual T.Sum))
      consumer = operationTerm (Operation (Side Dual T.Product) (Side Id T.Product))
      candidate cls t w = Provision cls t (WitnessName (Text.pack w))
  forM_ [ candidate C.KeyZip pair "Data.Zip.zip"
        , candidate C.Zip choice "Data.Zip.zip"
        , candidate C.Unzip tagged "Data.Zip.unzip"
        , candidate C.Unzip tagged "Data.Zip.unzipWith"
        , candidate C.MonadZip tagged "Control.Monad.Zip.munzip"
        , candidate C.Functor split "sumAlt'Functor"
        , candidate C.Functor tagged "unzip'Functor"
        , candidate C.Applicative zero "Control.Applicative.pure"
        , candidate C.RepeatWithIndex zero "Data.Semialign.Indexed.irepeat"
        , candidate C.Comonad counit "Control.Comonad.extract"
        , candidate C.Representable choice "zip'Representable"
        , candidate C.Apply consumer "Data.Functor.Apply.<.>"
        , candidate C.MonadFail zero "chosenZero"
        , candidate C.MonadFail zero "namedZero"
        , candidate C.MonadFail zero "hiddenZero"
        , candidate C.MonadFail zero "unrelatedZero"
        , candidate C.MonadPlus zero "unquotedZero"
        , candidate C.Apply pair "missingWitness" ] $ \bad ->
    rejects (show bad) (check bad)

  -- Full keys coincide, but splitting and preserving a tag are different
  -- cells. Removing the structural evidence must leave the tie unresolved.
  let withMap = (C.Unzip,'Data.Zip.unzipWith)
  case [ks | (ks,ms) <- Map.toList index, Set.member withMap ms] of
    [ks] -> do
      unless (classify C.Unzip ks == [split] && null (matchCells cells Map.empty C.Unzip ks)) $
        fail "unzipWith needs the structural evidence from unzip to break the tie"
      unless (matchCells [split] Map.empty C.Unzip ks == [split]) $
        fail "a unique Yoneda match needs no other method"
    _ -> fail "expected one reified signature for unzipWith"

  -- Losing one method must fail even if its class still appears. Also
  -- check a cell with no declared providers against a spurious addition.
  let emptyCell = operationTerm (Operation (Side Dual T.Sum) (Side Dual T.Product))
  case Set.toList (Set.filter ((== C.Apply) . fst) (actual pair)) of
    m:_:_ -> do
      rejects "missing method" (exact pair (expected pair) (Set.delete m (actual pair)))
      rejects "unexpected method" (exact emptyCell (expected emptyCell) (Set.singleton m))
    _ -> fail "expected both methods of Apply at pairing"
  when (any ((== C.RepeatWithIndex) . fst) (expected zero)) $
    fail "the instance index of irepeat became a universally quantified element"

  -- The corresponding class methods are retained. Local aliases must
  -- pass the type check and still expose the direct or transitive provider.
  forM_ [ (candidate C.MonadPlus zero "derivedZero", C.Alternative)
        , (candidate C.MonadZip pair "derivedZip", C.Applicative) ] $ \(p,parent) -> do
    (_,inherited) <- check p
    unless (inherited == [parent]) (fail ("expected " ++ show parent ++ " to supply " ++ show p))
  pure []
  where
    rejects label action = do
      accepted <- recover (pure False) (action >> pure True)
      when accepted (fail ("accepted invalid evidence " ++ label))
    unique what xs = unless (nub xs == xs) (fail ("duplicate " ++ what))

exact :: T.Term -> Set.Set Method -> Set.Set Method -> Q ()
exact t expected actual =
  unless (expected == actual) $ fail $
    Text.unpack (T.renderTerm t) ++ " missing " ++ show (Set.toList (expected Set.\\ actual))
    ++ ", unexpected " ++ show (Set.toList (actual Set.\\ expected))

-- Check the witness first, then report any superclasses that make a
-- local derivation redundant. Declared methods always stand on their own.
checkWitness :: (C.ClassId -> Keys -> [T.Term]) -> Provision -> Q (Maybe Name,[C.ClassId])
checkWitness classify (Provision cls expected (WitnessName label)) = do
  let witness = Text.unpack label
      reject msg = fail (witness ++ " (" ++ show cls ++ "): " ++ msg)
  here <- loc_module <$> location
  owner <- className cls
  name <- lookupValueName witness >>= maybe (reject "missing witness") pure
  info <- reify name
  (ty,method,inherited) <- case info of
    ClassOpI _ t c | c == owner -> pure (t, Just name, [])
                   | otherwise -> reject ("method belongs to " ++ show c)
    VarI _ t _ | nameModule name == Just here -> do
      checkBody cls name
      pure (t, Nothing, ancestors cls `intersect` providers expected)
    _ -> reject "expected a class method or a local definition"
  actual <- signature cls owner ty
  unless (T.kindOf [] actual == Right T.Type && T.kindOf [] expected == Right T.Type &&
          expected `elem` classify cls (keys actual)) $
    reject ("expected " ++ Text.unpack (T.renderTerm expected) ++ ", got " ++ pprint ty)
  pure (method,inherited)
