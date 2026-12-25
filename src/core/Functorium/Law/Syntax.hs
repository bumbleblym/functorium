-- Keep the generic traversals cheap to build. Other core modules
-- share GHC's interface cache, so retain their imported unfoldings
-- even when this module loads Data.Text first.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
{-# LANGUAGE DeriveFoldable, DeriveFunctor, DeriveGeneric, DeriveTraversable #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Value-level laws. The reference parameter lets resolution preserve syntax.
module Functorium.Law.Syntax
  ( LawF (..), Conclusion (..), LawSetId (..), Premise (..), Expr (..), Pattern (..), ReferenceTo (..)
  , Associativity (..), Operator (..), spelling, inversePair
  , checkBindings, renderExpr, renderLaw
  ) where

import Control.Monad (foldM, unless, when)
import Data.Char (isAlphaNum, isLower)
import Data.Foldable (fold, toList)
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
  , expressions :: Conclusion (Expr ref)
  } deriving (Eq, Show, Functor, Foldable, Traversable)

-- | A chain of equations must have at least two sides.
data Conclusion a = Conclusion a a [a]
  deriving (Eq, Show, Functor, Foldable, Traversable)

data LawSetId = ApplicativeTransformation | ApplyTransformation
  deriving (Eq, Ord, Show, Enum, Bounded, Generic)

-- | Premises are scoped left to right. Definitions are non-recursive.
data Premise ref
  = ForAll (NonEmpty Text)
  | Define Text (Expr ref)
  | Assuming (Expr ref) (Expr ref)
  | Strict (Expr ref)
  | Transformation LawSetId (Expr ref)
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
  | Builtin Text origin
  | Local Text
  deriving (Eq, Show)

spelling :: ReferenceTo cls origin -> Text
spelling (MethodRef _ n) = n
spelling (PresentationRef _ n) = n
spelling (Builtin n _) = n
spelling (Local n) = n

-- | Only unconditional function composition can witness an inverse.
inversePair :: Eq ref => ref -> ref -> LawF ref -> Maybe (ref,ref)
inversePair compose identity (Law _ [] (Conclusion (Ref dot :@ Ref f :@ Ref g) (Ref i) []))
  | dot == compose && i == identity = Just (f,g)
inversePair _ _ _ = Nothing

parameters :: Pattern ref -> [Text]
parameters (Parameter n) = [n]
parameters Wildcard = []
parameters (Lazy p) = parameters p
parameters (Match _ ps) = concatMap parameters ps

-- | Check scope in the premises, bodies and nested patterns.
checkBindings :: (origin -> Maybe Int) -> LawF (ReferenceTo cls origin) -> Either Text ()
checkBindings arity law = do
  (scope@(vs,ds),used) <- foldM premise ((Set.empty, Set.empty),Set.empty) (premises law)
  conclusion <- traverse (term scope) (expressions law)
  requireUsed (vs <> ds) (used <> fold conclusion)
  where
    requireUsed names used = case Set.lookupMin (names `Set.difference` used) of
      Just n -> Left ("Unused binder " <> n)
      Nothing -> Right ()
    bind (vs,ds) n = do
      case Text.uncons n of
        Just (h,rest) | isLower h && Text.all (\c -> isAlphaNum c || c == '_' || c == '\'') rest -> pure ()
        _ -> Left ("Invalid binder " <> n)
      when (Set.member n vs || Set.member n ds) (Left ("Duplicate binder " <> n))
      pure (Set.insert n vs,ds)
    premise (scope,used) (ForAll ns) = do
      next <- foldM bind scope ns
      pure (next,used)
    premise (scope@(vs,ds),used) (Define n body) = do
      more <- term scope body
      _ <- bind scope n
      pure ((vs,Set.insert n ds),used <> more)
    premise (scope,used) p = do
      more <- case p of
        Assuming x y -> (<>) <$> term scope x <*> term scope y
        Strict x -> term scope x
        Transformation _ x -> term scope x
      pure (scope,used <> more)
    use bound msg n = Set.singleton n <$ unless (Set.member n bound) (Left (msg <> n))
    term scope = go 0
      where
        go _ (Variable n) = use (fst scope) "Unbound variable " n
        go _ (Ref (Local n)) = use (snd scope) "Undefined local " n
        go count (Ref (Builtin n origin))
          | Just k <- arity origin, count > k = Left ("Too many arguments to " <> n)
        go _ (Ref _) = Right Set.empty
        go count (f :@ x) = (<>) <$> go (count+1) f <*> go 0 x
        go _ (Lambda ps x) = do
          mapM_ patternRefs ps
          let names = concatMap parameters ps
              bound = Set.fromList names
          used <- foldM bind scope names >>= flip term x
          requireUsed bound used
          pure (used `Set.difference` bound)
    patternRefs (Lazy p) = patternRefs p
    patternRefs (Match (Builtin n origin) ps) = do
      unless (arity origin == Just (length ps)) (Left ("Invalid constructor pattern " <> n))
      mapM_ patternRefs ps
    patternRefs Match{} = Left "Pattern requires a constructor"
    patternRefs _ = Right ()

data Associativity = AssociatesLeft | AssociatesRight | NonAssociative deriving (Eq, Show)
data Operator = Operator Int Associativity deriving (Eq, Show)

-- | Ordinary expressions use the minimum grouping allowed by the two
-- adjacent fixities. A conclusion may also contrast two associations.
renderExpr :: (Eq cls, Eq origin) => ReferenceTo cls origin -> ReferenceTo cls origin
           -> (ReferenceTo cls origin -> Maybe Operator) -> Expr (ReferenceTo cls origin) -> Text
renderExpr pair minus fixity = pretty pair minus fixity (const False)

pretty :: (Eq cls, Eq origin) => ReferenceTo cls origin -> ReferenceTo cls origin
       -> (ReferenceTo cls origin -> Maybe Operator) -> (ReferenceTo cls origin -> Bool)
       -> Expr (ReferenceTo cls origin) -> Text
pretty pair minus fixity contrasted = render Nothing
  where
    parens t = "(" <> t <> ")"
    application = Operator 10 AssociatesLeft
    operand parent op side = render (Just (parent,op,side))
    wrap Nothing _ _ = id
    wrap (Just (parent,Operator p a,side)) child (Operator q b)
      | Just r <- parent, child == Just r, contrasted r = parens
      | q > p || (p == q && a == side && b == side) = id
      | otherwise = parens
    render _ (Variable n) = n
    render _ (Ref r) | Just _ <- fixity r = parens (spelling r)
                     | otherwise = spelling r
    render _ (Ref r :@ x :@ y) | r == pair = parens (render Nothing x <> ", " <> render Nothing y)
    render ctx (Ref r :@ x :@ y)
      | Just op <- fixity r = wrap ctx (Just r) op $
          operand (Just r) op AssociatesLeft x <> " " <> spelling r <> " " <> operand (Just r) op AssociatesRight y
    render _ (Ref r :@ x)
      | Just op <- fixity r = parens (operand (Just r) op AssociatesLeft x <> " " <> spelling r)
    render ctx (f :@ x) = wrap ctx Nothing application $
      operand Nothing application AssociatesLeft f <> " " <> operand Nothing application AssociatesRight x
    render _ (Lambda (Parameter v :| []) (Ref r :@ Variable u :@ x))
      | v == u, Just op <- fixity r, r /= minus, not (uses v x) =
          parens (spelling r <> " " <> operand (Just r) op AssociatesRight x)
    render ctx (Lambda ps x) = wrap ctx Nothing (Operator (-1) NonAssociative) $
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
    binder (Match r [p,q]) | r == pair = parens (binder p <> ", " <> binder q)
    binder (Match r []) = render Nothing (Ref r)
    binder (Match r ps) = parens (Text.unwords (render Nothing (Ref r) : map binder ps))

-- Look only for direct operand edges, by identity, in this conclusion.
-- Premises and other operators cannot trigger extra parentheses.
renderLaw :: (Eq cls, Eq origin) => ReferenceTo cls origin -> ReferenceTo cls origin
          -> (ReferenceTo cls origin -> Maybe Operator) -> LawF (ReferenceTo cls origin) -> Text
renderLaw pair minus fixity law = foldMap context (premises law) <>
  Text.intercalate " = " (map (pretty pair minus fixity contrasted) sides)
  where
    sides = toList (expressions law)
    edges = concatMap nesting sides
    contrasted op = (op,AssociatesLeft) `elem` edges && (op,AssociatesRight) `elem` edges
    nesting (Ref op :@ x :@ y) =
      [(op,side) | (side,Ref child :@ _ :@ _) <- [(AssociatesLeft,x),(AssociatesRight,y)],
                   child == op, Just _ <- [fixity op]] ++ nesting x ++ nesting y
    nesting (f :@ x) = nesting f ++ nesting x
    nesting (Lambda _ x) = nesting x
    nesting _ = []
    render = renderExpr pair minus fixity
    context (ForAll _) = ""
    context (Define n x) = "let " <> n <> " = " <> render x <> " in\n"
    context (Assuming x y) = render x <> " = " <> render y <> "  ⇒  "
    context (Strict x) = "strict " <> render x <> "  ⇒  "
    context (Transformation key x) = render x <> " is an " <> Text.pack (show key) <> "  ⇒  "
