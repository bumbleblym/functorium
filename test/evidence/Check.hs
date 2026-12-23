{-# LANGUAGE TemplateHaskell #-}

module Check (checkProvisions) where

import Control.Monad (forM, forM_, unless, when)
import Data.List (intersect, nub)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import Derivation (checkBody)
import qualified Functorium as C
import Functorium.Evidence
import Functorium.Normal (Normal, normalise)
import Functorium.Operations (Operation (..), Orientation (..), Side (..), binaryOperations, operationTerm, unitTerm, variance)
import qualified Functorium.Term as T
import Language.Haskell.TH
import Methods

-- Run after the witness declaration group, so reify sees GHC's checked types.
checkProvisions :: Q [Dec]
checkProvisions = do
  index <- methodIndex
  let cells = [(t,isCanonical (variance op) t)
              | op <- binaryOperations, f <- [operationTerm,unitTerm], let t = f op]
  checkMatches index cells
  checked <- forM provisions $ \p@(Provision cls t (WitnessName label)) -> do
    (method,inherited) <- check p
    unless (null inherited) $ reportError $
      Text.unpack label ++ " (" ++ show cls ++ ") at " ++ Text.unpack (T.renderTerm t)
      ++ " is already provided by " ++ show inherited
    pure (cls,t,method)
  unique "provision" checked
  let declared = [(t,(c,n)) | (c,t,Just n) <- checked]
      expected t = Map.findWithDefault Set.empty (normalise t) index
      actual t = Set.fromList [m | (u,m) <- declared, u == t]
  forM_ cells $ \(t,_) -> exact t (expected t) (actual t)
  forM_ [(c,t) | (c,t,Nothing) <- checked] $ \(c,t) ->
    when (any (\(u,(d,_)) -> u == t && c == d) declared) $
      fail ("redundant derivation for " ++ show (c,t))
  runIO (putStrLn ("Indexed " ++ show (sum (map Set.size (Map.elems index))) ++ " methods"))

  -- Each change isolates one mismatch while leaving a real witness in scope.
  let pair = operationTerm (Operation (Side Id T.Product) (Side Id T.Product))
      choice = operationTerm (Operation (Side Id T.Sum) (Side Id T.Product))
      zero = unitTerm (Operation (Side Id T.Sum) (Side Id T.Product))
      counit = unitTerm (Operation (Side Dual T.Sum) (Side Dual T.Sum))
      consumer = operationTerm (Operation (Side Dual T.Product) (Side Id T.Product))
      candidate cls t w = Provision cls t (WitnessName (Text.pack w))
  forM_ [ candidate C.KeyZip pair "Data.Zip.zip"
        , candidate C.Zip choice "Data.Zip.zip"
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

  -- Unapply and SumAlt share a key. Either one losing its canonical
  -- construction makes the entire match invalid, in either order.
  let split = operationTerm (Operation (Side Dual T.Product) (Side Dual T.Product))
      tagged = operationTerm (Operation (Side Id T.Sum) (Side Id T.Sum))
  unless (normalise split == normalise tagged && not (Set.null (expected split))) $
    fail "expected a shared method key at Unapply and SumAlt"
  forM_ [[(split,False),(tagged,True)], [(split,True),(tagged,False)],
         [(tagged,False),(split,False)]] $ \mixed ->
    rejects "noncanonical match at a shared key" (checkMatches index mixed)
  checkMatches Map.empty [(split,False),(tagged,False)]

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

-- A repeated key matters only if a method actually inhabits it. In
-- particular, distinct counits to () can share an unmatched key.
checkMatches :: Map.Map Normal (Set.Set Method) -> [(T.Term,Bool)] -> Q ()
checkMatches index cells =
  forM_ (Map.toList matches) $ \(key,ts) -> case Map.lookup key index of
    Just methods | not (Set.null methods) && length ts > 1 && not (all snd ts) ->
      fail ("methods " ++ show (Set.toList methods) ++ " match multiple cells including " ++
            show [T.renderTerm t | (t,False) <- ts] ++ " without a canonical provider")
    _ -> pure ()
  where
    matches = Map.fromListWith (++) [(normalise t,[(t,flag)]) | (t,flag) <- cells]

exact :: T.Term -> Set.Set Method -> Set.Set Method -> Q ()
exact t expected actual =
  unless (expected == actual) $ fail $
    Text.unpack (T.renderTerm t) ++ " missing " ++ show (Set.toList (expected Set.\\ actual))
    ++ ", unexpected " ++ show (Set.toList (actual Set.\\ expected))

-- Check the witness first, then report any superclasses that make a
-- local derivation redundant. Declared methods always stand on their own.
check :: Provision -> Q (Maybe Name,[C.ClassId])
check (Provision cls expected (WitnessName label)) = do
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
          normalise actual == normalise expected) $
    reject ("expected " ++ Text.unpack (T.renderTerm expected) ++ ", got " ++ pprint ty)
  pure (method,inherited)
