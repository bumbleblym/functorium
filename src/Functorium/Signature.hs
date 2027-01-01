{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}

-- | A portable operation type. Outer binder order is canonical in the
-- signature index. Presentation choices never participate in equality.
module Functorium.Signature (Signature, signatureTerm, effectOf) where

import Data.Aeson
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Functorium.Declarations as D
import qualified Functorium.Identifiers as C
import qualified Functorium.Ty as T
import GHC.Generics (Generic)

data Signature = Signature { binders :: [(Text,Value)], context :: [Predicate], body :: Value }
  deriving (Eq,Ord,Show,Generic)
instance ToJSON Signature
instance FromJSON Signature

data Predicate = Requires C.ClassId [Value] | Equals Value Value
  deriving (Eq,Ord,Show,Generic)
instance ToJSON Predicate
instance FromJSON Predicate

-- Vary only the class at the effect. In particular, constraints at
-- another parameter or with additional premises cannot fill this slot.
effectOf :: Signature -> Signature -> Maybe Text
effectOf (Signature _ [Requires _ xs] a) (Signature _ [Requires c ys] b)
  | xs == ys && a == b = Just (D.classLabel c)
effectOf _ _ = Nothing

identity :: T.Name -> C.ClassId
identity n = case D.identifyCondition (D.publicPredicate (T.Class n [])) of
  D.Dictionary c _ -> c
  D.Equality{} -> error "Expected a class predicate"

-- Each constructor has its own tag, irrespective of how a printer
-- abbreviates a type application, a fixed point or a nested binder.
signatureTerm :: T.Ty -> Signature
signatureTerm (T.Quant T.Universal bs cs t) = Signature (map binder bs) (map predicate cs) (term t)
signatureTerm t = Signature [] [] (term t)

binder :: T.Binder -> (Text,Value)
binder (T.Binder n k) = (T.nameText n,kind k)
  where
    kind T.Type = String "Type"
    kind (T.Arrow v a b) = toJSON (show v,kind a,kind b)

predicate :: T.Constraint T.Ty -> Predicate
predicate (T.Class c xs) = Requires (identity c) (map term xs)
predicate (T.Equal a b) = Equals (term a) (term b)

term :: T.Ty -> Value
term (T.App h xs) = object ["head" .= symbol h, "args" .= map term xs]
  where
    symbol (T.Var n) = object ["variable" .= T.nameText n]
    symbol (T.Former f) = object ["former" .= show f]
    symbol (T.ClassParameter c n) = object ["class" .= identity c,"parameter" .= T.nameText n]
    symbol (T.Con c) =
      let label = case D.publicArgument (T.App (T.Con c) []) of
            T.App (T.Con p) [] -> T.constructorName p
            _ -> T.constructorName c
          (prefix,name) = Text.breakOnEnd "." label
      in object (["constructor" .= name] ++ ["module" .= Text.dropEnd 1 prefix | not (Text.null prefix)])
term (T.Quant q bs cs t) = object ["quantifier" .= show q,"binders" .= map binder bs,
                                    "context" .= map predicate cs,"body" .= term t]
term (T.Fix k n t) = object ["fixedPoint" .= show k, "variable" .= T.nameText n, "body" .= term t]
