{-# LANGUAGE DeriveGeneric, TemplateHaskell, RankNTypes, OverloadedStrings, ScopedTypeVariables #-}
-- | Reify the applications, including methods whose dictionaries use
-- different names. All predicates come from the checked book terms.
module Functorium.SlotTrials (compileTrials, Trial(..), TrialDomain(..), shape, Shape(..), label, variance) where

import Control.Applicative ((<|>))
import Control.Exception (ErrorCall(..), throwIO, evaluate, try)
import Control.Monad (forM,filterM)
import Data.List (find,nub)
import Data.Maybe (catMaybes)
import Functorium.Domains
import qualified Functorium.Ty as Tyslot
import qualified Functorium.LawTypes as Tys
import Data.Aeson (FromJSON(..),ToJSON(..),Value(Object),object,withObject,(.:),(.=),genericParseJSON,genericToJSON,omitNothingFields)
import qualified Functorium.Research as R
import GHC.Generics (Generic)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Map.Strict as M
import Data.Void (absurd)
import qualified Language.Haskell.TH as H
import qualified Functorium.Declarations as D
import qualified Functorium.Identifiers as C
import qualified Functorium.Slots as S
import qualified Functorium.Laws as B
import Functorium.Law (LawRef)
import Functorium.Laws (Sides(..))

data Shape = Pair | Lift | Ap | Point | Choose | Tagged | Zero | Reject deriving (Eq,Show)
variance :: S.Method -> Tyslot.Variance
variance (c,_) = case S.ownerBinders c of
  [Tyslot.Binder _ (Tyslot.Arrow v Tyslot.Type Tyslot.Type)] -> v
  _ -> error "Role requires a unary constructor"

-- Forget direction only to find the adapter. The slot key retains it.
role :: S.Method -> (Int,Tyslot.Ty)
role m = case S.signatures M.! m of
  (1,Tyslot.Quant q (Tyslot.Binder n (Tyslot.Arrow _ a b):bs) cs t) ->
    (1,Tyslot.Quant q (Tyslot.Binder n (Tyslot.Arrow Tyslot.Invariant a b):bs) cs t)
  other -> other

-- One representative per operation type, not per package or filler.
shape :: S.Method -> Maybe Shape
shape (c,_) | C.Contravariant `elem` (c:D.ancestors c) = Nothing
shape k = lookup (role k) [(role p,s) | (p,s)<-
  [((C.Zip,"zip"),Pair),((C.Apply,"liftF2"),Lift),((C.Apply,"<.>"),Ap),
   ((C.Applicative,"pure"),Point),((C.Alt,"<!>"),Choose),((C.Inalt,"swerved"),Tagged),
   ((C.Plus,"zero"),Zero),((C.Inplus,"reject"),Reject)]]

label :: S.Method -> Text
label (c,m) = D.classLabel c <> "." <> m

-- Keep finite cardinalities numeric, as in a shape trial. Qualifiers
-- restrict or extend the enumeration without changing its shape count.
data TrialDomain = TrialDomain Text (Either Int Text) [Text] (Maybe Int) deriving (Eq,Show)
instance ToJSON TrialDomain where
  toJSON (TrialDomain carrier extent more limit) = object
    ["carrier" .= carrier, "bound" .= either toJSON toJSON extent,
     "qualifiers" .= more, "innerLimit" .= limit]
instance FromJSON TrialDomain where
  parseJSON = withObject "slot domain" $ \o -> do
    result <- TrialDomain <$> o .: "carrier"
      <*> ((Left <$> o .: "bound") <|> (Right <$> o .: "bound"))
      <*> o .: "qualifiers" <*> o .: "innerLimit"
    if toJSON result == Object o
      then pure result else fail "Unclassified trial domain field"

qualify :: TrialDomain -> [Text] -> TrialDomain
qualify (TrialDomain carrier extent _ limit) more = TrialDomain carrier extent more limit

innerLimit :: Int
innerLimit = 4

-- The evaluated trial is also the exported trial. Both nullable columns
-- are present even when the check found no counterexample.
data Trial = Trial
  { trialMethods :: [Text], trialDomain :: TrialDomain, trialLaw :: LawRef
  , trialScope :: Text, trialCases :: Int, trialFailure :: Maybe Text, trialDifference :: Maybe Text
  } deriving (Generic,Eq,Show)
instance ToJSON Trial where toJSON = genericToJSON (R.options "trial") { omitNothingFields = False }
instance FromJSON Trial where parseJSON = genericParseJSON (R.options "trial")

type Inputs x = [(Text,x)]
data Cases f = Cases TrialDomain (Inputs (f Int)) (Inputs (f (f Int))) (forall a. f a -> IO (View a))

-- Label each position once, including across different inner shapes.
-- A family of inner shapes is precisely the data a generic bind needs.
cases :: Text -> Domain f -> IO (Cases f)
cases name (Domain bound shapes see) = do
  let describe (Skeleton n make) = do
        let xs = make [0..n-1]
        value <- see xs
        pure (describeView value,xs)
  flat <- mapM describe shapes
  let nested = [(outer <> " containing [" <> T.intercalate ", " (map fst row) <> "]",make (zipWith assign row offsets))
               | ((outer,_),Skeleton n make) <- zip flat shapes
               , row <- sequence (replicate n (zip (map fst flat) shapes))
               , let sizes = [k | (_,Skeleton k _) <- row]
               , sum sizes <= innerLimit
               , let offsets = scanl (+) 0 sizes]
      assign (_,Skeleton _ build) i = build [i..]
      extent = maybe (Left (length shapes)) Right bound
  pure (Cases (TrialDomain name extent [] Nothing) flat nested see)

render :: Show a => a -> Text
render = T.pack . show

describeView :: Show a => View a -> Text
describeView (Thrown msg) = msg
describeView (View cut form positions) = T.unwords $
  [form | not (T.null form)] ++ [render positions] ++ ["(prefix)" | cut]

cross :: Inputs a -> Inputs b -> Inputs (a,b)
cross xs ys = [(i <> " / " <> j,(x,y)) | (i,x) <- xs,(j,y) <- ys]

run :: (Show a, Eq a) => [Text] -> TrialDomain -> (r -> IO (View a)) -> Inputs x -> (x -> Sides f r) -> IO Trial
run ms domain see xs test = case xs of
  [] -> error "Empty shape domain"
  (_,x):_ -> do
    let Sides ref _ _ _ = test x
        check (input,v) = do
          let Sides _ _ a b = test v
          -- Some partial upstream operations throw even on total inputs.
          result <- try $ do
            l <- see a
            r <- see b
            let cut (View p _ _) = p
                cut Thrown{} = False
            diff <- evaluate (difference l r)
            let detail = input <> " → " <> describeView l <> " ≠ " <> describeView r
            case diff of
              Just _ -> evaluate (T.length detail) >> pure ()
              Nothing -> pure ()
            pure (cut l || cut r,(\k -> (k,detail)) <$> diff)
          pure $ case result of
            Left (e :: ErrorCall) -> (False,Just ("exception",input <> " · " <> T.takeWhile (/= '\n') (render e)))
            Right row -> row
    results <- mapM check xs
    let failures = catMaybes (map snd results)
        first = case [p | k <- ["count","shape","positions","exception"], Just p <- [find ((==k) . fst) failures]] of
          [] -> Nothing
          p:_ -> Just p
        scope | any fst results = "Prefix"
              | otherwise = "Bounded"
    pure (Trial ms domain ref scope (length results) (snd <$> first) (fst <$> first))

data Filler f
  = Pairing Text (forall a b. f a -> f b -> f (a,b))
  | Unit Text (forall a. a -> f a)
  | Choice Text (forall a. f a -> f a -> f a)
  | Empty Text Text (forall a. f a)
type Check f = Cases f -> [Filler f] -> [IO Trial]

ordinary :: Functor f => Inputs (f Int) -> Check f
ordinary extra (Cases d xs _ see) fs =
  [run [m] d see (cross xs xs) (uncurry (B.observe_Product_Naturality p Just Just)) | Pairing m p <- fs] ++
  [run [m] d see xs (B.observe_ZipPair_Diagonal p) | Pairing m p <- fs] ++
  [run [m] d see one (\v -> B.observe_Point_Naturality p Just v) | Unit m p <- fs] ++
  [run [m] d see one (\_ -> B.observe_Zero_Naturality p (Just :: Int -> Maybe Int)) | Empty m _ p <- fs] ++
  [run [m] d see both (uncurry (B.observe_Sum_Naturality p Just)) | Choice m p <- fs] ++
  concat [[run [m,n] choiceDomain see (xs++extra) (B.observe_Sum_LeftUnit p z),run [m,n] choiceDomain see (xs++extra) (B.observe_Sum_RightUnit p z)]
          | Choice m p <- fs, Empty n owner z <- fs, owner==m] ++
  concat [[run [m,n] d see one (\a -> B.observe_Pair_Unit p u a a),
           do
             -- Enumerating an infinite outer product with an empty
             -- argument need never produce even the first constructor.
             View unbounded _ _ <- see (u ())
             let expands x = do
                   View _ _ vs <- see x
                   View _ _ ws <- see (p x x)
                   pure (length ws > length vs)
             productLike <- if unbounded then or <$> mapM (expands . snd) xs else pure False
             ys <- if productLike then filterM (occupied . snd) xs else pure xs
             let bound = ["nonempty arguments only" | length ys < length xs]
             run [m,n] (qualify d bound) see ys (B.observe_Pair_LeftUnit p u (0::Int)),
           run [m,n] d see xs (\x -> B.observe_Pair_RightUnit p u x (0::Int))]
          | Pairing m p <- fs, Unit n u <- fs]
  where
    choiceDomain = qualify d (map fst extra)
    occupied x = do View _ _ vs <- see x; pure (not (null vs))
    one = [("point",0 :: Int)]
    both = cross [(i,Left <$> x) | (i,x)<-xs] [(i,Right <$> x) | (i,x)<-xs]

joins :: Tys.Bind f => Check f
joins (Cases (TrialDomain carrier extent more _) _ nested see) fs =
  [run [m] (TrialDomain carrier extent more (Just innerLimit)) see (cross nested nested)
     (uncurry (B.observe_Bind_Pairing p)) | Pairing m p <- fs]

duplicates :: Tys.Comonad f => Check f
duplicates (Cases d xs _ see) fs = concat
  [[run [m] d (\v -> pure (View False "" [v])) (cross xs xs) (uncurry (B.observe_Pair_Extraction p)),
    run [m] d nested (cross xs xs) (uncurry (B.observe_Pair_Duplication p))] | Pairing m p <- fs]
  where
    nested v = do
      View cut t vs <- see v
      parts <- mapM see vs
      pure (View (cut || or [p | View p _ _ <- parts])
        (t <> render [(s,length is) | View _ s is <- parts]) (concat [is | View _ _ is <- parts]))

agreement :: Functor f => Text -> (forall a b. f (a -> b) -> f a -> f b) -> Check f
agreement n ap (Cases d xs _ see) fs =
  [run [m,n] d see (cross xs xs) (\(x,y) -> B.observe_Pair_Agreement ap
    (\f v -> uncurry ($) <$> p f v) ((,) <$> x) y) | Pairing m p <- fs, m/=n]

choiceAgreement :: (Tys.Alt f, Tys.Alternative f) => Text -> Text -> Inputs (f Int) -> Check f
choiceAgreement m n extra (Cases d xs _ see) _ =
  [run [m,n] domain see (cross actions actions)
      (\(x,y) -> fmap (\op -> op x y) B.observe_Alt_AgreementWithAlternative)]
  where actions = xs ++ extra
        domain = qualify d (map fst extra)

-- Test the proposed replacement, keeping choice fixed. Distinct
-- exceptions distinguish right identities even without a result.
replaceZero :: Functor f => Inputs (f Int) -> Text -> Text -> Check f
replaceZero actions m n (Cases d _ _ see) fs =
  [run [m,n] (qualify d (map fst actions)) see actions (B.observe_Sum_RightUnit p z)
   | Choice k p <- fs,k==m,Empty l _ z <- fs,l==n]

throws :: Inputs (IO Int)
throws = [("ErrorCall",throwIO (ErrorCall "first")),("IOException",ioError (userError "second"))]

emptyAgreement :: forall f. (Tys.Plus f, Tys.Alternative f) => Text -> Text -> Check f
emptyAgreement m n (Cases d _ _ see) _ =
  [run [m,n] d see [("zero",())] (const (B.observe_Plus_AgreementWithAlternative :: Sides f (f Int)))]

applicationAgreement :: (Tys.Apply f, Applicative f) => Text -> Text -> Check f
applicationAgreement m n (Cases d xs _ see) _ =
  [run [m,n] d see (cross xs xs) (\(x,y) -> B.observe_Apply_AgreementWithApplicative ((,) <$> x) y)]

invariantZero :: forall f. (Tys.Plus f, Tys.Inplus f) => Text -> Text -> Check f
invariantZero m n (Cases d _ _ see) _ =
  [run [m,n] d see [("zero",())] (const (B.observe_Plus_Invariant :: Sides f (f Int)))]

invariantChoice :: (Tys.Alt f, Tys.Inalt f) => Text -> Text -> Check f
invariantChoice m n (Cases d xs _ see) _ =
  [run [m,n] d see (cross [(i,Left <$> x) | (i,x)<-xs] [(i,Right <$> x) | (i,x)<-xs]) (uncurry B.observe_Alt_Invariant)]

dispatch :: Functor f => Inputs (f Int) -> Text -> IO (Domain f) -> [Filler f] -> [Check f] -> IO [Trial]
dispatch extra name domain fs tests = do
  inputs <- domain >>= cases name
  sequence (concatMap (\suite -> suite inputs fs) (ordinary extra:tests))

compileTrials :: H.ExpQ
compileTrials = do
  -- Independent controls with the same cardinality, then the same
  -- shape. A comparison by length alone would accept both.
  let v = View False
      base = v "ab" [0,1::Int]
  if map (difference base) [v "ba" [0],v "ba" [0,1],v "ab" [1,0],base] ==
      [Just "count",Just "shape",Just "positions",Nothing]
    then pure () else fail "Shape observer lost a distinction"
  batches <- forM domains $ \(name,ty,d) -> do
    t <- ty
    let classes = nub (C.Bind:C.Comonad:[c | ((c,_),_,_) <- methods])
    available <- fmap catMaybes $ forM classes $ \c -> do
      ok <- availableAt (D.classNameGHC (D.declaration c)) [t]
      pure (if ok then Just c else Nothing)
    let selected = [(k,s,op) | (k@(c,_),s,op) <- methods,c `elem` available]
        exceptional = if t==H.ConT ''IO then [| throws |] else [| [] |]
        extra = [[| joins |] | C.Bind `elem` available] ++
          [[| duplicates |] | C.Comonad `elem` available] ++
          [[| agreement $(key k) $op |] | (k@(c,_),Ap,op) <- selected,c `elem` [C.Applicative,C.Apply]] ++
          [[| applicationAgreement $(key m) $(key n) |] | (m@(C.Apply,_),Ap,_) <- selected,(n@(C.Applicative,_),Ap,_) <- selected] ++
          [[| choiceAgreement $(key m) $(key n) $exceptional |] | (m@(C.Alt,_),Choose,_) <- selected,(n@(C.Alternative,_),Choose,_) <- selected] ++
          [[| replaceZero throws $(key m) $(key n) |] | t==H.ConT ''IO,(m@(C.Alt,_),Choose,_) <- selected,(n@(C.Alternative,_),Zero,_) <- selected] ++
          [[| emptyAgreement $(key m) $(key n) |] | (m@(C.Plus,_),Zero,_) <- selected,(n@(C.Alternative,_),Zero,_) <- selected] ++
          [[| invariantZero $(key m) $(key n) |] | (m@(C.Plus,_),Zero,_) <- selected,(n,Reject,_) <- selected] ++
          [[| invariantChoice $(key m) $(key n) |] | (m@(C.Alt,_),Choose,_) <- selected,(n,Tagged,_) <- selected]
    [| dispatch $exceptional $(text name) $(H.sigE d [t| IO (Domain $(pure t)) |])
          $(H.listE (map filler selected)) $(H.listE extra) |]
  [| concat <$> sequence $(H.listE (map pure batches)) |]
  where
    methods = [(k,ty,H.varE n) | d<-D.declarations, m@(D.MethodDecl n _) <- D.methods d,
               let k=(D.classId d,D.methodLabel m), Just ty <- [shape k]]
    text v = [| T.pack $(H.stringE (T.unpack v)) |]
    key = text . label
    -- A zero is paired only with the choice from its own dictionary.
    owner c = text $ case [label k | (k@(a,_),s,_)<-methods,s `elem` [Choose,Tagged],
             a `elem` scope, not (any (shadows a) methods)] of
        [x] -> x
        [] -> ""
        _ -> error "Ambiguous choice"
      where
        scope = c:D.ancestors c
        shadows a ((b,_),s,_) = s `elem` [Choose,Tagged] && b `elem` scope && a `elem` D.ancestors b
    filler (k@(c,_),s,op) = case s of
      Point -> [| Unit $m $op |]
      Zero -> [| Empty $m $(owner c) $op |]
      Reject -> [| Empty $m $(owner c) (absurd <$> $op id) |]
      Choose -> [| Choice $m $op |]
      Tagged -> [| Choice $m (\x y -> either id id <$> $op x y) |]
      Ap -> [| Pairing $m (\x -> $op (fmap (,) x)) |]
      Lift -> [| Pairing $m ($op (,)) |]
      Pair -> [| Pairing $m $op |]
      where m=key k
