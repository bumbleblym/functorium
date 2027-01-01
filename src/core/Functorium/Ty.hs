{-# LANGUAGE DeriveDataTypeable #-}
{-# LANGUAGE DeriveTraversable, OverloadedStrings, PatternSynonyms #-}

-- | The syntax of operation signatures, independent of any coordinate chart.
module Functorium.Ty
  ( Name, mkName, singletonName, nameText
  , Variance, pattern Invariant, pattern Covariant, pattern Contravariant, pattern Phantom
  , subsumes, Kind (..), SubkindRule (..), subkindBy, subkind, Binder (..)
  , Tensor (..), Former (..), formerKind, Head (..), ClassId (..), classSpelling, Constructor (..), Role (..), rolesOf
  , Quantifier (..), FixedPoint (..), Constraint (..), Ty (..), quantifyTy
  , KindRule (..), KindError (..), inferKind, inferKindWith, kindOf
  , unit, tensor, fun, splitUniversal, renderTy, renderConstraint, renderContext
  ) where

import Data.Data (Data)
import Control.Monad (foldM)
import Data.Bifunctor (first)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Name (Name, mkName, singletonName, nameText)
import Functorium.Dual (Dual (..))
import Functorium.Universe (universe)
import Functorium.Variance

data Kind = Type | Arrow Variance Kind Kind deriving (Data, Eq, Ord, Show)
data Binder = Binder Name Kind deriving (Data, Eq, Ord, Show)

-- | Steffen, Polarized Higher-Order Subtyping, §4.4, p. 52.
data SubkindRule = KRefl | KSub deriving (Data, Eq, Ord, Show, Enum, Bounded)

-- | K-Refl compares identical kinds. K-Sub accepts every required input
-- and provides at least the required result and mapping capabilities.
subkindBy :: SubkindRule -> Kind -> Kind -> Bool
subkindBy KRefl a b = a == b
subkindBy KSub (Arrow v a b) (Arrow w c d) =
  subkind c a && subkind b d && subsumes v w
subkindBy KSub _ _ = False

-- | Either rule suffices. K-Refl also handles identical arrow kinds.
subkind :: Kind -> Kind -> Bool
subkind a b = any (\rule -> subkindBy rule a b) universe

data Tensor = Product | Sum deriving (Data, Eq, Ord, Show, Enum, Bounded)

instance Dual Tensor where
  dual Product = Sum
  dual Sum = Product

data Former = Unit Tensor | Tensor Tensor | Fun deriving (Data, Eq, Ord, Show)
-- A named type constructor has a stable identity distinct from any
-- variable, even when a local binder has the same printed name.
data Role = Nominal | Representational | PhantomRole deriving (Data, Eq, Ord, Show)
data Constructor = Constructor
  { constructorName :: Text
  , constructorKind :: Kind
  , constructorRoles :: [Role]
  } deriving (Data, Eq, Ord, Show)

-- A closed dictionary is identified by its defining module, occurrence
-- and unit. A public spelling may change without changing the dictionary.
-- Standalone signatures may also bind purely local class names.
data ClassId = DeclaredClass Text Text Text Name | LocalClass Name
  deriving (Data,Show)

classIdentity :: ClassId -> Either Name (Text,Text,Text)
classIdentity (DeclaredClass home base unitId _) = Right (home,base,unitId)
classIdentity (LocalClass n) = Left n

instance Eq ClassId where a == b = classIdentity a == classIdentity b
instance Ord ClassId where compare a b = compare (classIdentity a) (classIdentity b)

classSpelling :: ClassId -> Name
classSpelling (DeclaredClass _ _ _ n) = n
classSpelling (LocalClass n) = n

-- | A rigid dictionary index is scoped by its class, never a type
-- constructor looked up by a made-up spelling.
data Head = Var Name | Former Former | Con Constructor | ClassParameter ClassId Name
  deriving (Data, Eq, Ord, Show)

-- Unknown applications keep the existing assumption of iso transport.
-- Explicit nominal roles override it, including during factorisation.
rolesOf :: Head -> [Role]
rolesOf (Con c) = constructorRoles c ++ repeat Nominal
rolesOf _ = repeat Representational

data Quantifier = Universal | Existential deriving (Data, Eq, Ord, Show, Enum, Bounded)

instance Dual Quantifier where
  dual Universal = Existential
  dual Existential = Universal

data FixedPoint = Least | Greatest deriving (Data, Eq, Ord, Show, Enum, Bounded)

instance Dual FixedPoint where
  dual Least = Greatest
  dual Greatest = Least

-- | Class arguments are types in declaration order. Equalities may contain
-- type applications on either side, including associated type families.
data Constraint t = Class ClassId [t] | Equal t t deriving (Data, Eq, Ord, Show, Functor, Foldable, Traversable)

-- | A fixed point binds one recursive variable of kind Type.
-- Its interpretation requires a positive body (Pistone & Tranchini, §2).
data Ty
  = App Head [Ty]
  | Quant Quantifier [Binder] [Constraint Ty] Ty
  | Fix FixedPoint Name Ty
  deriving (Data, Eq, Ord, Show)

-- | An unqualified binder group.
quantifyTy :: Quantifier -> [Binder] -> Ty -> Ty
quantifyTy q bs = Quant q bs []

formerKind :: Former -> Kind
formerKind (Unit _) = Type
formerKind (Tensor _) = Arrow Covariant Type (Arrow Covariant Type Type)
formerKind Fun = Arrow Contravariant Type (Arrow Covariant Type Type)

-- | Steffen, Definition 5.16, pp. 69–70, specialised to our syntax.
-- The initial kinds of built-in formers are declarations.
data KindRule
  = DistinctBinders     -- ^ Local convention for a group of named binders.
  | KTVar               -- ^ K-TVar. Look up the nearest declaration.
  | KArrowEA            -- ^ K-Arrow-E-A. Check one argument by subkinding.
  | KQuant Quantifier   -- ^ K-All for universals, extended to existentials.
  | KClass               -- ^ Class arguments are well kinded.
  | KEqual               -- ^ The two sides have the same kind.
  | KFix FixedPoint     -- ^ Local rule for μ and ν. Check the body at Type.
  deriving (Data, Eq, Ord, Show)

data KindError
  = DuplicateBinder Name
  | UnboundName Name
  | ClassArity ClassId Int Int
  | UnknownClass ClassId
  | TooManyArguments Ty
  | KindMismatch Ty Kind Kind  -- ^ Ty, expected kind, actual kind.
  deriving (Data, Eq, Ord, Show)

-- | Each quantifier introduces a fresh scope. Local names can shadow
-- outer names, but must be distinct within a binder group.
kindOf :: [Binder] -> Ty -> Either KindError Kind
kindOf binders = first snd . inferKind binders

-- | Report the rule whose own premise failed. A nested rejection keeps
-- its original rule, even when encountered while checking an argument.
inferKind :: [Binder] -> Ty -> Either (KindRule, KindError) Kind
inferKind = inferKindWith Nothing

-- With a declaration environment require the right number and kinds
-- of arguments. A standalone open signature may mention unknown classes.
inferKindWith :: Maybe (Map.Map ClassId [Kind]) -> [Binder] -> Ty -> Either (KindRule, KindError) Kind
inferKindWith classes binders ty = do
  scope <- bindings binders
  infer scope ty
  where
    bindings = foldM bind Map.empty
    bind scope (Binder n k)
      | Map.member n scope = Left (DistinctBinders, DuplicateBinder n)
      | otherwise = Right (Map.insert n k scope)

    predicate scope (Class cls xs) = case classes of
      Nothing -> mapM_ (infer scope) xs
      Just table -> case Map.lookup cls table of
        Nothing -> Left (KClass, UnknownClass cls)
        Just ks | length ks /= length xs -> Left (KClass, ClassArity cls (length ks) (length xs))
                | otherwise -> sequence_ (zipWith (check KClass scope) xs ks)
    predicate scope (Equal a b) = do
      ka <- infer scope a
      kb <- infer scope b
      if ka == kb then Right () else Left (KEqual, KindMismatch b ka kb)

    infer scope (Quant q bs cs body) = do
      local <- bindings bs
      let inner = Map.union local scope
      mapM_ (predicate inner) cs
      check (KQuant q) inner body Type
      pure Type
    infer scope (Fix fp n body) = do
      check (KFix fp) (Map.insert n Type scope) body Type
      pure Type
    infer scope app@(App h args) = do
      k <- case h of
        Former f -> Right (formerKind f)
        Con c -> Right (constructorKind c)
        ClassParameter _ _ -> Right Type
        Var n -> maybe (Left (KTVar, UnboundName n)) Right (Map.lookup n scope)
      foldM apply k args
      where
        apply Type _ = Left (KArrowEA, TooManyArguments app)
        apply (Arrow _ expected result) arg = do
          check KArrowEA scope arg expected
          pure result

    check rule scope t expected = do
      actual <- infer scope t
      if subkind actual expected
        then Right ()
        else Left (rule, KindMismatch t expected actual)

unit :: Tensor -> Ty
unit t = App (Former (Unit t)) []

tensor :: Tensor -> Ty -> Ty -> Ty
tensor t x y = App (Former (Tensor t)) [x,y]

fun :: Ty -> Ty -> Ty
fun x y = App (Former Fun) [x,y]

-- | Inspect just the outer binder group, leaving nested scopes intact.
splitUniversal :: Ty -> ([Binder], Ty)
splitUniversal (Quant Universal bs [] body) = (bs,body)
splitUniversal (Quant Universal bs cs body) = (bs,Quant Universal [] cs body)
splitUniversal t = ([],t)

-- Haskell arrows associate to the right. Application binds more tightly.
data TyPrec = TopPrec | FunPrec | AppPrec deriving (Data, Eq, Ord)

renderHead :: Head -> Text
renderHead (Var n) = nameText n
renderHead (Con c) = constructorName c
renderHead (ClassParameter owner x) = nameText (classSpelling owner) <> "." <> nameText x
renderHead (Former (Unit Product)) = "()"
renderHead (Former (Unit Sum)) = "Void"
renderHead (Former (Tensor Product)) = "(,)"
renderHead (Former (Tensor Sum)) = "Either"
renderHead (Former Fun) = "(->)"

renderTy :: Ty -> Text
renderTy = render TopPrec

renderConstraint :: Constraint Ty -> Text
renderConstraint (Class cls xs) = T.unwords (nameText (classSpelling cls) : map (render AppPrec) xs)
renderConstraint (Equal a b) = render FunPrec a <> " ~ " <> render FunPrec b

renderContext :: [Text] -> Text
renderContext [] = ""
renderContext [c] = c <> " => "
renderContext cs = "(" <> T.intercalate ", " cs <> ") => "

render :: TyPrec -> Ty -> Text
render p (Quant _ [] [] body) = render p body
render p (Quant q bs cs body) = parens (p >= FunPrec) $
  (if null bs then "" else T.unwords (quantifier q : [nameText n | Binder n _ <- bs]) <> ". ")
  <> renderContext (map renderConstraint cs) <> render TopPrec body
render p (Fix fp n body) = parens (p >= FunPrec) (fixedPoint fp <> " " <> nameText n <> ". " <> render TopPrec body)
render _ (App (Con c) [x]) | constructorName c == "[]" = "[" <> render TopPrec x <> "]"
render _ (App (Former (Tensor Product)) [x,y]) =
  "(" <> render TopPrec x <> ", " <> render TopPrec y <> ")"
render p (App (Former Fun) [x,y]) =
  parens (p >= FunPrec) (render FunPrec x <> " -> " <> render TopPrec y)
render _ (App h []) = renderHead h
render p (App h args) = parens (p >= AppPrec) (T.unwords (renderHead h : map (render AppPrec) args))

quantifier :: Quantifier -> Text
quantifier Universal = "forall"
quantifier Existential = "exists"

fixedPoint :: FixedPoint -> Text
fixedPoint Least = "μ"
fixedPoint Greatest = "ν"

parens :: Bool -> Text -> Text
parens True s = "(" <> s <> ")"
parens False s = s
