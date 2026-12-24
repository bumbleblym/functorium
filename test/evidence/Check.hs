{-# LANGUAGE TemplateHaskell #-}

module Check (checkProvisions) where

import Control.Monad (forM, forM_, unless, when)
import Data.List (nub)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import Derivation (DerivationCheck (..), checkDerivation)
import qualified Functorium as C
import Functorium.Evidence
import Functorium.Normal (Closed, matches)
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
    witness <- resolve p
    case witness of
      Declared name -> pure (cls,t,Just name)
      Derived name -> do
        issues <- checkDerivation provisions p name
        forM_ issues $ \(rule,reason) -> reportError $
          show rule ++ " failed for " ++ Text.unpack label ++ " (" ++ show cls ++ ") at "
          ++ Text.unpack (T.renderTerm t) ++ ": " ++ reason
        pure (cls,t,Nothing)
  unique "provision" checked
  let declared = [(t,(c,n)) | (c,t,Just n) <- checked]
      expected = methodsAt index
      actual t = Set.fromList [m | (u,m) <- declared, u == t]
  forM_ cells $ \(t,_) -> exact t (expected t) (actual t)
  runIO (putStrLn ("Indexed " ++ show (Set.size (Set.unions (Map.elems index))) ++ " methods"))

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
        , candidate C.Apply pair "missingWitness" ] $ \bad ->
    rejects (show bad) (resolve bad)

  -- Unapply and SumAlt share a key. Either one losing its canonical
  -- construction makes the entire match invalid, in either order.
  let split = operationTerm (Operation (Side Dual T.Product) (Side Dual T.Product))
      tagged = operationTerm (Operation (Side Id T.Sum) (Side Id T.Sum))
  unless (matches split tagged && not (Set.null (expected split))) $
    fail "expected a shared method key at Unapply and SumAlt"
  forM_ [[(split,False),(tagged,True)], [(split,True),(tagged,False)],
         [(tagged,False),(split,False)]] $ \mixed ->
    rejects "noncanonical match at a shared key" (checkMatches index mixed)
  checkMatches Map.empty [(split,False),(tagged,False)]

  -- Pistone & Tranchini, extended §5.2. Eliminating x or y first gives
  -- two disjoint cells. Reverse the lookup as well, and count a cell
  -- only once when both forms hit.
  let var c = T.App (T.Var (T.singletonName c)) []
      x = var 'x'
      y = var 'y'
      quantify ns = T.Quant T.Universal [T.Binder (T.singletonName n) T.Type | n <- ns]
      context t = T.fun (T.fun t (var 'w')) (var 'z')
      fork = quantify "xy" (T.fun (T.fun x (T.fun y x)) (context (T.fun y x)))
      l = quantify "y" (context (T.fun y (T.Fix T.Least (T.singletonName 'x') (T.tensor T.Product x y))))
      r = quantify "x" (context (T.fun (T.fun x x) x))
      m1 = (C.Apply,mkName "m1")
      m2 = (C.Apply,mkName "m2")
      shared = indexMethods [(fork,m1)]
  unless (not (matches l r) && all ((== Set.singleton m1) . methodsAt shared) [fork,l,r] &&
          methodsAt (indexMethods [(l,m1),(r,m2)]) fork == Set.fromList [m1,m2]) $
    fail "index must collect methods across every common form"
  checkMatches shared [(fork,False)]
  checkMatches shared [(l,True),(r,True)]
  rejects "different forms of one method" (checkMatches shared [(l,True),(r,False)])

  -- Require the explicit absorption hit. Track the Fiore examples
  -- against direct comparison as their coverage changes.
  let void = T.unit T.Sum
      neg t = T.fun t void
      both = T.tensor T.Product
      direct = both (neg x) (T.fun x y)
      entries = [(neg (neg (neg x)),m1),(both x (neg x),m2)]
      byVoid = indexMethods entries
  unless (methodsAt (indexMethods [(direct,m1)]) (neg x) == Set.singleton m1) $
    fail "index missed an explicit absorption"
  forM_ [neg x,void,x] $ \t ->
    unless (methodsAt byVoid t == Set.fromList [m | (s,m) <- entries, matches s t]) $
      fail "index and comparison disagree on the Fiore examples"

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

  -- Resolve the type before checking the body. Each negative control
  -- must fail exactly the named checks, independently of reporting order.
  let expect checks pool p = do
        Derived name <- resolve p
        issues <- checkDerivation pool p name
        unless (Set.fromList (map fst issues) == Set.fromList checks) $
          fail (show p ++ " expected " ++ show checks ++ ", got " ++ show issues)
      fromClass cls = [p | p@(Provision c _ _) <- provisions, c == cls]
      unquoted = candidate C.MonadPlus zero "unquotedZero"
      unzipF = candidate C.Functor split "unzip'Functor"
      sumAltF = candidate C.Functor tagged "sumAlt'Functor"
      alias = candidate C.Applicative split "derivedUnzip"
  -- Two derived cells can share a method key. Only the exact term of
  -- the superclass makes this stronger constraint redundant.
  expect [] provisions unzipF
  expect [] [alias,sumAltF] alias
  expect [Minimality] [alias,unzipF] alias
  forM_ ["chosenZero","namedZero","hiddenZero","unrelatedZero"] $ \w -> do
    let p = candidate C.MonadFail zero w
    expect [NoChosenValues] [p] p
  expect [NoChosenValues] [unquoted] unquoted

  -- Rep f ~ Bool is extra evidence. Check the quoted body independently
  -- so that rejecting the constraint cannot mask acceptance of the reindexing.
  let zipAt = candidate C.Representable pair
      same = zipAt "zip'SamePosition"
      different = zipAt "zip'DifferentPositions"
  expect [] provisions (zipAt "zip'Representable")
  expect [] [same] same
  rejects "zip requiring Rep f ~ Bool" (resolve different)
  Just reindexed <- lookupValueName "zip'DifferentPositions"
  issues <- checkDerivation [different] different reindexed
  unless (map fst issues == [NoChosenValues]) $
    fail ("expected only the choice of a different position, got " ++ show issues)

  -- Keep the body fixed and change only its competing providers.
  -- Alternative is a direct superclass, Applicative a transitive one.
  forM_ [ (candidate C.MonadPlus zero "derivedZero", C.Alternative)
        , (candidate C.MonadZip pair "derivedZip", C.Applicative) ] $ \(p@(Provision cls _ _),parent) -> do
    expect [] [p] p
    expect [Minimality] (p : fromClass cls) p
    expect [Minimality] (p : fromClass parent) p
  expect [NoChosenValues,Minimality] (unquoted : provisions) unquoted
  pure []
  where
    rejects label action = do
      accepted <- recover (pure False) (action >> pure True)
      when accepted (fail ("accepted invalid evidence " ++ label))
    unique what xs = unless (nub xs == xs) (fail ("duplicate " ++ what))

-- Group by method, since different forms of one method can reach
-- different cells. Several common forms still count as one match.
checkMatches :: Map.Map Closed (Set.Set Method) -> [(T.Term,Bool)] -> Q ()
checkMatches index cells =
  forM_ (Map.toList byMethod) $ \(method,ts) ->
    when (length ts > 1 && not (all snd ts)) $
      fail ("method " ++ show method ++ " matches multiple cells including " ++
            show [T.renderTerm t | (t,False) <- ts] ++ " without a canonical provider")
  where
    byMethod = Map.fromListWith (++)
      [(m,[cell]) | cell@(t,_) <- cells, m <- Set.toList (methodsAt index t)]

exact :: T.Term -> Set.Set Method -> Set.Set Method -> Q ()
exact t expected actual =
  unless (expected == actual) $ fail $
    Text.unpack (T.renderTerm t) ++ " missing " ++ show (Set.toList (expected Set.\\ actual))
    ++ ", unexpected " ++ show (Set.toList (actual Set.\\ expected))

data Witness = Declared Name | Derived Name

-- Establish the witness's identity, owner and type independently of the
-- two checks that apply only to local derivations.
resolve :: Provision -> Q Witness
resolve (Provision cls expected (WitnessName label)) = do
  let witness = Text.unpack label
      reject msg = fail (witness ++ " (" ++ show cls ++ "): " ++ msg)
  here <- loc_module <$> location
  owner <- className cls
  name <- lookupValueName witness >>= maybe (reject "missing witness") pure
  info <- reify name
  (ty,source) <- case info of
    ClassOpI _ t c | c == owner -> pure (t, Declared name)
                   | otherwise -> reject ("method belongs to " ++ show c)
    VarI _ t _ | nameModule name == Just here -> pure (t, Derived name)
    _ -> reject "expected a class method or a local definition"
  actual <- signature cls owner ty
  unless (T.kindOf [] actual == Right T.Type && T.kindOf [] expected == Right T.Type &&
          matches actual expected) $
    reject ("expected " ++ Text.unpack (T.renderTerm expected) ++ ", got " ++ pprint ty)
  pure source
