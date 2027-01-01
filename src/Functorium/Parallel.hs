{-# LANGUAGE DeriveGeneric, TemplateHaskell, OverloadedStrings, TypeApplications #-}
-- | Project the typed book onto value slots, independently of the coarser
-- operation components. A law instance is a question, never a trial.
module Functorium.Parallel (report, displaySignature, displayTerm, measurements, memberKey, pairing, links, slots,
  Report(..), Slot(..), Mixed(..), Agreement(..), Tests.Trial(..), Tests.TrialDomain(..)) where

import Functorium.Signature (signatureTerm)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Functorium.Variance as V
import Data.Foldable (toList)
import Data.List (nub,tails)
import qualified Data.List.NonEmpty as NE
import Data.Aeson (Value,object,ToJSON(..),FromJSON(..),genericToJSON,genericParseJSON,(.=))
import GHC.Generics (Generic)
import qualified Functorium.Research as R
import qualified Functorium.Slots as S
import qualified Functorium.SlotTrials as Tests
import Functorium.FillerTests (evaluateTrials)
import Language.Haskell.TH.Syntax (lift,runIO)
import Data.Aeson (eitherDecodeStrict',encode)
import qualified Data.ByteString.Lazy as BL
import qualified Functorium.ProposalEvidence as P
import qualified Functorium.Declarations as D
import qualified Functorium.Laws as Book
import Functorium.Law
import qualified Functorium.Ty as T
import Functorium.Ty (Ty(..),Head(..),Tensor(..),Quantifier(..),Binder(..),fun,tensor)
import Functorium.Evidence (Provision(..),WitnessName(..),derivedProvisions,derivedOwner,methodOwners)

-- Owner arguments can be quantified variables or rigid class parameters.
-- Restore both by identity before allocating local names in occurrence
-- order. Each nested quantifier shadows its own binders only.
displaySignature :: [Binder] -> [Text] -> Ty -> Text
displaySignature owners args = T.renderTy . displayTerm owners args

displayTerm :: [Binder] -> [Text] -> Ty -> Ty
displayTerm owners args = snd . T.splitUniversal . go True fixed
  where
    fixed = M.fromList (zip args [n | Binder n _ <- owners])
    fresh k used = choose ""
      where
        alphabet = if k == T.Type then ['a'..'z'] else ['g'..'z']
        choose suffix = case [n | ch <- alphabet, Just n <- [T.mkName (Text.cons ch suffix)], n `notElem` used] of
          n:_ -> n
          [] -> choose ("'" <> suffix)
    names (App h xs) = [n | Var n <- [h]] ++ concatMap names xs
    names (Quant _ bs cs t) = filter (`notElem` [n | Binder n _ <- bs])
      (names t ++ concatMap (concatMap names . toList) cs)
    names (Fix _ n t) = filter (/=n) (names t)
    go _ env (App h xs) =
      let mapped = case h of
            Var v -> M.lookup (T.nameText v) env
            ClassParameter _ param -> Just param
            _ -> Nothing
      in App (maybe h Var mapped) (map (go False env) xs)
    go _ env (Fix k n body) =
      let v = fresh T.Type (M.elems env)
      in Fix k v (go False (M.insert (T.nameText n) v env) body)
    go outer env (Quant q bs cs body) =
      let kinds = M.fromList [(v,k) | Binder v k <- bs]
          order = nub (names body ++ concatMap (concatMap names . toList) cs ++ M.keys kinds)
          assign m v
            | Just k <- M.lookup v kinds, not (outer && M.member key fixed) =
                M.insert key (fresh k (M.elems m)) m
            | otherwise = m
            where key = T.nameText v
          local = foldl assign env order
          under = go False local
      in Quant q [Binder (local M.! T.nameText v) k | Binder v k <- bs] (map (fmap under) cs) (under body)

measurements :: M.Map S.Method [Int]
measurements = M.fromList $(S.measureLists)

memberKey :: Text -> Text -> Text
memberKey c n = c <> "." <> n

label :: S.Method -> Text
label (c,n) = memberKey (D.classLabel c) n

data Member = Member { owner :: Text, method :: Text, shape :: (Int,Ty), operation :: Text,
                       original :: Maybe S.Method, source :: Maybe S.Method }

identity :: Member -> Text
identity m = memberKey (owner m) (method m)

-- Keep the original bags too. Two uniform constructions put application
-- and binary lifting in the pairing bag without equating arbitrary
-- isomorphic signatures (in particular, neither choice nor alignment).
pairing :: Ty -> Maybe (Text,Ty)
pairing (Quant Universal (f:x:y:more) [] t)
  | t == fun (fun a (fun b d)) (fun (wrap a) (fun (wrap b) (wrap d))), length more == 1 =
      Just ("lift (,)",pair)
  | t == fun (wrap (fun a b)) (fun (wrap a) (wrap b)), null more =
      Just ("apply after fmap (,)",pair)
  where
    v (Binder n _) = App (Var n) []
    wrap z = case f of Binder n _ -> App (Var n) [z]
    a = v x
    b = v y
    d = case more of [z] -> v z; _ -> T.unit Product
    pair = T.quantifyTy Universal [f,x,y] (fun (wrap a) (fun (wrap b) (wrap (tensor Product a b))))
pairing _ = Nothing

book :: M.Map LawRef Law
book = termIndex [(k,ls) | (k,_,ls) <- Book.book]

-- Index actual co-occurrence once, including mixed laws across different
-- bags. A specialised dictionary does not stand for the bound receiver.
mentions :: M.Map S.Method (M.Map LawRef Law)
mentions = M.fromListWith M.union
  [((c,n),M.singleton ref l) | (ref,l) <- M.toList book, MethodRef c n <- toList l]

links :: S.Method -> S.Method -> [LawRef]
links a b = M.keys (M.intersection (at a) (at b))
  where at m = M.findWithDefault M.empty m mentions

proposals :: LawRecord -> [Proposal]
proposals r = [p | e <- editorial r ++ concatMap readingEntries (lawReadings r),
              Proposes p <- [docDisposition e]]

-- A traversal effect is a predicate on the method's own quantified
-- constructor. Compare the underlying operations without that predicate.
effect :: Ty -> Maybe (T.ClassId,T.Name,Ty)
effect (Quant Universal bs [T.Class c [App (Var n) []]] t)
  | any (\b -> case b of Binder v (T.Arrow _ T.Type T.Type) -> v == n; _ -> False) bs =
      Just (c,n,Quant Universal bs [] t)
effect _ = Nothing

-- Instantiate a law-set operation parameter. Binding validation has
-- already ruled out shadowing. Remove the consumed binder, keeping all
-- other premises and the original chain of equalities.
fill :: Text -> LawIdentifier -> Law -> Law
fill v op (Law n ps ts) = Law n (concatMap premise ps) (fmap term ts)
  where
    term (Variable x) | x == v = Ref op
    term (f :@ a) = term f :@ term a
    term (Lambda args t) = Lambda args (term t)
    term t = t
    premise (ForAll xs) = maybe [] (pure . ForAll) (NE.nonEmpty (filter (/=v) (toList xs)))
    premise (Define x t) = [Define x (term t)]
    premise (Assuming a b) = [Assuming (term a) (term b)]
    premise (Strict t) = [Strict (term t)]
    premise (Transformation k t) = [Transformation k (term t)]

-- The subjects of a multiparameter class can include ordinary key or
-- environment types. The highest constructor arity chooses the page.
universes :: M.Map Text Int
universes = M.fromList [(D.classLabel (D.classId d),maximum [arity k | Binder _ k <- D.parameters d])
                       | d <- D.declarations]
  where arity T.Type = 0
        arity (T.Arrow _ _ b) = 1 + arity b

-- Only a value occurrence of composed unary constructors counts. A
-- dictionary premise or a constructor applied to a tuple is insufficient.
composition :: Ty -> Bool
composition = go []
  where
    go fs (Quant _ bs _ t) = go ([v | Binder v (T.Arrow _ T.Type T.Type) <- bs] ++ fs) t
    go fs (Fix _ _ t) = go fs t
    go fs (App h xs) = any (go fs) xs || case (h,xs) of
      (Var f,[App (Var g) [_]]) -> f `elem` fs && g `elem` fs
      _ -> False

-- These are the records that cross the publication boundary. Both the
-- producer and the reviewer use the actual trial from the evaluated book.
data Report = Report
  { reportBags :: [Value], reportSubjects :: M.Map Text Int, reportMembers :: M.Map Text Value
  , reportSlots :: M.Map Text Slot, reportLengths :: [Int], reportMixed :: [Mixed], reportEffects :: [Value]
  } deriving (Generic,Eq,Show)
data Slot = Slot
  { slotRole :: Text, slotBase :: Text, slotVariance :: Text, slotRefines :: [Text]
  , slotPrototype :: Text, slotFillers :: [Text], slotAdapters :: M.Map Text Text
  , slotLaws :: [LawRef], slotTrials :: [Tests.Trial], slotAgreements :: [Agreement]
  } deriving (Generic,Eq,Show)
data Mixed = Mixed { mixedLeft :: Text, mixedRight :: Text, mixedLaws :: [LawRef] }
  deriving (Generic,Eq,Show)
data Agreement = Agreement
  { agreementCarrier :: Text, agreementDomain :: Text, agreementCounts :: (Int,Int)
  , agreementHolds :: Bool, agreementLaw :: LawRef }
  deriving (Generic,Eq,Show)
instance ToJSON Report where toJSON = genericToJSON (R.options "report")
instance FromJSON Report where parseJSON = genericParseJSON (R.options "report")
instance ToJSON Slot where toJSON = genericToJSON (R.options "slot")
instance FromJSON Slot where parseJSON = genericParseJSON (R.options "slot")
instance ToJSON Mixed where toJSON = genericToJSON (R.options "mixed")
instance FromJSON Mixed where parseJSON = genericParseJSON (R.options "mixed")
instance ToJSON Agreement where toJSON = genericToJSON (R.options "agreement")
instance FromJSON Agreement where parseJSON = genericParseJSON (R.options "agreement")

-- A slot has incidences with methods and observations, never instances.
-- Its prototype determines the signature family. Tagged choices and
-- refutations have explicit adapters, as do application and lifting.
slots :: LawRecord -> M.Map Text Slot
slots record = M.fromList [(key,describeSlot n role p v methods)
  | OperationSlot n role <- claims, ProvidesSlot k c m <- claims, n==k,
    let p=(c,m), (v,methods) <- M.toList (variants p), let key = slotName n p v]
  where
    claims = proposals record
    trials = either error id (eitherDecodeStrict' $(lift . BL.toStrict . encode =<< runIO evaluateTrials))
    family t
      | t `elem` [Tests.Ap,Tests.Lift] = Tests.Pair
      | t == Tests.Reject = Tests.Zero
      | t == Tests.Tagged = Tests.Choose
      | otherwise = t
    variants p = M.fromListWith (flip (++))
      [(Tests.variance k,[(label k,Text.pack (show t))]) | k <- M.keys S.signatures, Just t <- [Tests.shape k],
                                            Just (family t)==Tests.shape p]
    slotName n p v | v == Tests.variance p = n
                   | otherwise = Text.pack (show v) <> "-" <> n
    describeSlot n role p v methods = Slot role n (Text.pack (show v))
      [slotName n p w | w <- M.keys (variants p), w /= v, V.subsumes v w]
      (if v == Tests.variance p then label p else minimum (map fst methods))
      (map fst methods) (M.fromList methods) refs
      [t | t@(Tests.Trial (m:_) _ _ _ _ _ _) <- trials, m `elem` map fst methods]
      [Agreement model d (P.counts t) (P.passed t) r
      | r <- refs, [x,y] <- [[ms | (k,l,_,ms) <- Book.operationParameters, n==k, lawName r==l]], x==y,
        (P.Agreement,model,d,t) <- Book.applications]
      where
        refs = [r | v == Tests.variance p, r@(LawRef (SetOwner (ExternalSet target)) _) <- M.keys book,target==n]

report :: LawRecord -> (Ty -> Text) -> Report
report record key = Report (map bag (M.toAscList groups)) universes (M.map describe members)
                           (slots record) S.axis mixed effects
  where
    claims = proposals record
    operations = M.fromList [((c,D.methodLabel (D.MethodDecl n t)),key t) | ((t,(c,n)),_) <- methodOwners]
    native = [Member (D.classLabel c) n ty (operations M.! m) (Just m) Nothing
             | (m@(c,n),ty) <- M.toList S.signatures]
    extra = [Member (D.classLabel c) n (1,t) (key t) Nothing Nothing
            | Provision c t (WitnessName n) <- derivedProvisions]
    supplied = [(target,(c,n)) | ProvidesSlot target c n <- claims]
    provide target m@(_,n) = Member target n (S.signatures M.! m) (operations M.! m) Nothing (Just m)
    proposed = [provide target m | (target,m) <- supplied]
    fillers = [(target,c,b) | FillSlot target c b <- claims]
    -- Rebindings of a dictionary method may share the spelling of a
    -- declaration. Keep the declaration as the canonical member.
    filled = [provide target m | (target,_,b) <- fillers, m <- case b of
                  ViaMethod d n -> [(d,n)]
                  ViaZip z -> [p | (k,p) <- supplied, k == z || any (parent z k) claims]
                  _ -> []]
    parent z k (ParentsOf p ps) = p == z && k `elem` ps
    parent _ _ _ = False
    walks = [(target,c,e) | (target,c,ViaEffect e) <- fillers]
    templates = [(m,tag,v,t) | m <- native, Just (c,_) <- [original m],
                  (base,d,e) <- walks, c == d, D.classLabel c == base,
                  Just (tag,v,t) <- [effect (snd (shape m))],T.nameText (T.classSpelling tag) == e]
    classesByAnchor = M.fromList [(D.classLabel c,D.className c) | d <- D.declarations, let c = D.classId d]
    adapted = [m {owner = target, shape = (arity,Quant Universal bs [T.Class e [App (Var v) []]] t),
                  original = Nothing,source = Just p}
              | (target,c,effectName) <- walks, Just n <- [T.mkName effectName],
                let e = M.findWithDefault (T.LocalClass n) effectName classesByAnchor,
                (m,_,v,Quant _ bs _ t) <- templates, Just p@(d,_) <- [original m], c == d,
                let arity = fst (shape m)]
    members = M.fromList [(identity m,m) | m <- adapted ++ filled ++ proposed ++ extra ++ native]
    direct = [(shape m,[(m,Nothing)]) | m <- M.elems members]
    conversions = [((1,t),[(m,Just how)]) | m <- native, (1,u) <- [shape m], Just (how,t) <- [pairing u]]
    groups = M.fromListWith (flip (++)) (direct ++ conversions)
    supplier m = case original m of
      Just k -> Just k
      Nothing -> source m
    count m = supplier m >>= (`M.lookup` measurements) >>= S.classify
    symbol k = case k of S.Times -> "×"; S.Plus -> "+"; S.Minimum -> "min"; S.Maximum -> "max" :: Text
    owners = M.fromList [(D.classLabel c,toJSON c) | d <- D.declarations, let c = D.classId d]
    describe m = object $ ["class" .= M.findWithDefault (toJSON (owner m)) (owner m) owners, "name" .= method m, "operation" .= operation m,
      "composition" .= composition (snd (shape m)),
      "basis" .= (case (original m,source m) of
           (Just _,_) -> "declared"; (_,Just _) -> "slot"; _ -> "derived" :: Text)] ++
      ["source" .= label k | Just k <- [source m]] ++
      ["count" .= symbol k | Just k <- [count m]] ++
      ["observed" .= values | Just k <- [supplier m], Just values <- [M.lookup k measurements]]
    -- Normalised bags bind owner parameters first, in dictionary order.
    -- Derived provisions retain their witness's original binder order.
    memberDisplay t m = case supplier m of
      Just (c,_) ->
        let ps = D.parameters (D.declaration c)
            args = [T.nameText v | Binder v _ <- take (length ps) (fst (T.splitUniversal t))]
        in displaySignature ps args t
      Nothing -> derived M.! identity m
    derived = M.fromList [(memberKey (D.classLabel c) n,
                 displaySignature (D.parameters (D.declaration c)) [derivedOwner c n t] t)
               | Provision c t (WitnessName n) <- derivedProvisions]
    bag ((arity,t),rows) =
      let ms = map fst rows
          subset ks = [identity m | m <- ms,Just k <- [count m],k `elem` ks]
      in object ["term" .= signatureTerm t, "signature" .= T.renderTy (snd (T.splitUniversal t)), "arity" .= arity,
          "display" .= M.fromList [(identity m,memberDisplay t m) | m <- ms],
          "ownerKinds" .= [show k | Binder _ k <- take arity (fst (T.splitUniversal t))],
          "members" .= map identity ms, "adapters" .= M.fromList [(identity m,a) | (m,Just a) <- rows],
          "logical" .= subset [S.Minimum,S.Maximum], "arithmetic" .= subset [S.Times,S.Plus],
          "parameters" .= [object ["law" .= r,"binder" .= v,"to" .= identity m,
                                "printed" .= equation (fill v (MethodRef c n) (book M.! r))]
                         | (k,l,v,choices) <- Book.operationParameters, m <- ms, shape m == (arity,t),
                           Just p@(c,n) <- [original m], p `elem` choices,
                           let r = LawRef (SetOwner (ExternalSet k)) l],
          "pairs" .= [pair (arity,t) a b | a:rest <- tails ms, b <- rest]]
    pair signature a b = object ["left" .= identity a, "right" .= identity b,
      "laws" .= [r | Just x <- [original a], Just y <- [original b], r <- links x y],
      "instances" .= [j | shape a == signature,j <- instances a b ++ instances b a],
      "runs" .= nub [n | (m,k) <- [(a,b),(b,a)], let n = owner m,
                       M.member n (slotRuns record), source m == original k, source m /= Nothing]]
    instances a b =
      [object ["from" .= identity a, "to" .= identity b,"law" .= ref,
               "printed" .= equation (fmap replace law)]
      | Just x <- [original a], Just dest@(d,v) <- [original b],
        (c,n,src,to) <- Book.checkedParallels, src == x, to == dest,
        let ref = LawRef (ClassOwner c) n
            law = book M.! ref
            replace (MethodRef k m) | (k,m) == x = MethodRef d v
            replace r = r]
    mixed = [Mixed (label a) (label b) refs
            | a:rest <- tails (M.keys mentions), b <- rest,
              S.signatures M.! a /= S.signatures M.! b, let refs = links a b, not (null refs)]
    -- Both h C and h . fmap C have result C in an identity law.
    -- Require the very same constructor on the two sides.
    identities p = nub [i | Law _ [] (Conclusion lhs (Ref b@(Builtin i _)) []) <-
                           M.elems (M.findWithDefault M.empty p mentions), b `elem` toList lhs]
    effects = [object ["family" .= identity m, "method" .= identity n, "effect" .= D.classId d,
                    "missingIdentities" .= [i | i <- identities p,not (any ((==[i]) . D.headLabel) (D.instanceDecls d))],
                    "laws" .= M.keys (M.findWithDefault M.empty p mentions)]
              | (m,_,_,t) <- templates, Just p <- [original m], n <- native, n' <- [snd (shape n)],
                Just (tag,_,u) <- [effect n'], u == t, d <- D.declarations, D.className (D.classId d) == tag]
