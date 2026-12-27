{-# LANGUAGE DeriveDataTypeable #-}
-- Keep the generic traversals cheap to build. Other core modules
-- share GHC's interface cache, so retain their imported unfoldings
-- even when this module loads Data.Text first.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
{-# LANGUAGE GeneralizedNewtypeDeriving, DeriveFoldable, DeriveFunctor, DeriveGeneric, DeriveTraversable #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Value-level laws. The reference parameter lets resolution preserve syntax.
module Functorium.Law.Syntax
  ( LawF (..), Conclusion (..), LawSetId (..), Premise (..), Expr (..), Pattern (..), ReferenceTo (..), Specialisation (..)
  , Associativity (..), Operator (..), spelling, inversePair
  , checkBindings, renderExpr, renderLaw, lawParts, Grouping (..), lawPartsWith
  ) where

import Control.Monad (foldM, unless, when)
import Data.Data (Data, showConstr, toConstr)
import Data.Ord (comparing)
import Data.Char (isAlphaNum, isLower)
import Data.Foldable (fold, toList)
import Data.List (inits, intersperse, tails)
import Numeric.Natural (Natural)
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

data LawSetId = ApplicativeTransformation | ApplyTransformation | ExternalSet Text
  deriving (Eq, Data, Generic)

instance Show LawSetId where
  show (ExternalSet t) = Text.unpack t
  show k = showConstr (toConstr k)

instance Ord LawSetId where compare = comparing show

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
  | Natural Natural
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

newtype Specialisation = Specialisation Text deriving (Eq, Ord, Show)

-- | Distinct namespaces for declarations, the guide and local definitions.
-- The evidence library supplies the origin of each quoted name.
data ReferenceTo cls origin
  = MethodRef cls Text
  | Specialised cls Text Specialisation
  | PresentationRef cls Text
  | Builtin Text origin
  | Local Text
  deriving (Eq, Ord, Show)

spelling :: ReferenceTo cls origin -> Text
spelling (MethodRef _ n) = n
spelling (Specialised _ n (Specialisation t)) = t <> "." <> n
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
        go _ (Natural _) = Right Set.empty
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

-- The text and the browser's reference spans come from one traversal.
-- A tuple's comma is the visible occurrence of its constructor.
newtype Doc r = Doc { parts :: [(Text,Maybe r)] }
  deriving (Semigroup,Monoid)

plain :: Text -> Doc r
plain t = Doc [(t,Nothing)]

instance IsString (Doc r) where fromString = plain . Text.pack

mention :: r -> Text -> Doc r
mention r t = Doc [(t,Just r)]

textOf :: Doc r -> Text
textOf = foldMap fst . parts

separate :: Doc r -> [Doc r] -> Doc r
separate sep = mconcat . intersperse sep

renderExpr :: (Eq cls, Eq origin) => ReferenceTo cls origin -> ReferenceTo cls origin
           -> (ReferenceTo cls origin -> Maybe Operator) -> Expr (ReferenceTo cls origin) -> Text
renderExpr pair minus fixity = textOf . pretty DisplayGroups pair minus fixity []

-- The same traversal gives the displayed law, the delimiters required
-- by fixity and the boundaries of every groupable subexpression.
data Grouping = DisplayGroups | RequiredGroups | AllGroups deriving (Eq, Show)

pretty :: (Eq cls, Eq origin) => Grouping -> ReferenceTo cls origin -> ReferenceTo cls origin
       -> (ReferenceTo cls origin -> Maybe Operator)
       -> [Expr (ReferenceTo cls origin)] -> Expr (ReferenceTo cls origin) -> Doc (ReferenceTo cls origin)
pretty mode pair minus fixity peers = render peers Nothing
  where
    parens t = "(" <> t <> ")"
    application = Operator 10 AssociatesLeft
    named r = mention r (spelling r)
    operand op side final = render [] (Just (op,side,final))
    standalone = render [] Nothing
    needs Nothing _ = False
    needs (Just (Operator p a,side,_)) (Operator q b) =
      q < p || (p == q && (a /= side || b /= side))
    wrap ctx op = if needs ctx op then parens else id
    -- A lambda extends to the next delimiter. Only a final right
    -- operand of an infix operator may drop its own parentheses.
    finalHere Nothing = True
    finalHere (Just (_,_,final)) = final
    bareLambda (Just (op,AssociatesRight,True)) = mode == RequiredGroups && op /= application
    bareLambda _ = False
    nested r (Lambda _ b) = nested r b
    nested r (Ref s :@ _ :@ _) = r == s
    nested _ _ = False
    faces r side (Ref s :@ x :@ y) = s == r && nested r (if side == AssociatesLeft then y else x)
    faces _ _ _ = False
    render others ctx t = (if mode == AllGroups then parens else id) (node others ctx t)
    node _ _ (Variable n) = plain n
    node _ _ (Natural n) = plain (Text.pack (show n))
    node _ _ (Ref r) | Just _ <- fixity r = parens (named r)
                     | otherwise = named r
    node _ _ (Ref r :@ x :@ y) | r == pair =
      parens (standalone x <> mention r "," <> " " <> standalone y)
    node others ctx (Ref r :@ x :@ y) | Just op <- fixity r =
      wrap ctx op (child op AssociatesLeft x <> " " <> named r <> " " <> child op AssociatesRight y)
      where
        -- Opposite nestings get extra display grouping only at the root.
        child op' side t
          | mode == DisplayGroups && nested r t && any (faces r side) others = parens (standalone t)
          | otherwise = operand op' side (side == AssociatesRight && (finalHere ctx || needs ctx op')) t
    node _ _ (Ref r :@ x)
      | Just op <- fixity r = parens (operand op AssociatesLeft False x <> " " <> named r)
    node _ ctx (f :@ x) = wrap ctx application $
      operand application AssociatesLeft False f <> " " <> operand application AssociatesRight False x
    node _ _ (Lambda (Parameter v :| []) (Ref r :@ Variable u :@ x))
      | v == u, Just op <- fixity r, r /= minus, not (uses v x) =
          parens (named r <> " " <> operand op AssociatesRight True x)
    node _ ctx (Lambda ps x) = (if bareLambda ctx then id else wrap ctx (Operator (-1) NonAssociative)) $
      "\\" <> space <> separate " " (map binder (toList ps)) <> " -> " <> standalone x
      where space = case ps of Lazy{} :| _ -> " "; _ -> ""
    uses n (Variable v) = v == n
    uses _ (Natural _) = False
    uses _ (Ref _) = False
    uses n (f :@ x) = uses n f || uses n x
    uses n (Lambda ps x) = n `notElem` concatMap parameters ps && uses n x
    binder (Parameter n) = plain n
    binder Wildcard = "_"
    binder (Lazy p) = "~" <> binder p
    binder (Match r [p,q]) | r == pair = parens (binder p <> mention r "," <> " " <> binder q)
    binder (Match r []) = standalone (Ref r)
    binder (Match r ps) = parens (separate " " (standalone (Ref r) : map binder ps))

renderLaw :: (Eq cls, Eq origin) => ReferenceTo cls origin -> ReferenceTo cls origin
          -> (ReferenceTo cls origin -> Maybe Operator) -> LawF (ReferenceTo cls origin) -> Text
renderLaw pair minus fixity = foldMap fst . lawParts pair minus fixity

lawParts :: (Eq cls, Eq origin) => ReferenceTo cls origin -> ReferenceTo cls origin
         -> (ReferenceTo cls origin -> Maybe Operator) -> LawF (ReferenceTo cls origin)
         -> [(Text,Maybe (ReferenceTo cls origin))]
lawParts = lawPartsWith DisplayGroups

lawPartsWith :: (Eq cls, Eq origin) => Grouping -> ReferenceTo cls origin -> ReferenceTo cls origin
             -> (ReferenceTo cls origin -> Maybe Operator) -> LawF (ReferenceTo cls origin)
             -> [(Text,Maybe (ReferenceTo cls origin))]
lawPartsWith mode pair minus fixity law = parts $ foldMap context (premises law) <>
  separate " = " [pretty mode pair minus fixity (before ++ after) side
                 | (before,side:after) <- zip (inits sides) (tails sides)]
  where
    sides = toList (expressions law)
    render = pretty mode pair minus fixity []
    context (ForAll _) = mempty
    context (Define n x) = "let " <> plain n <> " = " <> render x <> " in\n"
    context (Assuming x y) = render x <> " = " <> render y <> "  ⇒  "
    context (Strict x) = "strict " <> render x <> "  ⇒  "
    context (Transformation key x) = render x <> " is an " <> plain (Text.pack (show key)) <> "  ⇒  "
