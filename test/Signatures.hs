{-# LANGUAGE GADTs, OverloadedStrings, TemplateHaskell #-}
-- Signature fixtures use the shared compiled index. Avoid inlining each expected type.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}

module Signatures (checkSignatures) where

import Control.Monad (forM_, mzero, mplus)
import Control.Applicative (empty, (<|>))
import qualified Language.Haskell.TH as TH
import Data.Either (isLeft)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import qualified Data.Text as Text
import qualified Functorium as C
import Functorium.Constructors (known, origin, directionalWitnesses, byGHC)
import Functorium.ClassEntry (Note (..), classEntry, classEntryWith, attachDescriptions, resolveIdentifier, resolveLaw, Reference (..), method, fnId, (.:.))
import Functorium.Law (LawF (Law), Conclusion (..), Term (..), Premise (..))
import Data.List.NonEmpty (NonEmpty (..))
import qualified Functorium.Declarations as D
import qualified Functorium.Contexts as Contexts
import qualified Functorium.InstanceAudit as Audit
import Functorium.Universe (localIds)
import Functorium.Evidence (derivedOwner, indexSignatures)
import qualified Functorium.Normal as N
import qualified Functorium.Shapes as Shapes
import Functorium.Ty
import Functorium.Variance (Polarity (..))
import Laws (check, checkCase)
import Timing (timed)

name :: Char -> Name
name = singletonName

v :: Char -> Ty
v c = App (Var (name c)) []

binders :: String -> [Binder]
binders = map (flip Binder Type . name)

allOf :: String -> Ty -> Ty
allOf = quantifyTy Universal . binders

checkGrammar :: IO ()
checkGrammar = do
  let u = allOf "a" (v 'a')
      good = tensor Sum (tensor Product u u) (allOf "b" (fun (v 'b') (v 'b')))
      bad = fun u (v 'b')
      wrong i = N.OutsideGrammar i bad N.ArrowInput
      rejected e = either (== e) (const False)
      seed t b = check (show (renderTy t,b)) (N.checkSeed t == Left (N.OutsideGrammar 1 t b))
  check "products and sums of universal signatures" $
    N.checkSeed good == Right (N.factorise good)
  seed bad N.ArrowInput
  seed (fun (v 'b') u) N.ArrowResult
  seed (App (Var (name 'f')) [u]) N.Application
  seed (quantifyTy Existential (binders "b") u) N.Witness
  forM_ [Least,Greatest] $ \fp -> seed (Fix fp (name 'b') u) (N.Recursion fp)
  seed (Quant Universal (binders "b") [Equal (v 'b') u] (v 'b')) N.ConstraintOperand
  -- Vacuity and terminal results would both hide this higher-rank input.
  let erased = fun (allOf "a" (unit Product)) (unit Product)
  check "validate before factorisation" (N.factorise erased == N.factorise (unit Product))
  seed erased N.ArrowInput
  check "every source root is checked even on an immediate match" $
    rejected (wrong 1) (N.normalise bad) && rejected (wrong 1) (N.reductions bad) &&
    rejected (wrong 1) (N.matches bad bad) && rejected (wrong 2) (N.matches good bad) &&
    rejected (wrong 2) (N.reductionGraph [good,bad]) &&
    rejected (wrong 1) (indexSignatures [(bad,())] [good]) &&
    rejected (wrong 2) (indexSignatures [(good,())] [bad])
  let form = N.factorise bad
      problem = N.OutsideForm form N.ArrowInput
  check "form entry points reject higher-rank inputs before computing progress" $
    rejected problem (N.measure form) && rejected problem (N.oneStep form)
  let delayed = fun (v 'b') (tensor Product u (tensor Sum (v 'c') (v 'd')))
  check "deferred arrows retain the same boundary" $
    N.checkForm (N.factorise delayed) == Left (N.OutsideForm (N.factorise delayed) N.ArrowResult)

checkConstraints :: IO ()
checkConstraints = do
  let a = v 'a'
      b = v 'b'
      c = LocalClass (name 'C')
      cls args = Class c (map v args)
      qualified xs = Quant Universal (binders xs)
      t = qualified "ab" [cls "ab",Equal a b] (fun a b)
      other = qualified "yx" [Equal (v 'x') (v 'y'),cls "xy"] (fun (v 'x') (v 'y'))
      guardWith p = qualified "ab" [p] (fun a b)
      distinct x y = N.matches x y == Right False
  check "qualified rendering and scope" $
    renderTy t == "forall a b. (C a b, a ~ b) => a -> b" &&
    kindOf [] t == Right Type &&
    splitUniversal t == (binders "ab",qualified "" [cls "ab",Equal a b] (fun a b))
  check "contexts follow alpha conversion, exchange and predicate order" $
    N.factorise t == N.factorise other && N.matches t other == Right True
  check "preserve argument order, predicate identity and nominal type arguments" $
    distinct (guardWith (cls "ab")) (guardWith (cls "ba")) &&
    distinct (guardWith (cls "ab")) (guardWith (Class (LocalClass (name 'D')) [a,b])) &&
    distinct (guardWith (Equal (tensor Product a b) a)) (guardWith (Equal (tensor Product b a) a)) &&
    distinct (guardWith (Equal a b)) (guardWith (Equal b a)) &&
    distinct (guardWith (Equal a a)) (allOf "ab" (fun a b))
  let guarded = qualified "a" [cls "a"] (fun a a)
      witness = Quant Existential (binders "a") [cls "a"] a
  check "guards block elimination, binder splitting and unqualified matching" $
    distinct guarded (allOf "a" (fun a a)) &&
    distinct (qualified "a" [cls "a"] (tensor Product a a))
             (tensor Product (qualified "a" [cls "a"] a) (qualified "a" [cls "a"] a)) &&
    N.churchEncode (N.factorise witness) == N.factorise witness &&
    N.normalise guarded == Right (Set.singleton (N.factorise guarded))
  check "a predicate alone can keep a binder live" $
    distinct (qualified "a" [cls "a"] (unit Product)) (unit Product) &&
    N.factorise (allOf "a" guarded) == N.factorise guarded &&
    N.factorise (qualified "ab" [cls "a"] (fun a a)) == N.factorise guarded &&
    N.factorise (uncurry (quantifyTy Universal) (splitUniversal t)) == N.factorise t &&
    distinct (qualified "" [cls "a"] b) b
  -- Extract an open context. Only its predicates mention the outer slot.
  let inside x = Quant Existential (binders "b") [cls [x,'b'], Equal (v x) b] b
      closed = allOf "a" (inside 'a')
  case N.factorise closed of
    N.Normal [N.Power _ (N.AQuant Universal _ [] body)] -> do
      check "predicate occurrences survive weakening and strengthening" $
        N.strengthenAt N.FZ body == Nothing &&
        N.strengthenAt N.FZ (N.weaken body) == Just body
      check "substitution carries compound types through both predicates" $
        N.substitute N.FZ (N.factorise (v 'z')) body == Just (N.factorise (inside 'z')) &&
        let compound = App (Var (name 'g')) [v 'z']
            expected = Quant Existential (binders "b") [Class c [compound,b],Equal compound b] b
        in N.substitute N.FZ (N.factorise compound) body == Just (N.factorise expected)
    _ -> fail "lost the outer binding in a qualified type"
  check "a reduction under a guard retains its assumptions" $
    N.matches (qualified "a" [cls "a"] (allOf "b" (fun (fun a b) b)))
              (qualified "a" [cls "a"] a) == Right True
  let under body = qualified "a" [cls "a"] body
      mapped = fun (fun a b) b
      vacant = Quant Universal [Binder (name 'f') (Arrow Covariant Type Type)] [cls "a"] a
  check "only mentioned binders guard a qualified group" $
    all (\xs -> N.matches (qualified xs [cls "a"] mapped) (under a) == Right True) ["ab","ba"] &&
    N.factorise vacant == N.factorise (qualified "" [cls "a"] a) &&
    distinct (qualified "ab" [Equal a b] mapped) (under a)
  let mentions x = Quant Existential (binders "b") [cls [x,'b']] b
      constrained = allOf "a" (fun (fun (v 'z') a) (mentions 'a'))
  check "Yoneda cannot replace a variable in a predicate" $
    N.normalise constrained == Right (Set.singleton (N.factorise constrained))

checkLists :: IO ()
checkLists = do
  let a = v 'a'
      b = v 'b'
      ta = App (Var (name 't')) [a]
      close xs = quantifyTy Universal (Binder (name 't') (Arrow Invariant Type Type) : binders xs)
      layer x = tensor Sum (unit Product) (tensor Product a x)
      list fp = Fix fp (name 'r') (layer (v 'r'))
      foldType = close "ab" (fun (fun a (fun b b)) (fun b (fun ta b)))
      unfoldType = close "ab" (fun (fun b (layer b)) (fun b ta))
      toList fp = close "a" (fun ta (list fp))
      fromList fp = close "a" (fun (list fp) ta)
      example label polarity source target other = timed label $ do
        edges <- either (fail . show) pure (N.oneStep (N.factorise source))
        checkCase label $
          kindOf [] source == Right Type && kindOf [] target == Right Type &&
          Set.member (N.Yoneda polarity,N.factorise target) edges &&
          N.matches source target == Right True && N.matches source other == Right False
  example "foldr to finite list" Positive foldType (toList Least) (toList Greatest)
  example "unfoldr from possibly infinite list" Negative unfoldType (fromList Greatest) (fromList Least)

checkComparison :: IO ()
checkComparison = do
  let a = v 'a'
      b = v 'b'
      q = allOf "x"
      x = v 'x'
      f t = fun t b
      pair = tensor Product
      plus = tensor Sum
      nested = plus a (plus a b)
      cases = [fun nested b, pair (f a) (pair (f a) (f b)), pair (f b) (pair (f b) (f a)),
               a,b,unit Product,unit Sum,q x,q (fun (fun a x) x),
               f (plus a b),pair (f a) (f b),pair a (plus a b),plus (pair a a) (pair a b),
               q (pair x (plus x b)),fun a (pair b (plus a b)),fun (unit Sum) a,
               Fix Least (name 'x') (plus b x),Quant Universal (binders "x") [Equal x a] x]
  forM_ cases $ \s -> forM_ cases $ \t -> do
    graph <- either (fail . show) pure (N.reductionGraph [s,t])
    checkCase ("two-root comparison " ++ show (s,t)) (N.matches s t == Right (N.connected graph s t))

checkDeclarations :: C.Catalogue -> IO ()
checkDeclarations catalogue = do
  let isRightType = (== Right Type) . inferKindWith (Just D.classKinds) []
      c = LocalClass (name 'C')
      x = name 'x'
      f = name 'f'
      apply t = App (Var f) [t]
      cls t = Class c [t]
      binder = Binder f (Arrow Invariant Type Type)
      test pred' = Quant Universal [binder, Binder x Type] [pred'] (v 'x')
      infer = inferKindWith (Just (Map.singleton c [Type])) []
  check "each article retains the GHC occurrence and inferred kind scope" $
    any (not . null . D.inferredKinds) D.declarations &&
    and [C.occurrence entry == Text.pack (TH.nameBase (D.classNameGHC d)) &&
         C.inferredBinders entry == [nameText n | Binder n _ <- D.inferredKinds d]
        | d <- D.declarations, let entry = C.concepts catalogue Map.! C.Class (D.classId d)]
  check "quantified and applied constraints stop ancestor traversal" $
    null (D.ancestors C.Bifunctor) && C.Functor `notElem` D.ancestors C.Bitraversable &&
    not (D.plainParent (D.Super [] C.Functor [apply (v 'x')])) &&
    not (D.plainParent (D.Super [Binder (name 'a') Type] C.Functor [v 'p']))
  check "class arguments check their full kinds, arity and scope" $
    infer (test (cls (apply (v 'x')))) == Right Type &&
    infer (test (Class c [])) == Left (KClass,ClassArity c 1 0) &&
    infer (test (cls (v 'f'))) == Left (KClass,KindMismatch (v 'f') Type (Arrow Invariant Type Type)) &&
    infer (test (cls (apply (v 'a')))) == Left (KTVar,UnboundName (name 'a')) &&
    infer (test (Class (LocalClass x) [])) == Left (KClass,UnknownClass (LocalClass x)) &&
    isRightType (test (Class (D.className eq) [apply (v 'x')]))
  check "partially applied class arguments preserve nominal equality" $
    let left = test (cls (tensor Product (v 'x') (unit Product)))
        right = test (cls (v 'x'))
    in N.matches left right == Right False &&
       renderTy (test (cls (apply (v 'x')))) == "forall f x. C (f x) => x"
  check "a nested universal inside a class argument is rejected" $
    let bad = test (cls (apply (allOf "a" (v 'a'))))
    in N.checkSeed bad == Left (N.OutsideGrammar 1 bad N.ConstraintOperand) &&
       N.checkForm (N.factorise bad) == Left (N.OutsideForm (N.factorise bad) N.ConstraintOperand)
  where eq = maybe (error "unread Eq") id (lookup ''Eq D.externalClasses)

checkConstructors :: IO ()
checkConstructors = do
  check "public constructor occurrences come from GHC, independent of the display label" $
    let rows = [(c,n,occ) | (n,c) <- Map.toList byGHC, Just (_,_,occ) <- [Map.lookup c D.publicConstructors]]
    in any (\(c,_,occ) -> constructorName c /= occ) rows &&
       all (\(_,n,occ) -> Text.pack (TH.nameBase n) == occ) rows
  let get label = maybe (error ("missing constructor " ++ show label)) id (known label)
      unary variance = Arrow variance Type Type
      binary l r = Arrow l Type (unary r)
      kind = constructorKind . get
      con label = App (Con (get label))
      family = con "Rep" . (:[])
      x = v 'x'
      t = tensor Product x (unit Product)
      app label arg = con label [arg]
      reduce label polarity =
        let hom = case polarity of Positive -> fun (v 'a') x; Negative -> fun x (v 'a')
        in N.matches (allOf "x" (fun hom (app label x))) (app label (v 'a')) == Right True
  check "field paths give positive, negative and mixed actions" $
    kind "Maybe" == unary Covariant && kind "[]" == unary Covariant &&
    kind "These" == binary Covariant Covariant && kind "NonEmpty" == unary Covariant &&
    kind "Predicate" == unary Contravariant && kind "Endo" == unary Invariant &&
    kind "Either" == formerKind (Tensor Sum)
  check "GHC roles distinguish unused arguments from nominal families" $
    kind "Proxy" == unary Phantom && kind "Const" == binary Covariant Phantom &&
    constructorRoles (get "Const") == [Representational,PhantomRole] &&
    all ((== [Nominal]) . constructorRoles . get) ["Key","Rep","Contra.Rep"] &&
    N.factorise (family x) /= N.factorise (app "Contra.Rep" x)
  check "only an admitted action enables Yoneda" $
    reduce "NonEmpty" Positive && not (reduce "NonEmpty" Negative) &&
    reduce "Predicate" Negative && not (reduce "Predicate" Positive) &&
    not (reduce "Endo" Positive || reduce "Endo" Negative) &&
    reduce "Proxy" Positive && reduce "Proxy" Negative &&
    kind "IO" == unary Covariant && reduce "IO" Positive && not (reduce "IO" Negative)
  -- A higher-kinded family argument with nominal role must keep its
  -- syntax through initial construction, rebuilding and local steps.
  let held u = family (App (Former (Tensor Product)) [u])
      split = fun (tensor Sum x (v 'b')) (v 'a')
      cases = tensor Product (fun x (v 'a')) (fun (v 'b') (v 'a'))
  check "nominal positions block transport even during rebuilding" $
    N.matches (held t) (held x) == Right False &&
    N.matches (held split) (held cases) == Right False &&
    N.oneStep (N.factorise (held split)) == Right Set.empty &&
    N.rename id (N.factorise (held t)) == N.factorise (held t) &&
    N.matches (app "Endo" t) (app "Endo" x) == Right True &&
    N.matches (app "Endo" split) (app "Endo" cases) == Right True

checkInstances :: C.Catalogue -> IO ()
checkInstances catalogue = do
  let rows = D.instanceDecls . D.declaration
      exported c = C.instances . C.documentation $ C.concepts catalogue Map.! C.Class c
      asConstructor (App (Con c) xs) = Just (constructorName c,xs)
      asConstructor _ = Nothing
      headIs label i = case D.instanceArguments i of
        [t] | Just (n,_) <- asConstructor t -> n == label
        _ -> False
      mentions label = any (headIs label) . rows
      ctor n = maybe (error "missing constructor") id (known n)
      kleisli x = App (Con (ctor "Kleisli")) [v x]
      notes = [Note [kleisli 'y'] "Maybe",Note [kleisli 'x'] "List"]
  let article c = C.documentation (C.concepts catalogue Map.! C.Class c)
      regenerate c = C.definition . C.documentation . snd $
        classEntry c [] (const (article c) { C.definition = "  type Forged f\n  mzero = forged" })
  check "defaults follow the quoted method and function, independently of documentation prose" $
    let bare = regenerate C.MonadPlus
        full = C.definition (article C.MonadPlus)
        altered = C.definition . C.documentation . snd $
          classEntryWith [] [('mzero,TH.VarE 'mempty)] C.MonadPlus [] (const (article C.MonadPlus))
        defaultsOf text = [ (Text.filter (`notElem` ("()"::String)) lhs, Text.filter (`notElem` ("()"::String)) rhs)
                          | line <- Text.lines text, [lhs,"=",rhs] <- [Text.words line] ]
        relation pairs = [(Text.pack (TH.nameBase l),Text.pack (TH.nameBase r)) | (l,r) <- pairs]
    in null (defaultsOf bare) && not ("Forged" `Text.isInfixOf` bare) &&
       defaultsOf full == relation [('mzero,'empty),('mplus,'(<|>))] &&
       defaultsOf altered == relation [('mzero,'mempty)]
  check "only the local rendering option shortens a qualified associated type" $
    let family = C.ContraRepresentable
        long = regenerate family
        short = C.definition (article family)
    in long /= short && all (Text.isInfixOf "type Rep f") [long,short,regenerate C.Representable]
  let pairRows c = [i | i <- rows c,D.headKey i == Just ["(,) a"]]
      req c x = D.Requires [] [] (Class (D.className c) [v x])
      sample args cs = D.InstanceDecl cs C.Apply [App (Former (Tensor Product)) (map v args)]
      gap = Contexts.missing
  check "the actual pair contexts align m with a and entail in only one direction" $
    case (pairRows C.Apply,pairRows C.Applicative) of
      ([p],[q]) -> gap p q == Just ["Monoid a"] && gap q p == Just []
      _ -> False
  check "align the entire head, preserve argument positions and follow transitive parents" $
    let m = sample "xy" [req C.Monad 'x',D.Assumes (v 'y')]
        local = D.Requires [Binder (name 't') Type] [] (Class (D.className C.Monoid) [v 't'])
    in gap m (sample "ba" [req C.Functor 'b',D.Assumes (v 'a')]) == Just [] &&
       gap m (sample "ba" [req C.Functor 'a']) == Just ["Functor b"] &&
       gap m (sample "ba" [D.Assumes (v 'b')]) == Just ["a"] &&
       gap m (sample "aa" []) == Nothing &&
       gap m (sample "ab" [local]) == Nothing &&
       gap (sample "ab" [local]) m == Nothing &&
       gap (sample "ab" [req C.Functor 'c']) m == Nothing
  check "a separating semigroup needs associativity, distinct values and no unit" $
    Contexts.separates [False,True] const &&
    not (Contexts.separates [False,True] (||)) &&
    not (Contexts.separates [False,True] (\x y -> not (x || y))) &&
    not (Contexts.separates [False] const)
  check "keep every occurrence and distinguish two reasons for not comparing" $
    let other = (sample "x" []) { D.instanceClass = C.Functor }
        quant = D.Requires [Binder (name 't') Type] [] (Class (D.className C.Monoid) [v 't'])
        cases = [other, sample "y" [req C.Semigroup 'y'],sample "z" [req C.Monoid 'z'],
                 sample "x" [quant],sample "x" [req C.Semigroup 'y']]
        result es = [(j,r) | Contexts.Gap _ (C.Functor,0) (C.Apply,j) r _ <- Contexts.compareRows [] es cases]
    in null (result []) && result [(C.Apply,C.Functor)] ==
       [(0,Right ["Semigroup a"]),(1,Right ["Monoid a"]),(2,Left "quantified constraint"),
        (3,Left "variable outside the head")]
  check "instance declarations stay under their owner" $
    and [all ((== c) . D.instanceClass) (rows c) | c <- localIds]
  check "a missing exclusion, changed reason or promoted private head invalidates the build" $
    let audit = Audit.exclusions
        public c = Just [key | C.DeclaredInstance key _ _ <- exported c]
        checkRows = Audit.checkInventory
    in case Map.toList audit of
         (owner,((args,_):rest)):_ ->
           let remove = Map.insert owner rest audit
               wrong = Map.insert owner ((args,["other constructor"]):rest) audit
               promote c = if c == owner then (args:) <$> public c else public c
           in isLeft (checkRows remove public) && isLeft (checkRows wrong public) &&
              isLeft (checkRows remove promote) && isLeft (checkRows audit promote)
         _ -> False
  check "private heads remain in GHC evidence but cannot receive a catalogue note" $
    let hidden = [i | i <- rows C.Monoid, D.headKey i == Nothing]
    in not (null hidden) && all (\i -> isLeft (attachDescriptions (D.declaration C.Monoid)
           [Note (D.instanceArguments i) "private"])) hidden
  check "conditional instances retain the variable shared by the context and head" $
    case filter (headIs "Kleisli") (rows C.Arrow) of
      [D.InstanceDecl [D.Requires [] [] (Class cls [m])] _ [App _ [t]]] -> cls == D.className C.Monad && m == t
      _ -> False
  check "instances from exposed modules outside the class selection" $
    mentions "ListF" C.Functor && mentions "ListF" C.Alt &&
    mentions "Data.Profunctor.Yoneda.Yoneda" C.Functor
  check "dependency closure includes free and variable prerequisites in constraints" $
    mentions "Control.Applicative.Free.Fast.Ap" C.Applicative &&
    or [x == y | i <- rows C.Monoid, headIs "Dict" i,
                 [D.Assumes (App (Var x) [])] <- [D.instanceContext i],
                 [App _ [App (Var y) []]] <- [D.instanceArguments i]]
  check "a quantified prerequisite retains its local variable" $
    case filter (headIs "PostT") (rows C.Invariant) of
      [i] -> or [cls == D.className C.Contravariant && x == y
                | D.Requires [Binder x _] [] (Class cls [App _ [App _ [App (Var y) [],_]]]) <- D.instanceContext i]
      _ -> False
  check "a multi-parameter head includes its concrete index" $
    any (\i -> map renderTy (D.instanceArguments i) == ["Int","[]"]) (rows C.FunctorWithIndex)
  check "a missing instance is diagnosed with the class and arguments" $
    attachDescriptions (D.declaration C.Functor) [Note [App (Con (Constructor "UnknownHead" Type [])) []] "stray"] ==
      Left "no instance for Functor UnknownHead"
  check "a constructor with the same spelling but a different identity cannot take a note" $
    let impostor = App (Con (Constructor "Kleisli" Type [])) [v 'a']
    in renderTy impostor == renderTy (kleisli 'a') &&
       isLeft (attachDescriptions (D.declaration C.Arrow) [Note [impostor] "wrong"])
  check "several examples annotate a single general instance" $
    case attachDescriptions (D.declaration C.Arrow) notes of
      Right result -> length result == length (exported C.Arrow) &&
        filter (/= "") (map C.instanceDescription result) == ["Maybe List"]
      _ -> False
  check "semialign without Unalign [] rejects the obsolete list description" $
    mentions "[]" C.Unalign ||
    attachDescriptions (D.declaration C.Unalign) [Note [App (Con (ctor "[]")) []] "stray"] == Left "no instance for Unalign []"
  check "the read instance environment supplies abstract actions only" $
    mentions "IntMap" C.Functor && origin (ctor "IntMap") == Just D.Abstract &&
    origin (ctor "Maybe") == Just D.Fields && null (directionalWitnesses (ctor "Maybe")) &&
    case directionalWitnesses (ctor "IO") of
      [(Positive,i)] -> i `elem` rows C.Functor && headIs "IO" i && null (D.instanceContext i)
      _ -> False

checkShapes :: IO ()
checkShapes = do
  let unary c = Binder (name c) (Arrow Covariant Type Type)
      at c x = App (Var (name c)) [x]
      t = at 't'
      g = at 'g'
      a = v 'a'
      element = Binder (name 'a') Type
      law cs = Quant Universal [unary 't', unary 'g', element] cs
      premise c = Class (D.className C.Applicative) [v c]
      extra = Class (D.className C.Monoid) [a]
      exchange = fun (t (g a)) (g (t a))
      reverseLaw = fun (g (t a)) (t (g a))
      fixed x = quantifyTy Universal [unary 't',element] (fun (t a) x)
      e = App (Con (Constructor "e" Type [])) []
      cases =
        [ (law [premise 'g'] exchange, [(Shapes.sliceId Shapes.Distributive,"lax")])
        , (law [premise 'g'] reverseLaw, [(Shapes.sliceId Shapes.Distributive,"oplax")])
        , (Quant Universal [element,unary 'g',unary 't'] [extra,premise 'g'] exchange, [(Shapes.sliceId Shapes.Distributive,"lax")])
        , (Quant Universal [unary 'g',element,unary 't'] [premise 'g',premise 't'] reverseLaw, [(Shapes.sliceId Shapes.Distributive,"oplax")])
        , (law [] exchange, []), (law [premise 't'] exchange, [])
        , (law [extra] exchange, []), (law [premise 'g'] (fun (t (g a)) (t (g a))), [])
        , (fixed e, [(Shapes.sliceId Shapes.Fixed,"oplax")]), (fixed (fun e a), [(Shapes.sliceId Shapes.Fixed,"oplax")])
        , (Quant Universal [element,unary 't'] [extra] (fun e (fun (t a) a)), [(Shapes.sliceId Shapes.Fixed,"oplax")])
        , (Quant Universal [unary 't',element] [] (fun (tensor Product e (t a)) a), [(Shapes.sliceId Shapes.Fixed,"oplax")])
        , (Quant Universal [element,unary 't'] [extra] (fun (fun e a) (t a)), [(Shapes.sliceId Shapes.Fixed,"lax")])
        , (fixed a, []), (fixed (fun a a), []), (fixed (fun e e), []) ]
  check "every shape seed is closed and well kinded" $
    all (\(_,_,_,ty) -> kindOf [] ty == Right Type) Shapes.seeds
  graph <- either (fail . show) pure (N.reductionGraph (map fst cases))
  forM_ cases $ \(candidate,expected) -> do
    let rows = Shapes.classify graph [v 't'] candidate
    checkCase ("shape of " ++ show (renderTy candidate)) $
      [(s,d) | (s,d,_) <- rows] == expected &&
      all (\(_,_,form) -> contextOf form == contextOf candidate) rows
  where
    contextOf (Quant _ bs cs _) = (bs,cs)
    contextOf _ = ([],[])

checkSignatures :: C.Catalogue -> IO ()
checkSignatures catalogue = do
  let x = [ForAll ("x" :| [])]
      quoted = C.builtin
      equal a b = Conclusion a b []
  check "law methods respect scope, ambiguity and explicit external references" $
    let index = resolveIdentifier C.Functor
        resolves c ps n = resolveIdentifier c ps n == Right (C.MethodRef c n)
    in resolves C.Representable [C.Indexable] "index" &&
       index [C.Indexable,C.Indexable] "index" == Right (C.MethodRef C.Indexable "index") &&
       isLeft (index [C.Indexable,C.Representable] "index") &&
       all (resolves C.Category []) ["id","."] &&
       all (\n -> resolveIdentifier C.Arrow [C.Category] n == Right (C.MethodRef C.Category n)) ["id","."] &&
       all (isLeft . index []) ["id",".","<$>","index","foldMap"] &&
       resolveLaw C.Lookup [] (Law "external" x (Ref (Qualified C.Indexable "index") `equal` "x")) ==
         Right (Law "external" x (Ref (C.MethodRef C.Indexable "index") `equal` "x"))
  let reading = fmap (\l -> (C.equation l,C.identifiers l)) . resolveLaw C.Arrow []
  check "arr embeds function identity into the category" $
    reading (Law "Identity" [] (method "arr" :@ fnId `equal` method "id")) ==
      Right ("arr id ≡ id",[C.MethodRef C.Arrow "arr",quoted C.QId,C.MethodRef C.Category "id"])
  check "names in labels and variables contribute no references" $
    reading (Law "id . index <$> fmap <.> arr -- id" [ForAll ("id" :| ["arr"])] ("id" `equal` "arr")) == Right ("id ≡ arr",[])
  check "a formula cannot be smuggled in as a name" $
    all (isLeft . reading . Law "bad" x . (`equal` "x"))
      ["id . index", Ref (Method "arr id"), Variable "", method "arr id"]
  check "reference order comes from occurrences, including builtins after methods" $
    reading (Law "reverse" [] (method "id" `equal` (method "arr" :@ fnId))) ==
      Right ("id ≡ arr id",[C.MethodRef C.Category "id",C.MethodRef C.Arrow "arr",quoted C.QId])
  forM_ [C.QId,C.QDot,C.QMap] $ \n ->
    check "explicit function namespace" $
      resolveLaw C.Functor [] (Law "builtin" x (Ref (Function n) `equal` "x")) ==
        Right (Law "builtin" x (Ref (quoted n) `equal` "x"))
  forM_ [Method "absent",Qualified C.Functor "id",Method "fmap",LocalName "both",Presented "unit"] $ \ref ->
    check "invalid law reference rejected at its use" $
      isLeft (reading (Law "bad" x (method "arr" :@ Ref ref `equal` "x")))
  check "an inverse requires two resolved references" $
    fmap C.inversePair (resolveLaw C.Representable [] (Law "variable" [ForAll ("index" :| [])] (("index" .:. method "tabulate") `equal` fnId))) ==
      Right Nothing
  let ty = quantifyTy Universal (Binder (name 'u') (Arrow Covariant Type Type) : binders "ab")
               (App (Var (name 'u')) [tensor Product (v 'a') (v 'b')])
  check "derived owner uses the catalogue binder, independent of both source spellings" $
    derivedOwner C.Representable "zip'Representable" ty == "u"
  timed "reified declarations" (checkDeclarations catalogue)
  timed "instances and annotations" (checkInstances catalogue)
  timed "constructor evidence" checkConstructors
  timed "slice shapes" checkShapes
  timed "search grammar" checkGrammar
  timed "qualified signatures" checkConstraints
  timed "list carriers" checkLists
  timed "pair comparison against components" checkComparison
