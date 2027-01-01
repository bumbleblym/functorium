-- Small fixed examples run once in the witness splice. Skip specialisation of witness calls.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE RankNTypes, TemplateHaskell, KindSignatures, TypeApplications, ScopedTypeVariables, OverloadedStrings #-}
{-# LANGUAGE NoMonomorphismRestriction, NoMonoLocalBinds, FlexibleContexts #-}

-- | Authored experiments. Their generated functions carry the law key and
-- the type of its bound parameter, so neither is copied into a fixture.
module Functorium.Law.Examples (observeBook, observe_Crosswalk_Identity, instanceFor, knownHead, applications, proposalTrials,
  observe_Pair_Unit, observe_Pair_LeftUnit, observe_Pair_RightUnit, observe_Pair_Extraction, observe_Pair_Duplication, observe_Alt_Invariant, observe_Plus_Invariant, observe_Bind_Pairing, observe_Pair_Agreement,
  observe_Alt_AgreementWithAlternative, observe_Plus_AgreementWithAlternative, observe_Apply_AgreementWithApplicative,
  observe_Point_Naturality, observe_Zero_Naturality, observe_Product_Naturality,
  observe_Sum_Naturality, observe_ZipPair_Diagonal, observe_Sum_LeftUnit, observe_Sum_RightUnit) where

import Control.Exception (ErrorCall (..), try, throwIO)
import Control.Monad (unless)
import Data.Functor.Compose (Compose(..))
import Data.Functor.Identity (Identity (..))
import Data.IORef
import qualified Data.List.NonEmpty as NE
import Data.List.NonEmpty (NonEmpty(..))
import Data.Tree (Tree(..))
import Data.Semigroup (Arg(..))
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Typeable (Typeable, typeRep, typeRepTyCon, tyConName, tyConModule, tyConPackage)
import qualified Data.Map.Strict as Map
import qualified Functorium.Constructors as C
import qualified Language.Haskell.TH as H
import Functorium.Declarations
import Functorium.Reification (fromTH)
import Functorium.Law
import Functorium.Identifiers (ClassId(ComonadApply))
import Functorium.ProposalEvidence (crosswalk1, Rows(..), ChoiceModel(..), choiceModels, Policy(..), policies, Candidate(..), applicationModels, Application(..), Operation, Trial, Inputs, axis, cross, checkDomain, firstInput)
import Functorium.Law.Typed (book)
import Functorium.Law.Book
import Functorium.Law.Check
import qualified Functorium.LawTypes as T
import qualified Functorium.Ty as Ty

$(experiments [''Crosswalk_Identity, ''Crosswalk1_Identity, ''Crosswalk1_Agreement,
               ''Crosswalk1_Sequencing, ''Crosswalk1_Mapping,
               ''Bind_Application, ''Bind_Pairing,
               ''Pair_Unit, ''Pair_LeftUnit, ''Pair_RightUnit, ''Pair_Extraction, ''Pair_Duplication, ''Alt_Invariant, ''Plus_Invariant,
               ''Plus_AgreementWithAlternative, ''Apply_AgreementWithApplicative,
               ''Point_Naturality, ''Zero_Naturality, ''Pair_Agreement, ''Product_Naturality, ''ZipPair_Diagonal, ''Sum_Naturality, ''Sum_Idempotence, ''Sum_LeftUnit, ''Sum_RightUnit,
               ''Alt_Associativity, ''Regular_Choice, ''LeftSided_Choice,
               ''SingletonShape_Duplication, ''ComonadApply_Extraction, ''ComonadApply_Duplication,
               ''Alt_RightDistributionWithApply, ''Alt_LeftCatch, ''Alt_AgreementWithAlternative,
               ''Alt_RightDistributionWithBind, ''Alt_RightDistributionWithMonad, ''Zip_Converse,
               ''Alt_ArgumentChoice, ''MonadZip_ApplyPair,
               ''Applicative_ProjectPair, ''Applicative_PairProjections,
               ''Applicative_DiscardUnit, ''Applicative_RebuildUnit])

$(applicationTerms ComonadApply)

applications :: [(Operation,Text,Text,Trial)]
applications = applicationModels $(applicationPredicate ComonadApply)
  (\(Application a) (Application b) equal p q -> case observe_Pair_Agreement a b p q of
     Sides _ _ x y -> equal x y)

-- All models consume the functions generated from the checked book.
-- In particular RegularBand has no new axiom of its own.
equalSides :: Eq a => Sides f a -> Bool
equalSides (Sides _ _ a b) = a == b

proposalTrials :: forall a. (Text -> Text -> Text -> Trial -> a) -> [a]
proposalTrials record =
  let bits = [False,True]
      options = Nothing : map Just bits
      union (Policy model choose) =
        let functions = Nothing : [Just (x,y) | x <- bits, y <- bits]
            asFunction = Candidate choose . fmap (\(x,y) b -> if b then y else x)
            -- Union takes the only present payload, or one of two
            -- present payloads. Application works on the intersection.
            keywise Nothing y = choose Nothing y == y
            keywise x Nothing = choose x Nothing == x
            keywise x y = choose x y `elem` [x,y]
        in record "class/Union" model "The test tries every pair of optional Boolean functions with every optional Boolean argument at a single key." $
           checkDomain (axis functions `cross` axis functions `cross` axis options) $ \((x,y),z) ->
             keywise x y && equalSides (observe_Alt_RightDistributionWithApply
               (asFunction x) (asFunction y) (Candidate choose z))
      bands (ChoiceModel model domain xs choose unit) =
        let values = axis xs
            pairs = values `cross` values
            triples = pairs `cross` values
            run k = record k model domain
            candidate = Candidate choose
            natural (x,y) = all (\f -> equalSides (observe_Sum_Naturality choose f x y))
                                [id,not,const False,const True]
            idem x = equalSides (observe_Sum_Idempotence choose x)
            associative ((x,y),z) = equalSides (observe_Alt_Associativity (candidate x) (candidate y) (candidate z))
            regular ((x,y),z) = equalSides (observe_Regular_Choice (candidate x) (candidate y) (candidate z))
            left (x,y) = equalSides (observe_LeftSided_Choice (candidate x) (candidate y))
            band t@((x,_),_) = associative t && idem x
            reg t = associative t && regular t
            regBand t = band t && regular t
            -- Where there is no distinguished zero, try *every*
            -- possible unit in the displayed domain. Absence of a
            -- supplied zero is never itself a failing observation.
            neutral e x = equalSides (observe_Sum_LeftUnit choose e x) && equalSides (observe_Sum_RightUnit choose e x)
            unital x = case unit of
              Just e -> neutral e x
              Nothing -> any (\e -> all (neutral e) xs) xs
        in [ run "slot/Sum" (checkDomain pairs natural)
           , run "edge/Sum/Alt" (checkDomain triples associative)
           , run "class/IdempotentSum" (checkDomain values idem)
           , run "class/Band" (checkDomain triples band)
           , run "class/Regular" (checkDomain triples reg)
           , run "class/RegularBand" (checkDomain triples regBand)
           , run "class/LeftSidedBand" (checkDomain triples (\t@(xy,_) -> regBand t && left xy))
           , run "class/UnitalSum" (checkDomain values unital)
           , run "edge/UnitalSum/Plus" (checkDomain triples (\t@((x,_),_) -> associative t && unital x))
           , run "class/UnitalIdempotentSum" (checkDomain values (\x -> idem x && unital x))
           , run "class/UnitalBand" (checkDomain triples (\t@((x,_),_) -> band t && unital x)) ]
      joins :: forall m. (T.Bind m, Eq (m (Bool,Bool)), Show (m (m Bool)), Eq (m (m Bool)))
            => Text -> Text -> [m (m Bool)] -> (forall x y. m x -> m y -> m (x,y)) -> [a]
      joins model domain xs pair =
        let pairs = axis xs `cross` axis xs
            run n op = record ("class/" <> n) model domain (checkDomain pairs (equalSides . uncurry op))
        in [run "Bind × Apply" (observe_Bind_Application (,)),run "Bind × Zip" (observe_Bind_Pairing pair)]
      short xs = [] : map (:[]) xs ++ [[x,y] | x <- xs, y <- xs]
      products :: Text -> (forall x y. [x] -> [y] -> [(x,y)]) -> [a]
      products model pair =
        let inputs = axis (short bits)
            fs = [id,not,const False,const True]
            run k = record k model "The test covers every Boolean list of length 0–2."
        in [run "slot/Product" $ checkDomain (inputs `cross` inputs) $ \(x,y) ->
              and [equalSides (observe_Product_Naturality pair f g x y) | f <- fs,g <- fs],
            run "class/ZipPair" $ checkDomain inputs (equalSides . observe_ZipPair_Diagonal pair)]
      nonempty xs = [a :| as | a <- xs, as <- []:map (:[]) xs]
      -- A distinct implementation transposes ragged rows by column.
      walks model order = record "class/Crosswalk1" model
        "The test uses 1–2 rows of Booleans, each of length 1–2." $
        checkInputs (nonempty (nonempty bits)) $ \rows ->
          -- Reverse both proposed operations. Their mutual equations
          -- still hold. Identity and the independent traversal detect it.
          let walk f (Rows xs) = fmap (Rows . order) (crosswalk1 f xs)
              seqL (Rows xs) = fmap (Rows . order) (NE.transpose xs)
              Sides _ _ l r = observe_Crosswalk1_Sequencing walk seqL
              Sides _ _ a b = observe_Crosswalk1_Mapping walk seqL (fmap not)
              Sides _ _ point just = observe_Crosswalk1_Identity walk
              agreement = observe_Crosswalk1_Agreement walk NE.toList (Rows rows)
              -- Both implementations could agree on the same wrong order.
              -- Check the proposed operation against independent columns too.
              columns = fmap Rows (NE.toList (NE.transpose rows))
          in l (Rows rows) == r (Rows rows) && a (Rows rows) == b (Rows rows) &&
             point (Rows (NE.head rows)) == just (Rows (NE.head rows)) && equalSides agreement && walk NE.toList (Rows rows) == columns
      -- The inner walk sends Just to Just, so the outer walk sees
      -- exactly the action its own identity applies to. Sequence the
      -- same ragged columns independently by transposing twice.
      composed = record "class/Crosswalk1" "Compose NonEmpty NonEmpty"
        "The test uses 1–2 rows of Booleans, each of length 1–2. The action returns a list of length 1–2 for each Boolean." $
        let outputs = axis (nonempty bits)
        in checkDomain (axis (nonempty (nonempty bits)) `cross` outputs `cross` outputs) $ \((rows,l),r) ->
          let x = Compose (Rows (Rows <$> rows))
              act bit = if bit then r else l
              step f (Rows xs) = Rows <$> crosswalk1 f xs
              walk f (Compose xs) = Compose <$> step (step f) xs
              transpose (Rows xs) = Rows <$> NE.transpose xs
              seqL (Compose xs) = Compose <$> transpose (transpose <$> xs)
              Sides _ _ point just = observe_Crosswalk1_Identity walk
              Sides _ _ lhs rhs = observe_Crosswalk1_Sequencing walk seqL
              Sides _ _ a b = observe_Crosswalk1_Mapping walk seqL act
              Sides _ _ u v = observe_Crosswalk1_Agreement walk (NE.toList . act) x
              ys = act <$> x
          in fmap getCompose (point x) == fmap getCompose (just x) &&
             fmap getCompose (lhs ys) == fmap getCompose (rhs ys) &&
             fmap getCompose (a x) == fmap getCompose (b x) &&
             fmap getCompose u == fmap getCompose v
  in products "Cartesian lists" (\xs ys -> (,) <$> xs <*> ys) ++ products "Pointwise lists" zip ++
     [walks "NonEmpty" id,composed,walks "Reversed sequence" NE.reverse] ++
     [record "class/BindPair" "Discard both" "The test covers every pair of values of type Maybe (Maybe Bool)." $
       let vs = axis (Nothing : map Just options)
       in checkDomain (vs `cross` vs) (equalSides . uncurry (observe_Bind_Pairing (\_ _ -> Nothing)))] ++
     joins "Identity" "The test wraps each Boolean in Identity twice and tries every pair." (map (Identity . Identity) bits)
       (\(Identity x) (Identity y) -> Identity (x,y)) ++
     joins "Maybe" "The test covers every pair of values of type Maybe (Maybe Bool)." (Nothing : map Just options)
       (\x y -> (,) <$> x <*> y) ++
     joins "Lists" "The test pairs all nested Boolean lists of length 0–2 at each layer." (short (short bits)) zip ++
     map union policies ++ concatMap bands choiceModels

-- Each owner is checked at the class dictionary used to type its terms.
declaredHeads :: LawRef -> [([Ty.Ty],[Text])]
declaredHeads ref =
  [(instanceArguments decl,key) | (owner,cls,_) <- book, owner == lawOwner ref,
    decl <- instanceDecls (declaration cls), Just key <- [headKey decl]]

knownHead :: LawRef -> [Text] -> Bool
knownHead ref key = length (filter ((==key) . snd) (declaredHeads ref)) == 1

instanceFor :: forall f a. Typeable f => Sides f a -> IO [Text]
instanceFor (Sides ref _ _ _) = do
  let constructor = typeRepTyCon (typeRep (Proxy @f))
      identity = (Just (tyConPackage constructor), Just (tyConModule constructor), tyConName constructor)
      matches = [Ty.Former (Ty.Tensor Ty.Product) | constructor == typeRepTyCon (typeRep (Proxy @((,) Bool)))] ++
                [Ty.Former Ty.Fun | constructor == typeRepTyCon (typeRep (Proxy @((->) Bool)))] ++
                [h | n <- Map.keys C.byGHC,
                  (H.namePackage n,H.nameModule n,H.nameBase n) == identity,
                  Right (Ty.App h []) <- [fromTH (H.ConT n)]]
  case [i | ([Ty.App h _],i) <- declaredHeads ref, h `elem` matches] of
    [i] -> pure i
    _ -> fail ("No unique instance for " ++ show (ref,identity))
observe :: forall f a. (Typeable f, Eq a, Show a)
        => Text -> Text -> Outcome -> Sides f a -> IO Observation
observe support input expected sides@(Sides ref _ x y) = do
  inst <- instanceFor sides
  let result = if x == y then Agrees else Differs
  unless (result == expected) (fail ("Unexpected result for " ++ show (ref,inst,x,y)))
  let witness = Observation (LawSubject ref) inst input support (Text.pack (show x)) (Text.pack (show y)) Sampled
  unless (caseOutcome witness == result) (fail "The printed results do not preserve typed equality")
  pure witness

-- Render bindings from the very values passed to the generated equation.
-- Adjacent equal assignments share their right side as in "y = z = 0".
quoted3 :: (Show a,Show b,Show c,Eq r,Show r,Typeable f)
        => (a -> b -> c -> Sides f r) -> a -> b -> c -> IO Observation
quoted3 law x y z = do
  let sides@(Sides _ vars _ _) = law x y z
      bindings = zip vars [show x,show y,show z]
      group [] = []
      group ((v,t):rest) = let (same,more) = span ((==t) . snd) rest
                           in Text.intercalate " = " (map Text.pack (v:map fst same ++ [t])) : group more
  unless (length vars == 3) (fail "Wrong number of quoted inputs")
  observe "zip-lists" (Text.intercalate " and " (group bindings)) Differs sides

observeBook :: IO [Observation]
observeBook = do
  let reason = observe
      inc = (+1) :: Int -> Int
      n = 0 :: Int
      keep x = if x == n then Nothing else Just x
      dist = observe_Alt_RightDistributionWithApply
      catchLaw = observe_Alt_LeftCatch
      -- Each side starts with the same fresh state.
      run side = do
        ref <- newIORef False
        let action = do
              seen <- atomicModifyIORef' ref (\old -> (True,old))
              if seen then pure n else throwIO (ErrorCall "first call")
        try (side (dist (pure id) (pure inc) action)) :: IO (Either ErrorCall Int)
      attempt choice = try (choice (throwIO (ErrorCall "non-IO exception")) (pure n)) :: IO (Either ErrorCall Int)
      outcome = either (const "ErrorCall") show
      first (Sides _ _ a _) = a
      second (Sides _ _ _ b) = b
  a <- run first
  b <- run second
  let Sides r vs _ _ = dist (pure id) (pure inc) (pure n :: IO Int)
      failure = Sides r vs (outcome a) (outcome b) :: Sides IO String
  agreement <- traverse attempt (observe_Alt_AgreementWithAlternative @IO @Int)
  output <- sequenceA (catchLaw n (throwIO (ErrorCall "unused") :: IO Int))
  -- All lists of Boolean maps and arguments up to length three.
  -- Stream this large table and publish its size, not its full products.
  let bounded values = concat [sequence (replicate k values) | k <- [0..3]]
      bits = [False,True]
      fs = bounded (maps bits)
      xs = bounded bits
      domain = "The test combines every pair of Boolean function lists with every Boolean argument list, all of length 0–3."
  branch <- domainTable "list-distribution" domain (axis fs `cross` axis fs `cross` axis xs) $
    \((f,g),x) -> dist (map applyMap f) (map applyMap g) x
  fallback <- table "maybe-catch" "The test pairs each Boolean with every value of type Maybe Bool."
    [(x,y) | x <- bits,y <- Nothing : map Just bits] (uncurry catchLaw)
  failed <- observe "list-catch" "a = False, b = [True]" Differs (catchLaw False [True])
  -- Arg's Eq compares only its first field. Observe both layers and
  -- the payload, including in the negative multi-position control.
  let unArg (Arg e (Arg d x)) = (e,d,x)
      singleton x = observe_SingletonShape_Duplication x
  shapes <- sequence
    [ domainTable "singleton-pair" "The test pairs each Boolean environment with each Boolean payload." (axis bits `cross` axis bits) singleton
    , domainTable "singleton-tagged" "The test tags each Boolean." (axis bits) (singleton . T.tagged)
    , domainTable "singleton-arg" "The test pairs each Boolean key with each Boolean payload." (axis bits `cross` axis bits)
        (fmap unArg . singleton . uncurry Arg)
    , measuredTable Differs "singleton-many" "The test covers every Boolean list of length 2." (axis bits `cross` axis bits)
        (\(x,y) -> singleton (x :| [y])) ]
  more <- interactionCases
  -- Keep the complete bounded Cartesian experiment with the declared
  -- instance. The concrete witness below also shows the two result trees.
  let nonempty values = [x :| ys | x:ys <- bounded values]
      ne = axis (nonempty (maps bits)) `cross` axis (nonempty bits)
      bounds = "The test pairs every list of Boolean functions with every list of Boolean arguments for lengths 1–3."
  ext <- domainTable "nonempty-extraction" bounds ne $
    \(p,q) -> observe_ComonadApply_Extraction (fmap applyMap p) q
  dup <- measuredTable Differs "nonempty-duplication" bounds ne $
    \(p,q) -> observe_ComonadApply_Duplication (fmap applyMap p) q
  ((branch : fallback : failed : ext : dup : shapes ++ more) ++) <$> sequence
    [ reason "nonempty-45" "p = (+1) :| [(*10)], q = 1 :| [2]" Differs
        (observe_ComonadApply_Duplication (inc :| [(*10)]) (1 :| [2]))
    , reason "tree-45" "p = Node (+1) [Node (*10) []], q = Node 1 [Node 2 []]" Differs
        (observe_ComonadApply_Duplication (Node inc [Node (*10) []]) (Node 1 [Node 2 []]))
    , reason "store-45" "p = store (++) [1], q = store id [2]" Differs
        (observe_ComonadApply_Extraction T.storeFunction T.storeArgument)
    , quoted3 observe_Zip_Converse ([] :: [Int]) [n] [n]
    , reason "list-order"
        "a = [id], b = [succ], c = [0]" Agrees (dist [id] [inc] [n])
    , reason "one-function"
        "a = Nothing, b = Just succ, c = Just 0" Agrees (dist Nothing (Just inc) (Just n))
    , reason "constant-choice"
        "a = Identity id, b = Identity succ, c = Identity 0" Agrees (dist (Identity id) (Identity inc) (Identity n))
    , reason "argument-error"
        "a = Right id, b = Left 1, c = Left 2" Differs (dist (Right (id :: Int -> Int)) (Left (1::Int)) (Left 2))
    , reason "combined-errors"
        "a = pure id, b throws b, c throws c in ExceptT String Maybe" Differs
        (fmap T.runExceptions (dist (pure (id :: Int -> Int)) (T.raise "b") (T.raise "c")))
    , reason "retry"
        "a = pure id, b = pure succ, c throws once then returns 0" Differs failure
    , reason "append" "a = 0, b = [1]" Differs (catchLaw n [1])
    , reason "first-just" "a = 0, b = Just 1" Agrees (catchLaw n (Just 1))
    , reason "keep-identity" "a = 0, b = Identity 1" Agrees (catchLaw n (Identity 1))
    , reason "first-right" "a = 0, b = Left 1" Agrees (catchLaw n (Left (1::Int)))
    , reason "first-success" "a = 0, b = pure 1 in ExceptT String Maybe" Agrees
        (fmap T.runExceptions (catchLaw n (pure 1 :: T.Exceptions Int)))
    , reason "skip-fallback" "a = 0, b throws if run" Agrees output
    , reason "catch-range"
        "throw a non-IO exception, then return 0" Differs (fmap outcome agreement)
    , reason "reject-bind" "m = Just 0, n = Just 1, f rejects 0" Differs
        (observe_Alt_RightDistributionWithBind (Just n) (Just 1) keep)
    , reason "reject-monad" "m = Just 0, n = Just 1, f rejects 0" Differs
        (observe_Alt_RightDistributionWithMonad (Just n) (Just 1) keep)
    , reason "pure-bind" "m = [0], n = [1], f = pure" Agrees (observe_Alt_RightDistributionWithBind [n] [1] pure)
    , reason "pure-monad" "m = [0], n = [1], f = pure" Agrees (observe_Alt_RightDistributionWithMonad [n] [1] pure)
    ]

-- Observe the very same checked terms as the book. A complete finite
-- table is evidence only for the domain named alongside it.
table :: (Eq x, Show x, Eq a, Typeable f)
      => Text -> Text -> [x] -> (x -> Sides f a) -> IO Observation
table key domain xs = domainTable key domain (axis xs)

domainTable :: (Eq x, Eq a, Typeable f)
            => Text -> Text -> Inputs x -> (x -> Sides f a) -> IO Observation
domainTable = measuredTable Agrees

measuredTable :: (Eq x, Eq a, Typeable f)
              => Outcome -> Text -> Text -> Inputs x -> (x -> Sides f a) -> IO Observation
measuredTable expected key domain xs run = do
  x <- maybe (fail "No cases in witness table") pure (firstInput xs)
  let one@(Sides ref _ _ _) = run x
      agrees v = case run v of
        Sides r _ a b -> r == ref && a == b
  inst <- instanceFor one
  let row = exhaustive (LawSubject ref) inst domain key (checkDomain xs agrees)
  unless (caseOutcome row == expected) (fail ("Unexpected disagreement for " ++ show (ref,inst)))
  pure row

-- A total Boolean function is exactly its pair of outputs.
maps :: [a] -> [(a,a)]
maps xs = (,) <$> xs <*> xs

applyMap :: (a,a) -> Bool -> a
applyMap (x,y) b = if b then x else y

interactionCases :: IO [Observation]
interactionCases = do
  let bits = [False,True]
      evaluateAtBoth f = map f bits
      ps = (,) <$> bits <*> bits
      unit k = table k "The test uses the only value of the unit type ()." [()]
  sequence
    [ observe "zip-apply" "x = [1,2], y = [3,4]" Differs
        (observe_MonadZip_ApplyPair [1,2 :: Int] [3,4 :: Int])
    , observe "choice-order" "f = [(+1),(*2)], x = [2], y = [4]" Differs
        (observe_Alt_ArgumentChoice [(+1),(*2)] [2 :: Int] [4])
    , table "reader0" "The test evaluates every pair of Bool → Bool functions at both arguments."
        (maps ps) $ \(x,y) -> fmap (\(a,b) -> (evaluateAtBoth a,evaluateAtBoth b))
          (observe_Applicative_ProjectPair (applyMap x) (applyMap y))
    , table "reader1" "The test evaluates every Bool → (Bool, Bool) function at both arguments."
        (maps ps) (fmap evaluateAtBoth . observe_Applicative_PairProjections . applyMap)
    , unit "reader2" (observe_Applicative_DiscardUnit @((->) Bool))
    , table "reader3" "The test evaluates the only total Bool → () function at both arguments." (maps [()])
        (fmap evaluateAtBoth . observe_Applicative_RebuildUnit . applyMap)
    , observe "maybe0" "x = Nothing, y = Just True" Differs
        (observe_Applicative_ProjectPair (Nothing :: Maybe Bool) (Just True))
    , table "maybe1" "The test covers every value of type Maybe (Bool, Bool)." (Nothing:map Just ps) observe_Applicative_PairProjections
    , unit "maybe2" (observe_Applicative_DiscardUnit @Maybe)
    , observe "maybe3" "u = Nothing" Differs (observe_Applicative_RebuildUnit Nothing)
    , observe "list0" "x = [1], y = []" Differs (observe_Applicative_ProjectPair [1 :: Int] ([] :: [Int]))
    , observe "list1" "p = [(1,3),(2,4)]" Differs (observe_Applicative_PairProjections [(1,3),(2 :: Int,4 :: Int)])
    , unit "list2" (observe_Applicative_DiscardUnit @[])
    , observe "list3" "u = []" Differs (observe_Applicative_RebuildUnit [])
    ]
