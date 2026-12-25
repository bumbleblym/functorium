-- Keep the generic traversals cheap to build. Other core modules
-- share GHC's interface cache, so retain their imported unfoldings
-- even when this module loads Data.Text first.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
{-# LANGUAGE DeriveFoldable, DeriveFunctor, DeriveGeneric, DeriveTraversable #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Value-level laws. The reference parameter lets resolution preserve syntax.
module Functorium.Law.Syntax
  ( LawF (..), Premise (..), Expr (..), Pattern (..), ReferenceTo (..)
  , Associativity (..), Operator (..), spelling, inversePair
  , checkBindings, renderExpr, renderLaw
  ) where

import Control.Monad (foldM, unless, when)
import Data.Char (isAlphaNum, isLower)
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty (..))
import qualified Data.Set as Set
import Data.String (IsString (..))
import Data.Text (Text)
import qualified Data.Text as Text
import GHC.Generics (Generic)

-- | Adjacent expressions are equated under all the given premises.
data LawF ref = Law
  { name :: Text
  , premises :: [Premise ref]
  , expressions :: NonEmpty (Expr ref)
  } deriving (Eq, Show, Functor, Foldable, Traversable)

-- | Premises are scoped left to right. Definitions are non-recursive.
data Premise ref
  = ForAll (NonEmpty Text)
  | Define Text (Expr ref)
  | Assuming (Expr ref) (Expr ref)
  | Strict (Expr ref)
  | Transformation ref (Expr ref)
  deriving (Eq, Show, Functor, Foldable, Traversable, Generic)

infixl 9 :@
-- | Both operators and ordinary functions use the same application node.
data Expr ref
  = Variable Text
  | Ref ref
  | Expr ref :@ Expr ref
  | Lambda (NonEmpty (Pattern ref)) (Expr ref)
  deriving (Eq, Show, Functor, Foldable, Traversable, Generic)

-- | A constructor match carries its own resolved reference.
data Pattern ref
  = Parameter Text | Wildcard | Lazy (Pattern ref) | Match ref [Pattern ref]
  deriving (Eq, Show, Functor, Foldable, Traversable, Generic)

instance IsString (Expr ref) where fromString = Variable . Text.pack
instance IsString (Pattern ref) where fromString = Parameter . Text.pack

-- | Distinct namespaces for declarations, the guide and local definitions.
-- The evidence library supplies the origin of each quoted name.
data ReferenceTo cls origin
  = MethodRef cls Text
  | PresentationRef cls Text
  | ClassRef cls Text
  | Builtin Text origin
  | Local Text
  deriving (Eq, Show)

spelling :: ReferenceTo cls origin -> Text
spelling (MethodRef _ n) = n
spelling (PresentationRef _ n) = n
spelling (ClassRef _ n) = n
spelling (Builtin n _) = n
spelling (Local n) = n

-- | Only unconditional function composition can witness an inverse.
inversePair :: LawF (ReferenceTo cls origin) -> Maybe (ReferenceTo cls origin, ReferenceTo cls origin)
inversePair (Law _ [] ((Ref (Builtin "." _) :@ Ref f :@ Ref g) :| [Ref (Builtin "id" _)])) = Just (f,g)
inversePair _ = Nothing

parameters :: Pattern ref -> [Text]
parameters (Parameter n) = [n]
parameters Wildcard = []
parameters (Lazy p) = parameters p
parameters (Match _ ps) = concatMap parameters ps

-- | Check scope in the premises, bodies and nested patterns.
checkBindings :: (origin -> Bool) -> LawF (ReferenceTo cls origin) -> Either Text ()
checkBindings isConstructor law = do
  scope <- foldM premise (Set.empty, Set.empty) (premises law)
  mapM_ (term scope) (expressions law)
  where
    bind (vs,ds) n = do
      case Text.uncons n of
        Just (h,rest) | isLower h && Text.all (\c -> isAlphaNum c || c == '_' || c == '\'') rest -> pure ()
        _ -> Left ("Invalid binder " <> n)
      when (Set.member n vs || Set.member n ds) (Left ("Duplicate binder " <> n))
      pure (Set.insert n vs,ds)
    premise scope (ForAll ns) = foldM bind scope ns
    premise scope@(vs,ds) (Define n body) = do
      term scope body
      _ <- bind scope n
      pure (vs,Set.insert n ds)
    premise scope (Assuming x y) = term scope x >> term scope y >> pure scope
    premise scope (Strict x) = scope <$ term scope x
    premise scope (Transformation ClassRef{} x) = scope <$ term scope x
    premise _ (Transformation _ _) = Left "Transformation requires a class"
    term (vs,_) (Variable n) = unless (Set.member n vs) (Left ("Unbound variable " <> n))
    term (_,ds) (Ref (Local n)) = unless (Set.member n ds) (Left ("Undefined local " <> n))
    term _ (Ref ClassRef{}) = Left "Class used as a value"
    term _ (Ref _) = Right ()
    term scope (f :@ x) = term scope f >> term scope x
    term scope (Lambda ps x) = do
      mapM_ patternRefs ps
      foldM bind scope (concatMap parameters ps) >>= flip term x
    patternRefs (Lazy p) = patternRefs p
    patternRefs (Match (Builtin _ origin) ps) | isConstructor origin = mapM_ patternRefs ps
    patternRefs Match{} = Left "Pattern requires a constructor"
    patternRefs _ = Right ()

data Associativity = AssociatesLeft | AssociatesRight | NonAssociative deriving (Eq, Show)
data Operator = Operator Int Associativity deriving (Eq, Show)

-- | Parentheses follow the two adjacent fixities. Equal precedence is safe
-- only when both operators associate towards the nested operand.
renderExpr :: (ReferenceTo cls origin -> Maybe Operator) -> Expr (ReferenceTo cls origin) -> Text
renderExpr fixity = render Nothing
  where
    parens t = "(" <> t <> ")"
    application = Operator 10 AssociatesLeft
    operand op side = render (Just (op,side))
    wrap Nothing _ = id
    wrap (Just (Operator p a,side)) (Operator q b)
      | q > p || (p == q && a == side && b == side) = id
      | otherwise = parens
    render _ (Variable n) = n
    render _ (Ref r) | Just _ <- fixity r = parens (spelling r)
                     | otherwise = spelling r
    render _ (Ref (Builtin "(,)" _) :@ x :@ y) = parens (render Nothing x <> ", " <> render Nothing y)
    render ctx (Ref r :@ x :@ y)
      | Just op <- fixity r = wrap ctx op $
          operand op AssociatesLeft x <> " " <> spelling r <> " " <> operand op AssociatesRight y
    render _ (Ref r :@ x)
      | Just op <- fixity r = parens (operand op AssociatesLeft x <> " " <> spelling r)
    render ctx (f :@ x) = wrap ctx application $
      operand application AssociatesLeft f <> " " <> operand application AssociatesRight x
    render _ (Lambda (Parameter v :| []) (Ref r :@ Variable u :@ x))
      | v == u, Just op <- fixity r, spelling r /= "-", not (uses v x) =
          parens (spelling r <> " " <> operand op AssociatesRight x)
    render ctx (Lambda ps x) = wrap ctx (Operator (-1) NonAssociative) $
      "\\" <> space <> Text.unwords args <> " -> " <> render Nothing x
      where
        args = map binder (toList ps)
        space = case ps of Lazy{} :| _ -> " "; _ -> ""
    uses n (Variable v) = v == n
    uses _ (Ref _) = False
    uses n (f :@ x) = uses n f || uses n x
    uses n (Lambda ps x) = n `notElem` concatMap parameters ps && uses n x
    binder (Parameter n) = n
    binder Wildcard = "_"
    binder (Lazy p) = "~" <> binder p
    binder (Match (Builtin "(,)" _) [p,q]) = parens (binder p <> ", " <> binder q)
    binder (Match r []) = render Nothing (Ref r)
    binder (Match r ps) = parens (Text.unwords (render Nothing (Ref r) : map binder ps))

renderLaw :: (ReferenceTo cls origin -> Maybe Operator) -> LawF (ReferenceTo cls origin) -> Text
renderLaw fixity law = foldMap context (premises law) <>
  Text.intercalate " = " (map render (toList (expressions law)))
  where
    render = renderExpr fixity
    context (ForAll _) = ""
    context (Define n x) = "let " <> n <> " = " <> render x <> " in\n"
    context (Assuming x y) = render x <> " = " <> render y <> "  ⇒  "
    context (Strict x) = "strict " <> render x <> "  ⇒  "
    context (Transformation cls x) = "for " <> spelling cls <> " transformations " <> render x <> "\n"
