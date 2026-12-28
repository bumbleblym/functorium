{-# LANGUAGE DeriveGeneric, TemplateHaskell, RankNTypes, OverloadedStrings, ScopedTypeVariables #-}
-- | Reify the applications, including methods whose dictionaries use
-- different names. All predicates come from the checked book terms.
module Functorium.SlotTrials (compileTrials, Trial(..), shape, Shape(..), label) where

import Control.Exception (ErrorCall, evaluate, try)
import Data.Aeson (FromJSON,ToJSON)
import GHC.Generics (Generic)
import Data.Functor.Identity (Identity(..))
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
-- One representative per operation type, not per package or filler.
shape :: S.Method -> Maybe Shape
shape (c,_) | C.Contravariant `elem` (c:D.ancestors c) = Nothing
shape k = lookup (S.signatures M.! k) [(S.signatures M.! p,s) | (p,s)<-
  [((C.Zip,"zip"),Pair),((C.Apply,"liftF2"),Lift),((C.Apply,"<.>"),Ap),
   ((C.Applicative,"pure"),Point),((C.Alt,"<!>"),Choose),((C.Inalt,"swerved"),Tagged),
   ((C.Plus,"zero"),Zero),((C.Inplus,"reject"),Reject)]]

label :: S.Method -> Text
label (c,m) = D.classLabel c <> "." <> m

data Trial = Trial [Text] Text LawRef Text Int (Maybe Text) deriving Generic
instance ToJSON Trial
instance FromJSON Trial
data Domain f = Domain Text [f Bool] (forall a. Eq a => f a -> f a -> Bool)
bits :: [Bool]
bits = [False,True]
lists :: Domain []
lists = Domain "[] · lengths 0–2, Boolean payloads, first 8 outputs"
  ([]:map (:[]) bits ++ [[x,y] | x<-bits,y<-bits]) (\x y -> take 8 x == take 8 y)

optional :: Domain Maybe
optional = Domain "Maybe · all Boolean payloads" (Nothing:map Just bits) (==)

one :: Domain Identity
one = Domain "Identity · all Boolean payloads" (map Identity bits) (==)

run :: (Show x,Eq a) => [Text] -> Domain f -> [x] -> (x -> Sides f (f a)) -> IO Trial
run ms (Domain domain _ equal) xs test = case rows of
  (ref,_,_):_ -> do
    -- Partial upstream methods can throw even on total arguments.
    -- Count those inputs as differences and keep the offending input.
    results <- traverse (\(_,x,e) -> (,) x <$> (try (evaluate e) :: IO (Either ErrorCall Bool))) rows
    pure $ Trial ms domain ref (if "[]" `T.isPrefixOf` domain then "Sampled" else "Checked")
                    (length results) (first [(x,r) | (x,r) <- results, not (either (const False) id r)])
  _ -> error "Empty filler test"
  where
    rows = [(ref,x,equal a b) | x<-xs,let Sides ref _ a b=test x]
    first [] = Nothing
    first ((x,r):_) = Just (T.pack (show x) <> either (const " (exception)") (const "") r)

maps :: [(Bool,Bool)]
maps = (,) <$> bits <*> bits
fn :: (a,a) -> Bool -> a
fn (a,b) x = if x then b else a

pairing :: (Functor f,Show (f Bool)) => Text -> Domain f -> (forall a b. f a -> f b -> f (a,b)) -> [IO Trial]
pairing m d@(Domain _ xs _) p =
  [run [m] d [(x,y,f,g) | x<-xs,y<-xs,f<-maps,g<-maps]
     (\(x,y,f,g) -> B.observe_Product_Naturality p (fn f) (fn g) x y),
   run [m] d xs (B.observe_ZipPair_Diagonal p)]

point :: Functor f => Text -> Domain f -> (forall a. a -> f a) -> [IO Trial]
point m d p = [run [m] d [(x,f) | x<-bits,f<-maps] (\(x,f) -> B.observe_Point_Naturality p (fn f) x)]

zero :: Functor f => Text -> Domain f -> (forall a. f a) -> [IO Trial]
zero m d p = [run [m] d maps (B.observe_Zero_Naturality p . fn)]

choice :: (Functor f,Show (f Bool)) => Text -> Domain f -> (forall a. f a -> f a -> f a) -> [IO Trial]
choice m d@(Domain _ xs _) p = [run [m] d [(x,y,f) | x<-xs,y<-xs,f<-maps]
  (\(x,y,f) -> B.observe_Sum_Naturality p (fn f) x y)]

units :: (Functor f,Show (f Bool)) => Text -> Text -> Domain f -> (f Bool -> f Bool -> f Bool) -> f Bool -> [IO Trial]
units m n d@(Domain _ xs _) p z = [run [m,n] d xs (B.observe_Sum_LeftUnit p z),
                                    run [m,n] d xs (B.observe_Sum_RightUnit p z)]

compileTrials :: H.ExpQ
compileTrials = [| concat $(H.listE tests) |]
  where
    methods = [(k,ty,H.varE n) | d<-D.declarations, m@(D.MethodDecl n _) <- D.methods d,
               let k=(D.classId d,D.methodLabel m), Just ty <- [shape k]]
    has c h = any ((==[h]) . D.headLabel) (D.instanceDecls (D.declaration c))
    -- Pick the most specific choice in the unit's own dictionary.
    -- Matching argument types alone would mix Plus.zero with (<|>).
    own c = [(k,adapt t op) | (k@(a,_),t,op)<-methods,t `elem` [Choose,Tagged],
             a `elem` scope, not (any (\(b,s,_) -> s `elem` [Choose,Tagged] && fst b `elem` scope &&
                            a `elem` D.ancestors (fst b)) methods)]
      where scope = c:D.ancestors c
    adapt Tagged op = [| \x y -> either id id <$> $op x y |]
    adapt Reject op = [| absurd <$> $op id |]
    adapt Ap op = [| \x -> $op (fmap (,) x) |]
    adapt Lift op = [| $op (,) |]
    adapt _ op = op
    key k = [| T.pack $(H.stringE (T.unpack (label k))) |]
    tests = [test | (k@(c,_),t,op)<-methods,
      (h,d)<-[("[]",[| lists |]),("Maybe",[| optional |]),("Identity",[| one |])],has c h,
      let v=adapt t op; m=key k,
      test <- case t of
        Point -> [[| point $m $d $v |]]
        _ | t `elem` [Zero,Reject] -> [| zero $m $d $v |] :
                [[| units $(key j) $m $d $other $v |] | (j,other)<-own c]
          | t `elem` [Choose,Tagged] -> [[| choice $m $d $v |]]
          | otherwise -> [[| pairing $m $d $v |]]]
