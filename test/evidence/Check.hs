{-# LANGUAGE TemplateHaskell #-}

module Check (checkProvisions) where

import Control.Monad (forM, forM_, unless, when)
import Data.List (nub)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import Derivation (DerivationCheck (..), checkDerivation)
import qualified Functorium as C
import Functorium.Universe (universe)
import Functorium.Evidence
import Functorium.Normal (ReductionGraph, connected, graphEdges, componentIds, graphMeasures, matches)
import Functorium.Operations (Operation (..), Orientation (..), Side (..), binaryOperations, operationTerm, unitTerm, polarity)
import qualified Functorium.Term as T
import Language.Haskell.TH
import Methods

-- Run after the witness declaration group, so reify sees GHC's checked types.
checkProvisions :: Q [Dec]
checkProvisions = do
  entries <- methodSignatures
  let cells = [(t,isCanonical (polarity op) t)
              | op <- binaryOperations, f <- [operationTerm,unitTerm], let t = f op]
      index = indexSignatures entries (map fst cells)
      graph = signatureGraph index
      cost = (graphMeasures graph Map.!)
      resolve = resolveIn graph
      expected = (methodMatches index Map.!)
  checkMatches index (Set.fromList [t | (t,True) <- cells])
  forM_ (Map.toList (graphEdges graph)) $ \(source,steps) ->
    forM_ steps $ \(rule,target) ->
      unless (cost target < cost source) $
        fail ("nondecreasing " ++ show rule ++ " at " ++ show source)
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
      actual t = Set.fromList [m | (u,m) <- declared, u == t]
  forM_ cells $ \(t,_) -> exact t (expected t) (actual t)
  runIO $ putStrLn $
    "Indexed " ++ show (length entries) ++ " methods and " ++ show (length cells) ++
    " cells in " ++ show (Map.size (graphEdges graph)) ++ " forms, " ++
    show (Set.size (Set.fromList (Map.elems (componentIds graph)))) ++ " components, " ++
    show (sum (map Set.size (Map.elems (methodMatches index)))) ++ " matches, " ++
    show (Set.size (cellMerges index)) ++ " merged cell groups, " ++
    show (Set.size (restatements index)) ++ " method groups"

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

  -- Unapply and SumAlt share a component. Either one losing its canonical
  -- construction makes the entire match invalid, in either order.
  let split = operationTerm (Operation (Side Dual T.Product) (Side Dual T.Product))
      tagged = operationTerm (Operation (Side Id T.Sum) (Side Id T.Sum))
      coSplit = operationTerm (Operation (Side Id T.Sum) (Side Dual T.Product))
      coTagged = operationTerm (Operation (Side Dual T.Product) (Side Id T.Sum))
      trivial = [unitTerm (Operation (Side o t) target) | o <- universe, t <- universe,
                 target <- [Side Dual T.Product,Side Id T.Sum]]
      merges = Set.fromList (map Set.fromList [[split,tagged],[coSplit,coTagged],trivial])
  unless (cellMerges index == merges &&
          expected split `Set.member` restatements index && expected split == expected tagged) $
    fail "unexpected cell merges or Unapply/SumAlt restatements"
  forM_ [Set.singleton split, Set.singleton tagged, Set.empty] $ \canonical ->
    rejects "noncanonical match in a shared component" (checkMatches index canonical)
  checkMatches (indexSignatures [] [split,tagged]) Set.empty

  -- Pistone & Tranchini, extended §5.2. Eliminating x or y first gives
  -- two disjoint reducts. Either a cell or a method at the fork must
  -- connect the other signatures through both branches.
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
      shared = indexSignatures [(fork,m1)] [l,r]
      bridged = indexSignatures [(l,m1),(r,m2)] [fork,l,r]
      reordered = indexSignatures [(r,m2),(l,m1),(r,m2)] [r,l,fork,l]
      separate = indexSignatures [(l,m1),(r,m2)] [l,r]
      methodsOnly = indexSignatures [(l,m1),(l,m2)] []
      together = Set.singleton (Set.fromList [l,r,fork])
      bothMethods = Set.fromList [m1,m2]
  unless (not (connected (signatureGraph separate) l r) &&
          Set.null (cellMerges separate) && Set.null (restatements separate) &&
          connected (signatureGraph shared) l r &&
          all (== Set.singleton m1) (Map.elems (methodMatches shared)) &&
          cellMerges shared == Set.singleton (Set.fromList [l,r]) &&
          cellMerges bridged == together && cellMerges reordered == together &&
          restatements reordered == restatements bridged &&
          restatements methodsOnly == restatements bridged &&
          methodMatches reordered == methodMatches bridged &&
          graphEdges (signatureGraph reordered) == graphEdges (signatureGraph bridged) &&
          componentIds (signatureGraph reordered) == componentIds (signatureGraph bridged) &&
          restatements bridged == Set.singleton bothMethods &&
          methodMatches bridged == Map.fromList [(t,bothMethods) | t <- [fork,l,r]]) $
    fail "expected both branches to be connected exactly when the fork is present"
  checkMatches (indexSignatures [(fork,m1)] [fork]) Set.empty
  checkMatches shared (Set.fromList [l,r])
  rejects "different forms of one method" (checkMatches shared (Set.singleton l))

  -- Require the explicit absorption hit. Track the Fiore examples
  -- against direct comparison as their coverage changes.
  let void = T.unit T.Sum
      neg t = T.fun t void
      both = T.tensor T.Product
      direct = both (neg x) (T.fun x y)
      fiore = [(neg (neg (neg x)),m1),(both x (neg x),m2)]
      byVoid = methodMatches (indexSignatures fiore [neg x,void,x])
  unless (methodMatches (indexSignatures [(direct,m1)] [neg x]) Map.! neg x == Set.singleton m1) $
    fail "index missed an explicit absorption"
  forM_ [neg x,void,x] $ \t ->
    unless (byVoid Map.! t == Set.fromList [m | (s,m) <- fiore, matches s t]) $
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
  -- Two derived cells can share a component. Only the exact term of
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

-- A merged group with no methods imposes no canonical-provider check.
-- Otherwise every matched cell in the group must be canonical.
checkMatches :: SignatureIndex Method -> Set.Set T.Term -> Q ()
checkMatches index canonical =
  forM_ (Set.toList (cellMerges index)) $ \group -> do
    let missing = group Set.\\ canonical
        methods = methodMatches index Map.! Set.findMin group
    unless (Set.null methods || Set.null missing) $
      fail ("methods " ++ show methods ++ " match multiple cells including " ++
            show (map T.renderTerm (Set.toList missing)) ++ " without a canonical provider")

exact :: T.Term -> Set.Set Method -> Set.Set Method -> Q ()
exact t expected actual =
  unless (expected == actual) $ fail $
    Text.unpack (T.renderTerm t) ++ " missing " ++ show (Set.toList (expected Set.\\ actual))
    ++ ", unexpected " ++ show (Set.toList (actual Set.\\ expected))

data Witness = Declared Name | Derived Name

-- Establish the witness's identity, owner and type independently of the
-- two checks that apply only to local derivations.
resolveIn :: ReductionGraph -> Provision -> Q Witness
resolveIn graph (Provision cls expected (WitnessName label)) = do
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
          connected graph actual expected) $
    reject ("expected " ++ Text.unpack (T.renderTerm expected) ++ ", got " ++ pprint ty)
  pure source
