{-# LANGUAGE TemplateHaskell #-}
-- These checks run in the splice. Avoid specialising every fixture in the TH driver.
{-# OPTIONS_GHC -O0 #-}

module Check (checkProvisions) where

import Atlas (checkAtlas)
import ConstructorWitnesses (checkConstructors)
import Control.Monad (forM, forM_, unless, when)
import Data.List (isInfixOf, nub)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import Derivation (DerivationCheck (..), checkDerivation)
import qualified Functorium as C
import qualified Functorium.Declarations as D
import Functorium.Universe (universe)
import Functorium.Shapes (seeds)
import Functorium.Evidence
import Functorium.Normal (ReductionGraph, connected, graphEdges, componentIds, graphMeasures, matches)
import Functorium.Operations (Operation (..), Orientation (..), Side (..), binaryOperations, operationTerm, unitTerm, polarity)
import qualified Functorium.Term as T
import Language.Haskell.TH
import Language.Haskell.TH.Syntax (getQ, putQ, lift)
import Timing (elapsed)
import Methods
import qualified Functorium.Normal as N
import Functorium.Normal (Rule (Yoneda))
import qualified Functorium.Variance as V

-- Run after the witness declaration group, so reify sees GHC's checked types.
newtype Samples = Samples [(String,Double)]

timedQ :: String -> Q a -> Q a
timedQ label check = do
  (result,ms) <- elapsed check
  Just (Samples times) <- getQ
  putQ (Samples ((label,ms):times))
  pure result

-- Keep compile-time timings visible even when Cabal reuses the binary.
checkProvisions :: Q Exp
checkProvisions = do
  putQ (Samples [])
  timedQ "constructor roles and instance evidence" checkConstructors
  let index = catalogueIndex
      entries = indexedMethods index
      cells = [(t,isCanonical (polarity op) t)
              | op <- binaryOperations, f <- [operationTerm,unitTerm], let t = f op]
      graph = signatureGraph index
      cost = (graphMeasures graph Map.!)
      resolve = resolveIn graph
      expected = (methodMatches index Map.!)
  timedQ "compiled graph covers every method and cell" $ do
    let roots = Set.fromList (map fst entries ++ map fst cells ++ [t | (_,_,_,t) <- seeds])
    unless (Map.keysSet (seedComponents index) == roots &&
            Map.keysSet (methodMatches index) == Set.fromList (map fst cells)) $
      fail "incomplete compiled signature index"
    forM_ roots $ \t -> do
      let form = N.factorise (searchRoot t)
      unless (Map.member form (graphEdges graph)) $ fail ("missing atlas seed " ++ show t)
      unless (seedComponents index Map.! t == Map.findIndex
              (componentIds graph Map.! form) (graphEdges graph)) $
        fail ("wrong component for atlas seed " ++ show t)
  timedQ "canonical providers" $ checkMatches index (Set.fromList [t | (t,True) <- cells])
  timedQ "grammar preserved at every vertex" $
    forM_ (Map.keys (graphEdges graph)) (either (fail . show) pure . N.checkForm)
  timedQ "edge progress" $ forM_ (Map.toList (graphEdges graph)) $ \(source,steps) ->
    forM_ steps $ \(rule,target) ->
      unless (cost target < cost source) $
        fail ("nondecreasing " ++ show rule ++ " at " ++ show source)
  timedQ "qualified method signatures" (checkQualified entries)
  timedQ "Foldable.foldr to Foldable.toList" (checkFold entries)
  -- Check the independent product construction even though fmap already
  -- supplies that component and the atlas emits no second provision.
  let allProvisions = provisions ++ strengthProvisions
  checked <- forM allProvisions $ \p@(Provision cls t (WitnessName label)) -> timedQ (Text.unpack label) $ do
    witness <- resolve p
    case witness of
      Declared name -> pure (cls,t,Just name)
      Derived name -> do
        issues <- checkDerivation allProvisions p name
        forM_ issues $ \(rule,reason) -> reportError $
          show rule ++ " failed for " ++ Text.unpack label ++ " (" ++ show cls ++ ") at "
          ++ Text.unpack (T.renderTerm t) ++ ": " ++ reason
        pure (cls,t,Nothing)
  timedQ "atlas against GHC" $
    checkAtlas [p | (p,(_,_,Nothing)) <- zip allProvisions checked]
  timedQ "unique provisions" (unique "provision" checked)
  let declared = [(t,(c,n)) | (c,t,Just n) <- checked]
      actual t = Set.fromList [m | (u,m) <- declared, u == t]
  timedQ "cell witnesses" $ forM_ cells $ \(t,_) ->
    timedQ ("cell " ++ Text.unpack (T.renderTerm t)) (exact t (expected t) (actual t))
  runIO $ putStrLn $
    "Indexed " ++ show (length entries) ++ " methods and " ++ show (length cells) ++
    " cells in " ++ show (Map.size (graphEdges graph)) ++ " forms, " ++
    show (Set.size (Set.fromList (Map.elems (componentIds graph)))) ++ " components, " ++
    show (sum (map Set.size (Map.elems (methodMatches index)))) ++ " matches, " ++
    show (Set.size (cellMerges index)) ++ " merged cell groups, " ++
    show (Set.size (restatements index)) ++ " method groups"

  timedQ "negative controls and graph projections" (checkControls index resolve expected actual)
  Just (Samples times) <- getQ
  lift (reverse times)

-- Inspect the predicates before testing the graph so a rejected witness
-- cannot mask a missing or mistranslated constraint.
checkQualified :: [(T.Term,Method)] -> Q ()
checkQualified entries = do
  forM_ [(C.Traversable,"traverse"),(C.Traversable1,"traverse1"),(C.Crosswalk,"crosswalk"),
         (C.Distributive,"collectM")] $ \(cls,method) ->
    case [t | (t,(c,n)) <- entries, c == cls, nameBase n == method] of
      [T.Quant _ bs [T.Class _ [T.App (T.Var local) []]] _]
        | T.Binder local (T.Arrow V.Covariant T.Type T.Type) `elem` bs -> pure ()
      _ -> fail ("missing local mapping action for " ++ method)
  owner <- className C.Foldable
  case [(t,n) | (t,(C.Foldable,n)) <- entries, nameBase n == "foldMap"] of
    [(projected,n)] -> do
      ClassOpI _ ty _ <- reify n
      full <- qualifiedSignature C.Foldable owner ty
      case full of
        T.Quant q bs [T.Class cls [f],p@(T.Class monoid [m])] body
          | cls == D.className C.Foldable
          , monoid == D.className C.Monoid
          , f /= m, T.kindOf [] full == Right T.Type
          , projected == T.Quant q bs [p] body -> pure ()
        _ -> fail ("expected Foldable t and Monoid m in " ++ show full)
    _ -> fail "missing or ambiguous Foldable.foldMap"
  Just name <- lookupValueName "zip'DifferentPositions"
  VarI _ ty _ <- reify name
  parent <- className C.Representable
  (t,_) <- signature C.Representable parent ty
  case t of
    T.Quant q bs [T.Equal (T.App (T.Con rep) [T.App (T.Var f) []]) (T.App (T.Con bool) [])] body
      | T.constructorName rep == Text.pack "Rep"
      , T.constructorName bool == Text.pack "Bool"
      , f `elem` [x | T.Binder x _ <- bs]
      , matches t (T.Quant q bs [] body) == Right False -> pure ()
    _ -> fail ("expected a distinct Rep f ~ Bool qualification in " ++ show t)

checkFold :: [(T.Term,Method)] -> Q ()
checkFold entries = do
  let method name = case [t | (t,(C.Foldable,n)) <- entries, nameBase n == name] of
        [t] -> pure t
        _ -> fail ("missing or ambiguous Foldable." ++ name)
  foldType <- method "foldr"
  listType <- method "toList"
  edges <- either (fail . show) pure (N.oneStep (N.factorise foldType))
  unless (Set.member (Yoneda V.Positive,N.factorise listType) edges) $
    fail ("Foldable.foldr failed to reach toList: " ++ show (T.renderTerm foldType,T.renderTerm listType))

-- The fixtures below all have valid search seeds.
indexOf :: [(T.Term,Method)] -> [T.Term] -> SignatureIndex Method
indexOf entries = either (error . show) id . indexSignatures entries

checkControls :: SignatureIndex Method -> (Provision -> Q Witness) -> (T.Term -> Set.Set Method)
              -> (T.Term -> Set.Set Method) -> Q ()
checkControls index resolve expected actual = do
  -- Each change isolates one mismatch while leaving a real witness in scope.
  let pair = operationTerm (Operation (Side Id T.Product) (Side Id T.Product))
      choice = operationTerm (Operation (Side Id T.Sum) (Side Id T.Product))
      zero = unitTerm (Operation (Side Id T.Sum) (Side Id T.Product))
      counit = unitTerm (Operation (Side Dual T.Sum) (Side Dual T.Sum))
      consumer = operationTerm (Operation (Side Dual T.Product) (Side Id T.Product))
      candidate cls t w = Provision cls t (WitnessName (Text.pack w))
      decide = operationTerm (Operation (Side Dual T.Sum) (Side Id T.Product))
      split = operationTerm (Operation (Side Dual T.Product) (Side Dual T.Product))
  -- Independent lower bounds. The index and its projection can agree
  -- even if both lose a method, including one of several from one class.
  let require label t witnesses = timedQ ("provider lower bound: " ++ label) $
        forM_ witnesses $ \(cls,w) ->
          unless (candidate cls t w `elem` provisions && cls `elem` providers t) $
            fail ("missing " ++ show cls ++ " witness " ++ w ++ " at " ++ label)
  require "pairing" pair
    [ (C.Apply,"Data.Functor.Apply.<.>"), (C.Apply,"Data.Functor.Apply.liftF2")
    , (C.Applicative,"Control.Applicative.<*>"), (C.Applicative,"Control.Applicative.liftA2")
    , (C.Zip,"Data.Zip.zip"), (C.Zip,"Data.Zip.zipWith")
    , (C.KeyZip,"Data.Key.zip"), (C.KeyZip,"Data.Key.zipWith"), (C.KeyZip,"Data.Key.zap")
    , (C.MonadZip,"Control.Monad.Zip.mzip"), (C.MonadZip,"Control.Monad.Zip.mzipWith")
    , (C.ComonadApply,"Control.Comonad.<@>"), (C.Representable,"zip'Representable") ]
  require "choice" choice
    [ (C.Alt,"Data.Functor.Alt.<!>"), (C.Alternative,"Control.Applicative.<|>")
    , (C.MonadPlus,"Control.Monad.mplus") ]
  require "zero" zero
    [ (C.Plus,"Data.Functor.Plus.zero"), (C.Alternative,"Control.Applicative.empty")
    , (C.MonadPlus,"Control.Monad.mzero"), (C.Align,"Data.Align.nil") ]
  require "split" split
    [ (C.Unzip,"Data.Zip.unzip"), (C.Unzip,"Data.Zip.unzipWith")
    , (C.MonadZip,"Control.Monad.Zip.munzip"), (C.Functor,"unzip'Functor") ]

  timedQ "choice restatements provide their operations" $
    forM_ [(choice, [C.Alt,C.Alternative]), (decide, [C.Decide,C.Decidable])] $ \(t,owners) -> do
      let methods = expected t
      unless (methods `Set.member` restatements index &&
              methods == actual t && all (\cls -> cls `elem` providers t) owners &&
              all (\cls -> Set.member cls (Set.map fst methods)) owners) $
        fail ("missing choice restatement at " ++ show t)

  forM_ [ candidate C.KeyZip pair "Data.Zip.zip"
        , candidate C.Zip choice "Data.Zip.zip"
        , candidate C.Applicative zero "Control.Applicative.pure"
        , candidate C.RepeatWithIndex zero "Data.Semialign.Indexed.irepeat"
        , candidate C.Comonad counit "Control.Comonad.extract"
        , candidate C.Representable choice "zip'Representable"
        , candidate C.Apply consumer "Data.Functor.Apply.<.>"
        , candidate C.Apply pair "missingWitness" ] $ \bad@(Provision cls t (WitnessName w)) ->
    rejects (unwords [show cls, Text.unpack w, Text.unpack (T.renderTerm t)]) (resolve bad)

  -- Unapply and SumAlt share a component. Either one losing its canonical
  -- construction makes the entire match invalid, in either order.
  let tagged = operationTerm (Operation (Side Id T.Sum) (Side Id T.Sum))
      coSplit = operationTerm (Operation (Side Id T.Sum) (Side Dual T.Product))
      coTagged = operationTerm (Operation (Side Dual T.Product) (Side Id T.Sum))
      trivial = [unitTerm (Operation (Side o t) target) | o <- universe, t <- universe,
                 target <- [Side Dual T.Product,Side Id T.Sum]]
      merges = Set.fromList (map Set.fromList [[split,tagged],[coSplit,coTagged],trivial])
  timedQ "expected cell merges" $ unless (cellMerges index == merges &&
          expected split `Set.member` restatements index && expected split == expected tagged) $
    fail "unexpected cell merges or Unapply/SumAlt restatements"
  forM_ [Set.singleton split, Set.singleton tagged, Set.empty] $ \canonical ->
    rejects "noncanonical match in a shared component" (checkMatches index canonical)
  checkMatches (indexOf [] [split,tagged]) Set.empty

  -- Pistone & Tranchini, extended §5.2. Eliminating x or y first gives
  -- two disjoint reducts. Either a cell or a method at the fork must
  -- connect the other signatures through both branches.
  let var c = T.App (T.Var (T.singletonName c)) []
      x = var 'x'
      y = var 'y'
      quantify ns = T.quantifyTerm T.Universal [T.Binder (T.singletonName n) T.Type | n <- ns]
      context t = T.fun (T.fun t (var 'w')) (var 'z')
      fork = quantify "xy" (T.fun (T.fun x (T.fun y x)) (context (T.fun y x)))
      l = quantify "y" (context (T.fun y (T.Fix T.Least (T.singletonName 'x') (T.tensor T.Product x y))))
      r = quantify "x" (context (T.fun (T.fun x x) x))
      m1 = (C.Apply,mkName "m1")
      m2 = (C.Apply,mkName "m2")
      shared = indexOf [(fork,m1)] [l,r]
      bridged = indexOf [(l,m1),(r,m2)] [fork,l,r]
      reordered = indexOf [(r,m2),(l,m1),(r,m2)] [r,l,fork,l]
      separate = indexOf [(l,m1),(r,m2)] [l,r]
      methodsOnly = indexOf [(l,m1),(l,m2)] []
      together = Set.singleton (Set.fromList [l,r,fork])
      bothMethods = Set.fromList [m1,m2]
  timedQ "components with and without a bridging root" $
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
  checkMatches (indexOf [(fork,m1)] [fork]) Set.empty
  checkMatches shared (Set.fromList [l,r])
  rejects "different forms of one method" (checkMatches shared (Set.singleton l))

  -- Require the explicit absorption hit. Track the Fiore examples
  -- against direct comparison as their coverage changes.
  let void = T.unit T.Sum
      neg t = T.fun t void
      both = T.tensor T.Product
      direct = both (neg x) (T.fun x y)
      fiore = [(neg (neg (neg x)),m1),(both x (neg x),m2)]
      byVoid = methodMatches (indexOf fiore [neg x,void,x])
  unless (methodMatches (indexOf [(direct,m1)] [neg x]) Map.! neg x == Set.singleton m1) $
    fail "index missed an explicit absorption"
  forM_ [neg x,void,x] $ \t ->
    unless (byVoid Map.! t == Set.fromList [m | (s,m) <- fiore, either (error . show) id (matches s t)]) $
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
  let expect checks pool p@(Provision _ _ (WitnessName label)) = timedQ (Text.unpack label ++ " " ++ show checks) $ do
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
  forM_ [("wrongParameter","fmap"), ("foreignEmpty","empty"), ("foreignMap","<$>"),
         ("foreignLift","liftR2")] $ \(label,operation) -> do
    let wrong = candidate C.MonadPlus zero label
    Derived foreignUse <- resolve wrong
    violations <- checkDerivation [wrong] wrong foreignUse
    let expectedReason = if label == "foreignLift" then "unapproved constraint" else "needs the witness parameter"
    case violations of
      [(NoChosenValues,reason)] | operation `isInfixOf` reason, expectedReason `isInfixOf` reason -> pure ()
      _ -> fail ("expected a rejected dictionary for " ++ label ++ ": " ++ show violations)
  let one = unitTerm (Operation (Side Id T.Product) (Side Id T.Product))
      own = candidate C.Distributive split "ownDistribute"
  expect [] [own] own
  forM_ [(C.Distributive,one,"foreignDistribute","Functor"),
         (C.Witherable,split,"foreignWither","Applicative")] $ \(cls,t,label,predicate) -> do
    let wrong = candidate cls t label
    Derived name <- resolve wrong
    issues <- checkDerivation [wrong] wrong name
    case issues of
      [(NoChosenValues,reason)] | predicate `isInfixOf` reason, "Maybe" `isInfixOf` reason -> pure ()
      _ -> fail ("expected a foreign " ++ predicate ++ " in " ++ label ++ ": " ++ show issues)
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
  issues <- timedQ "reindexed zip body" (checkDerivation [different] different reindexed)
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
  pure ()
  where
    rejects label action = timedQ ("reject " ++ label) $ do
      accepted <- recover (pure False) (action >> pure True)
      when accepted (fail ("accepted invalid evidence " ++ label))

unique :: Eq a => String -> [a] -> Q ()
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
  (actual,_) <- signature cls owner ty
  _ <- either (reject . show) pure (N.checkSeed actual)
  unless (T.kindOf [] actual == Right T.Type && T.kindOf [] expected == Right T.Type &&
          connected graph actual expected) $
    reject ("expected " ++ Text.unpack (T.renderTerm expected) ++ ", got " ++ pprint ty)
  pure source
