{-# LANGUAGE OverloadedStrings #-}

-- | One declaration per public class. Method signatures bind only
-- method-local variables. Superclass arguments share the class scope.
module Functorium.Declarations.Table
  ( ClassDecl (..), Super (..), MethodDecl (..), Versions (..), declarationsFor ) where

import Data.Text (Text)
import qualified Functorium.Model as C
import Functorium.Term
import Functorium.Constructors (known)

data ClassDecl = Decl
  { classId :: C.ClassId
  , classPackage :: C.Package
  , classModule :: Text
  , parameters :: [Binder]
  , parents :: [Super]
  , dependencies :: [(Text,Text)]
  , methods :: [MethodDecl]
  } deriving (Eq,Show)

-- A quantified constraint has its own local binders, e.g. Functor (p a).
data Super = Super [Binder] C.ClassId [Term] deriving (Eq,Show)
data MethodDecl = MethodDecl Text Term deriving (Eq,Show)

data Versions = Versions { semialign14 :: Bool, witherable05 :: Bool }
  deriving (Eq,Show)

named :: Text -> Name
named text = maybe (error "empty declaration name") id (mkName text)

ty, unary, binary :: Text -> Binder
ty text = Binder (named text) Type
unary text = Binder (named text) (Arrow Invariant Type Type)
binary text = Binder (named text) (Arrow Invariant Type (Arrow Invariant Type Type))

method :: Text -> [Binder] -> [Constraint Term] -> Term -> MethodDecl
method label bs cs = MethodDecl label . Quant Universal bs cs

requires :: Text -> [Term] -> Constraint Term
requires = Class . named

parent :: C.ClassId -> [Term] -> Super
parent = Super []

infixl 8 @@
infixr 1 ~>
(@@), (~>), pair :: Term -> Term -> Term
App head' xs @@ arg = App head' (xs ++ [arg])
_ @@ _ = error "expected a constructor or variable head"
(~>) = fun
pair = tensor Product

con :: Text -> Term
con label = case known label of
  Just ctor -> App (Con ctor) []
  Nothing -> error ("unknown declaration head " ++ show label)

list :: Term -> Term
list = (con "[]" @@)

voidT, eitherT :: Term
voidT = unit Sum
eitherT = App (Former (Tensor Sum)) []

a, b, b2, c, c2, d, e, f, g, i, m, p, q, r, s, t, u, w :: Term
a = App (Var (named "a")) []
b = App (Var (named "b")) []
b2 = App (Var (named "b2")) []
c = App (Var (named "c")) []
c2 = App (Var (named "c2")) []
d = App (Var (named "d")) []
e = App (Var (named "e")) []
f = App (Var (named "f")) []
g = App (Var (named "g")) []
i = App (Var (named "i")) []
m = App (Var (named "m")) []
p = App (Var (named "p")) []
q = App (Var (named "q")) []
r = App (Var (named "r")) []
s = App (Var (named "s")) []
t = App (Var (named "t")) []
u = App (Var (named "u")) []
w = App (Var (named "w")) []

declarationsFor :: Versions -> [ClassDecl]
declarationsFor (Versions newAlign newWither) =
  [ Decl C.Functor C.Base "Data.Functor" [unary "f"]
      [] []
      [ method "fmap" [ty "a",ty "b"] [] $ (a ~> b) ~> f @@ a ~> f @@ b
      , method "<$" [ty "a",ty "b"] [] $ a ~> f @@ b ~> f @@ a
      ]
  , Decl C.Apply C.Semigroupoids "Data.Functor.Apply" [unary "f"]
      [parent C.Functor [f]] []
      [ method "<.>" [ty "a",ty "b"] [] $ f @@ (a ~> b) ~> f @@ a ~> f @@ b
      , method ".>" [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ b
      , method "<." [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ a
      , method "liftF2" [ty "a",ty "b",ty "c"] [] $ (a ~> b ~> c) ~> f @@ a ~> f @@ b ~> f @@ c
      ]
  , Decl C.Applicative C.Base "Control.Applicative" [unary "f"]
      [parent C.Functor [f]] []
      [ method "pure" [ty "a"] [] $ a ~> f @@ a
      , method "<*>" [ty "a",ty "b"] [] $ f @@ (a ~> b) ~> f @@ a ~> f @@ b
      , method "liftA2" [ty "a",ty "b",ty "c"] [] $ (a ~> b ~> c) ~> f @@ a ~> f @@ b ~> f @@ c
      , method "*>" [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ b
      , method "<*" [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ a
      ]
  , Decl C.Alt C.Semigroupoids "Data.Functor.Alt" [unary "f"]
      [parent C.Functor [f]] []
      [ method "<!>" [ty "a"] [] $ f @@ a ~> f @@ a ~> f @@ a
      , method "some" [ty "a"] [requires "Applicative" [f]] $ f @@ a ~> f @@ (list a)
      , method "many" [ty "a"] [requires "Applicative" [f]] $ f @@ a ~> f @@ (list a)
      ]
  , Decl C.Plus C.Semigroupoids "Data.Functor.Plus" [unary "f"]
      [parent C.Alt [f]] []
      [ method "zero" [ty "a"] [] $ f @@ a
      ]
  , Decl C.Bind C.Semigroupoids "Data.Functor.Bind" [unary "m"]
      [parent C.Apply [m]] []
      [ method ">>-" [ty "a",ty "b"] [] $ m @@ a ~> (a ~> m @@ b) ~> m @@ b
      , method "join" [ty "a"] [] $ m @@ (m @@ a) ~> m @@ a
      ]
  , Decl C.Monad C.Base "Control.Monad" [unary "m"]
      [parent C.Applicative [m]] []
      [ method ">>=" [ty "a",ty "b"] [] $ m @@ a ~> (a ~> m @@ b) ~> m @@ b
      , method ">>" [ty "a",ty "b"] [] $ m @@ a ~> m @@ b ~> m @@ b
      , method "return" [ty "a"] [] $ a ~> m @@ a
      ]
  , Decl C.Alternative C.Base "Control.Applicative" [unary "f"]
      [parent C.Applicative [f]] []
      [ method "empty" [ty "a"] [] $ f @@ a
      , method "<|>" [ty "a"] [] $ f @@ a ~> f @@ a ~> f @@ a
      , method "some" [ty "a"] [] $ f @@ a ~> f @@ (list a)
      , method "many" [ty "a"] [] $ f @@ a ~> f @@ (list a)
      ]
  , Decl C.MonadPlus C.Base "Control.Monad" [unary "m"]
      [parent C.Alternative [m],parent C.Monad [m]] []
      [ method "mzero" [ty "a"] [] $ m @@ a
      , method "mplus" [ty "a"] [] $ m @@ a ~> m @@ a ~> m @@ a
      ]
  , Decl C.MonadFail C.Base "Control.Monad.Fail" [unary "m"]
      [parent C.Monad [m]] []
      [ method "fail" [ty "a"] [] $ con "String" ~> m @@ a
      ]
  , Decl C.MonadFix C.Base "Control.Monad.Fix" [unary "m"]
      [parent C.Monad [m]] []
      [ method "mfix" [ty "a"] [] $ (a ~> m @@ a) ~> m @@ a
      ]
  , Decl C.MonadZip C.Base "Control.Monad.Zip" [unary "m"]
      [parent C.Monad [m]] []
      [ method "mzip" [ty "a",ty "b"] [] $ m @@ a ~> m @@ b ~> m @@ (pair a b)
      , method "mzipWith" [ty "a",ty "b",ty "c"] [] $ (a ~> b ~> c) ~> m @@ a ~> m @@ b ~> m @@ c
      , method "munzip" [ty "a",ty "b"] [] $ m @@ (pair a b) ~> (pair (m @@ a) (m @@ b))
      ]
  , Decl C.Semigroup C.Base "Data.Semigroup" [ty "a"]
      [] []
      [ method "<>" [] [] $ a ~> a ~> a
      , method "sconcat" [] [] $ con "NonEmpty" @@ a ~> a
      , method "stimes" [ty "b"] [requires "Integral" [b]] $ b ~> a ~> a
      ]
  , Decl C.Monoid C.Base "Data.Monoid" [ty "a"]
      [parent C.Semigroup [a]] []
      [ method "mempty" [] [] $ a
      , method "mappend" [] [] $ a ~> a ~> a
      , method "mconcat" [] [] $ (list a) ~> a
      ]
  , Decl C.Foldable C.Base "Data.Foldable" [unary "t"]
      [] []
      [ method "fold" [ty "m"] [requires "Monoid" [m]] $ t @@ m ~> m
      , method "foldMap" [ty "m",ty "a"] [requires "Monoid" [m]] $ (a ~> m) ~> t @@ a ~> m
      , method "foldMap'" [ty "m",ty "a"] [requires "Monoid" [m]] $ (a ~> m) ~> t @@ a ~> m
      , method "foldr" [ty "a",ty "b"] [] $ (a ~> b ~> b) ~> b ~> t @@ a ~> b
      , method "foldr'" [ty "a",ty "b"] [] $ (a ~> b ~> b) ~> b ~> t @@ a ~> b
      , method "foldl" [ty "b",ty "a"] [] $ (b ~> a ~> b) ~> b ~> t @@ a ~> b
      , method "foldl'" [ty "b",ty "a"] [] $ (b ~> a ~> b) ~> b ~> t @@ a ~> b
      , method "foldr1" [ty "a"] [] $ (a ~> a ~> a) ~> t @@ a ~> a
      , method "foldl1" [ty "a"] [] $ (a ~> a ~> a) ~> t @@ a ~> a
      , method "toList" [ty "a"] [] $ t @@ a ~> (list a)
      , method "null" [ty "a"] [] $ t @@ a ~> con "Bool"
      , method "length" [ty "a"] [] $ t @@ a ~> con "Int"
      , method "elem" [ty "a"] [requires "Eq" [a]] $ a ~> t @@ a ~> con "Bool"
      , method "maximum" [ty "a"] [requires "Ord" [a]] $ t @@ a ~> a
      , method "minimum" [ty "a"] [requires "Ord" [a]] $ t @@ a ~> a
      , method "sum" [ty "a"] [requires "Num" [a]] $ t @@ a ~> a
      , method "product" [ty "a"] [requires "Num" [a]] $ t @@ a ~> a
      ]
  , Decl C.Foldable1 C.Base "Data.Foldable1" [unary "t"]
      [parent C.Foldable [t]] []
      [ method "fold1" [ty "m"] [requires "Semigroup" [m]] $ t @@ m ~> m
      , method "foldMap1" [ty "m",ty "a"] [requires "Semigroup" [m]] $ (a ~> m) ~> t @@ a ~> m
      , method "foldMap1'" [ty "m",ty "a"] [requires "Semigroup" [m]] $ (a ~> m) ~> t @@ a ~> m
      , method "toNonEmpty" [ty "a"] [] $ t @@ a ~> con "NonEmpty" @@ a
      , method "maximum" [ty "a"] [requires "Ord" [a]] $ t @@ a ~> a
      , method "minimum" [ty "a"] [requires "Ord" [a]] $ t @@ a ~> a
      , method "head" [ty "a"] [] $ t @@ a ~> a
      , method "last" [ty "a"] [] $ t @@ a ~> a
      , method "foldrMap1" [ty "a",ty "b"] [] $ (a ~> b) ~> (a ~> b ~> b) ~> t @@ a ~> b
      , method "foldlMap1'" [ty "a",ty "b"] [] $ (a ~> b) ~> (b ~> a ~> b) ~> t @@ a ~> b
      , method "foldlMap1" [ty "a",ty "b"] [] $ (a ~> b) ~> (b ~> a ~> b) ~> t @@ a ~> b
      , method "foldrMap1'" [ty "a",ty "b"] [] $ (a ~> b) ~> (a ~> b ~> b) ~> t @@ a ~> b
      ]
  , Decl C.Traversable C.Base "Data.Traversable" [unary "t"]
      [parent C.Functor [t],parent C.Foldable [t]] []
      [ method "traverse" [unary "f",ty "a",ty "b"] [requires "Applicative" [f]] $ (a ~> f @@ b) ~> t @@ a ~> f @@ (t @@ b)
      , method "sequenceA" [unary "f",ty "a"] [requires "Applicative" [f]] $ t @@ (f @@ a) ~> f @@ (t @@ a)
      , method "mapM" [unary "m",ty "a",ty "b"] [requires "Monad" [m]] $ (a ~> m @@ b) ~> t @@ a ~> m @@ (t @@ b)
      , method "sequence" [unary "m",ty "a"] [requires "Monad" [m]] $ t @@ (m @@ a) ~> m @@ (t @@ a)
      ]
  , Decl C.Traversable1 C.Semigroupoids "Data.Semigroup.Traversable" [unary "t"]
      [parent C.Foldable1 [t],parent C.Traversable [t]] []
      [ method "traverse1" [unary "f",ty "a",ty "b"] [requires "Apply" [f]] $ (a ~> f @@ b) ~> t @@ a ~> f @@ (t @@ b)
      , method "sequence1" [unary "f",ty "b"] [requires "Apply" [f]] $ t @@ (f @@ b) ~> f @@ (t @@ b)
      ]
  , Decl C.Bifunctor C.Base "Data.Bifunctor" [binary "p"]
      [Super [ty "a"] C.Functor [p @@ a]] []
      [ method "bimap" [ty "a",ty "b",ty "c",ty "d"] [] $ (a ~> b) ~> (c ~> d) ~> p @@ a @@ c ~> p @@ b @@ d
      , method "first" [ty "a",ty "b",ty "c"] [] $ (a ~> b) ~> p @@ a @@ c ~> p @@ b @@ c
      , method "second" [ty "b",ty "c",ty "a"] [] $ (b ~> c) ~> p @@ a @@ b ~> p @@ a @@ c
      ]
  , Decl C.Bifoldable C.Base "Data.Bifoldable" [binary "t"]
      [] []
      [ method "bifold" [ty "m"] [requires "Monoid" [m]] $ t @@ m @@ m ~> m
      , method "bifoldMap" [ty "m",ty "a",ty "b"] [requires "Monoid" [m]] $ (a ~> m) ~> (b ~> m) ~> t @@ a @@ b ~> m
      , method "bifoldr" [ty "a",ty "c",ty "b"] [] $ (a ~> c ~> c) ~> (b ~> c ~> c) ~> c ~> t @@ a @@ b ~> c
      , method "bifoldl" [ty "c",ty "a",ty "b"] [] $ (c ~> a ~> c) ~> (c ~> b ~> c) ~> c ~> t @@ a @@ b ~> c
      ]
  , Decl C.Bitraversable C.Base "Data.Bitraversable" [binary "t"]
      [parent C.Bifunctor [t],parent C.Bifoldable [t]] []
      [ method "bitraverse" [unary "f",ty "a",ty "c",ty "b",ty "d"] [requires "Applicative" [f]] $ (a ~> f @@ c) ~> (b ~> f @@ d) ~> t @@ a @@ b ~> f @@ (t @@ c @@ d)
      ]
  , Decl C.Extend C.Semigroupoids "Data.Functor.Extend" [unary "w"]
      [parent C.Functor [w]] []
      [ method "duplicated" [ty "a"] [] $ w @@ a ~> w @@ (w @@ a)
      , method "extended" [ty "a",ty "b"] [] $ (w @@ a ~> b) ~> w @@ a ~> w @@ b
      ]
  , Decl C.Comonad C.ComonadPackage "Control.Comonad" [unary "w"]
      [parent C.Functor [w]] []
      [ method "extract" [ty "a"] [] $ w @@ a ~> a
      , method "duplicate" [ty "a"] [] $ w @@ a ~> w @@ (w @@ a)
      , method "extend" [ty "a",ty "b"] [] $ (w @@ a ~> b) ~> w @@ a ~> w @@ b
      ]
  , Decl C.Semigroupoid C.Semigroupoids "Data.Semigroupoid" [binary "c"]
      [] []
      [ method "o" [ty "a",ty "b",ty "d"] [] $ c @@ b @@ d ~> c @@ a @@ b ~> c @@ a @@ d
      ]
  , Decl C.Category C.Base "Control.Category" [binary "c"]
      [] []
      [ method "id" [ty "a"] [] $ c @@ a @@ a
      , method "." [ty "b",ty "d",ty "a"] [] $ c @@ b @@ d ~> c @@ a @@ b ~> c @@ a @@ d
      ]
  , Decl C.Arrow C.Base "Control.Arrow" [binary "a"]
      [parent C.Category [a]] []
      [ method "arr" [ty "b",ty "c"] [] $ (b ~> c) ~> a @@ b @@ c
      , method "first" [ty "b",ty "c",ty "d"] [] $ a @@ b @@ c ~> a @@ (pair b d) @@ (pair c d)
      , method "second" [ty "b",ty "c",ty "d"] [] $ a @@ b @@ c ~> a @@ (pair d b) @@ (pair d c)
      , method "***" [ty "b",ty "c",ty "b2",ty "c2"] [] $ a @@ b @@ c ~> a @@ b2 @@ c2 ~> a @@ (pair b b2) @@ (pair c c2)
      , method "&&&" [ty "b",ty "c",ty "c2"] [] $ a @@ b @@ c ~> a @@ b @@ c2 ~> a @@ b @@ (pair c c2)
      ]
  , Decl C.ArrowChoice C.Base "Control.Arrow" [binary "a"]
      [parent C.Arrow [a]] []
      [ method "left" [ty "b",ty "c",ty "d"] [] $ a @@ b @@ c ~> a @@ (eitherT @@ b @@ d) @@ (eitherT @@ c @@ d)
      , method "right" [ty "b",ty "c",ty "d"] [] $ a @@ b @@ c ~> a @@ (eitherT @@ d @@ b) @@ (eitherT @@ d @@ c)
      , method "+++" [ty "b",ty "c",ty "b2",ty "c2"] [] $ a @@ b @@ c ~> a @@ b2 @@ c2 ~> a @@ (eitherT @@ b @@ b2) @@ (eitherT @@ c @@ c2)
      , method "|||" [ty "b",ty "d",ty "c"] [] $ a @@ b @@ d ~> a @@ c @@ d ~> a @@ (eitherT @@ b @@ c) @@ d
      ]
  , Decl C.ArrowApply C.Base "Control.Arrow" [binary "a"]
      [parent C.Arrow [a]] []
      [ method "app" [ty "b",ty "c"] [] $ a @@ (pair (a @@ b @@ c) b) @@ c
      ]
  , Decl C.ArrowLoop C.Base "Control.Arrow" [binary "a"]
      [parent C.Arrow [a]] []
      [ method "loop" [ty "b",ty "d",ty "c"] [] $ a @@ (pair b d) @@ (pair c d) ~> a @@ b @@ c
      ]
  , Decl C.ArrowZero C.Base "Control.Arrow" [binary "a"]
      [parent C.Arrow [a]] []
      [ method "zeroArrow" [ty "b",ty "c"] [] $ a @@ b @@ c
      ]
  , Decl C.ArrowPlus C.Base "Control.Arrow" [binary "a"]
      [parent C.ArrowZero [a]] []
      [ method "<+>" [ty "b",ty "c"] [] $ a @@ b @@ c ~> a @@ b @@ c ~> a @@ b @@ c
      ]
  , Decl C.Contravariant C.Base "Data.Functor.Contravariant" [unary "f"]
      [] []
      [ method "contramap" [ty "b",ty "a"] [] $ (b ~> a) ~> f @@ a ~> f @@ b
      , method ">$" [ty "b",ty "a"] [] $ b ~> f @@ b ~> f @@ a
      ]
  , Decl C.Divise C.Semigroupoids "Data.Functor.Contravariant.Divise" [unary "f"]
      [parent C.Contravariant [f]] []
      [ method "divise" [ty "a",ty "b",ty "c"] [] $ (a ~> (pair b c)) ~> f @@ b ~> f @@ c ~> f @@ a
      ]
  , Decl C.Divisible C.ContravariantPackage "Data.Functor.Contravariant.Divisible" [unary "f"]
      [parent C.Contravariant [f]] []
      [ method "divide" [ty "a",ty "b",ty "c"] [] $ (a ~> (pair b c)) ~> f @@ b ~> f @@ c ~> f @@ a
      , method "conquer" [ty "a"] [] $ f @@ a
      ]
  , Decl C.Decide C.Semigroupoids "Data.Functor.Contravariant.Decide" [unary "f"]
      [parent C.Contravariant [f]] []
      [ method "decide" [ty "a",ty "b",ty "c"] [] $ (a ~> eitherT @@ b @@ c) ~> f @@ b ~> f @@ c ~> f @@ a
      ]
  , Decl C.Conclude C.Semigroupoids "Data.Functor.Contravariant.Conclude" [unary "f"]
      [parent C.Decide [f]] []
      [ method "conclude" [ty "a"] [] $ (a ~> voidT) ~> f @@ a
      ]
  , Decl C.Decidable C.ContravariantPackage "Data.Functor.Contravariant.Divisible" [unary "f"]
      [parent C.Divisible [f]] []
      [ method "lose" [ty "a"] [] $ (a ~> voidT) ~> f @@ a
      , method "choose" [ty "a",ty "b",ty "c"] [] $ (a ~> eitherT @@ b @@ c) ~> f @@ b ~> f @@ c ~> f @@ a
      ]
  , Decl C.Profunctor C.Profunctors "Data.Profunctor" [binary "p"]
      [] []
      [ method "dimap" [ty "a",ty "b",ty "c",ty "d"] [] $ (a ~> b) ~> (c ~> d) ~> p @@ b @@ c ~> p @@ a @@ d
      , method "lmap" [ty "a",ty "b",ty "c"] [] $ (a ~> b) ~> p @@ b @@ c ~> p @@ a @@ c
      , method "rmap" [ty "b",ty "c",ty "a"] [] $ (b ~> c) ~> p @@ a @@ b ~> p @@ a @@ c
      , method "#." [ty "a",ty "b",ty "c",binary "q"] [requires "Coercible" [c,b]] $ q @@ b @@ c ~> p @@ a @@ b ~> p @@ a @@ c
      , method ".#" [ty "a",ty "b",ty "c",binary "q"] [requires "Coercible" [b,a]] $ p @@ b @@ c ~> q @@ a @@ b ~> p @@ a @@ c
      ]
  , Decl C.Invariant C.InvariantPackage "Data.Functor.Invariant" [unary "f"]
      [] []
      [ method "invmap" [ty "a",ty "b"] [] $ (a ~> b) ~> (b ~> a) ~> f @@ a ~> f @@ b
      ]
  , Decl C.Inply C.FunctorCombinators "Data.Functor.Invariant.Inplicative" [unary "f"]
      [parent C.Invariant [f]] []
      [ method "gather" [ty "b",ty "c",ty "a"] [] $ (b ~> c ~> a) ~> (a ~> (pair b c)) ~> f @@ b ~> f @@ c ~> f @@ a
      , method "gathered" [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ (pair a b)
      ]
  , Decl C.Inplicative C.FunctorCombinators "Data.Functor.Invariant.Inplicative" [unary "f"]
      [parent C.Inply [f]] []
      [ method "knot" [ty "a"] [] $ a ~> f @@ a
      ]
  , Decl C.Inalt C.FunctorCombinators "Data.Functor.Invariant.Internative" [unary "f"]
      [parent C.Invariant [f]] []
      [ method "swerve" [ty "b",ty "a",ty "c"] [] $ (b ~> a) ~> (c ~> a) ~> (a ~> eitherT @@ b @@ c) ~> f @@ b ~> f @@ c ~> f @@ a
      , method "swerved" [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ (eitherT @@ a @@ b)
      ]
  , Decl C.Inplus C.FunctorCombinators "Data.Functor.Invariant.Internative" [unary "f"]
      [parent C.Inalt [f]] []
      [ method "reject" [ty "a"] [] $ (a ~> voidT) ~> f @@ a
      ]
  , Decl C.Internative C.FunctorCombinators "Data.Functor.Invariant.Internative" [unary "f"]
      [parent C.Inplus [f],parent C.Inplicative [f]] []
      []
  , Decl C.Unzip C.SemialignPackage "Data.Zip" [unary "f"]
      [parent (if newAlign then C.Functor else C.Zip) [f]] []
      [ method "unzipWith" [ty "c",ty "a",ty "b"] [] $ (c ~> (pair a b)) ~> f @@ c ~> (pair (f @@ a) (f @@ b))
      , method "unzip" [ty "a",ty "b"] [] $ f @@ (pair a b) ~> (pair (f @@ a) (f @@ b))
      ]
  , Decl C.Zip C.SemialignPackage "Data.Zip" [unary "f"]
      [parent C.Semialign [f]] []
      [ method "zip" [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ (pair a b)
      , method "zipWith" [ty "a",ty "b",ty "c"] [] $ (a ~> b ~> c) ~> f @@ a ~> f @@ b ~> f @@ c
      ]
  , Decl C.Repeat C.SemialignPackage "Data.Zip" [unary "f"]
      [parent C.Zip [f]] []
      [ method "repeat" [ty "a"] [] $ a ~> f @@ a
      ]
  , Decl C.Semialign C.SemialignPackage "Data.Align" [unary "f"]
      [parent (if newAlign then C.Unzip else C.Functor) [f]] []
      [ method "align" [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ (con "These" @@ a @@ b)
      , method "alignWith" [ty "a",ty "b",ty "c"] [] $ (con "These" @@ a @@ b ~> c) ~> f @@ a ~> f @@ b ~> f @@ c
      ]
  , Decl C.Align C.SemialignPackage "Data.Align" [unary "f"]
      [parent C.Semialign [f]] []
      [ method "nil" [ty "a"] [] $ f @@ a
      ]
  , Decl C.Unalign C.SemialignPackage "Data.Align" [unary "f"]
      [parent C.Semialign [f]] []
      [ method "unalign" [ty "a",ty "b"] [] $ f @@ (con "These" @@ a @@ b) ~> (pair (f @@ a) (f @@ b))
      , method "unalignWith" [ty "c",ty "a",ty "b"] [] $ (c ~> con "These" @@ a @@ b) ~> f @@ c ~> (pair (f @@ a) (f @@ b))
      ]
  , Decl C.Crosswalk C.SemialignPackage "Data.Crosswalk" [unary "t"]
      [parent C.Functor [t],parent C.Foldable [t]] []
      [ method "crosswalk" [unary "f",ty "a",ty "b"] [requires "Align" [f]] $ (a ~> f @@ b) ~> t @@ a ~> f @@ (t @@ b)
      , method "sequenceL" [unary "f",ty "a"] [requires "Align" [f]] $ t @@ (f @@ a) ~> f @@ (t @@ a)
      ]
  , Decl C.Keyed C.Keys "Data.Key" [unary "f"]
      [parent C.Functor [f]] []
      [ method "mapWithKey" [ty "a",ty "b"] [] $ (con "Key" @@ f ~> a ~> b) ~> f @@ a ~> f @@ b
      ]
  , Decl C.KeyZip C.Keys "Data.Key" [unary "f"]
      [parent C.Functor [f]] []
      [ method "zipWith" [ty "a",ty "b",ty "c"] [] $ (a ~> b ~> c) ~> f @@ a ~> f @@ b ~> f @@ c
      , method "zip" [ty "a",ty "b"] [] $ f @@ a ~> f @@ b ~> f @@ (pair a b)
      , method "zap" [ty "a",ty "b"] [] $ f @@ (a ~> b) ~> f @@ a ~> f @@ b
      ]
  , Decl C.ZipWithKey C.Keys "Data.Key" [unary "f"]
      [parent C.Keyed [f],parent C.KeyZip [f]] []
      [ method "zipWithKey" [ty "a",ty "b",ty "c"] [] $ (con "Key" @@ f ~> a ~> b ~> c) ~> f @@ a ~> f @@ b ~> f @@ c
      , method "zapWithKey" [ty "a",ty "b"] [] $ f @@ (con "Key" @@ f ~> a ~> b) ~> f @@ a ~> f @@ b
      ]
  , Decl C.Lookup C.Keys "Data.Key" [unary "f"]
      [] []
      [ method "lookup" [ty "a"] [] $ con "Key" @@ f ~> f @@ a ~> con "Maybe" @@ a
      ]
  , Decl C.Indexable C.Keys "Data.Key" [unary "f"]
      [parent C.Lookup [f]] []
      [ method "index" [ty "a"] [] $ f @@ a ~> con "Key" @@ f ~> a
      ]
  , Decl C.Adjustable C.Keys "Data.Key" [unary "f"]
      [parent C.Functor [f]] []
      [ method "adjust" [ty "a"] [] $ (a ~> a) ~> con "Key" @@ f ~> f @@ a ~> f @@ a
      , method "replace" [ty "a"] [] $ con "Key" @@ f ~> a ~> f @@ a ~> f @@ a
      ]
  , Decl C.FoldableWithKey C.Keys "Data.Key" [unary "t"]
      [parent C.Foldable [t]] []
      [ method "toKeyedList" [ty "a"] [] $ t @@ a ~> (list ((pair (con "Key" @@ t) a)))
      , method "foldMapWithKey" [ty "m",ty "a"] [requires "Monoid" [m]] $ (con "Key" @@ t ~> a ~> m) ~> t @@ a ~> m
      , method "foldrWithKey" [ty "a",ty "b"] [] $ (con "Key" @@ t ~> a ~> b ~> b) ~> b ~> t @@ a ~> b
      , method "foldlWithKey" [ty "b",ty "a"] [] $ (b ~> con "Key" @@ t ~> a ~> b) ~> b ~> t @@ a ~> b
      ]
  , Decl C.FoldableWithKey1 C.Keys "Data.Key" [unary "t"]
      [parent C.Foldable1 [t],parent C.FoldableWithKey [t]] []
      [ method "foldMapWithKey1" [ty "m",ty "a"] [requires "Semigroup" [m]] $ (con "Key" @@ t ~> a ~> m) ~> t @@ a ~> m
      ]
  , Decl C.TraversableWithKey C.Keys "Data.Key" [unary "t"]
      [parent C.Keyed [t],parent C.FoldableWithKey [t],parent C.Traversable [t]] []
      [ method "traverseWithKey" [unary "f",ty "a",ty "b"] [requires "Applicative" [f]] $ (con "Key" @@ t ~> a ~> f @@ b) ~> t @@ a ~> f @@ (t @@ b)
      , method "mapWithKeyM" [unary "m",ty "a",ty "b"] [requires "Monad" [m]] $ (con "Key" @@ t ~> a ~> m @@ b) ~> t @@ a ~> m @@ (t @@ b)
      ]
  , Decl C.TraversableWithKey1 C.Keys "Data.Key" [unary "t"]
      [parent C.Traversable1 [t],parent C.FoldableWithKey1 [t],parent C.TraversableWithKey [t]] []
      [ method "traverseWithKey1" [unary "f",ty "a",ty "b"] [requires "Apply" [f]] $ (con "Key" @@ t ~> a ~> f @@ b) ~> t @@ a ~> f @@ (t @@ b)
      ]
  , Decl C.FunctorWithIndex C.IndexedTraversable "Data.Functor.WithIndex" [ty "i",unary "f"]
      [parent C.Functor [f]] [("f","i")]
      [ method "imap" [ty "a",ty "b"] [] $ (i ~> a ~> b) ~> f @@ a ~> f @@ b
      ]
  , Decl C.FoldableWithIndex C.IndexedTraversable "Data.Foldable.WithIndex" [ty "i",unary "f"]
      [parent C.Foldable [f]] [("f","i")]
      [ method "ifoldMap" [ty "m",ty "a"] [requires "Monoid" [m]] $ (i ~> a ~> m) ~> f @@ a ~> m
      , method "ifoldMap'" [ty "m",ty "a"] [requires "Monoid" [m]] $ (i ~> a ~> m) ~> f @@ a ~> m
      , method "ifoldr" [ty "a",ty "b"] [] $ (i ~> a ~> b ~> b) ~> b ~> f @@ a ~> b
      , method "ifoldl" [ty "b",ty "a"] [] $ (i ~> b ~> a ~> b) ~> b ~> f @@ a ~> b
      , method "ifoldr'" [ty "a",ty "b"] [] $ (i ~> a ~> b ~> b) ~> b ~> f @@ a ~> b
      , method "ifoldl'" [ty "b",ty "a"] [] $ (i ~> b ~> a ~> b) ~> b ~> f @@ a ~> b
      ]
  , Decl C.TraversableWithIndex C.IndexedTraversable "Data.Traversable.WithIndex" [ty "i",unary "t"]
      [parent C.FunctorWithIndex [i,t],parent C.FoldableWithIndex [i,t],parent C.Traversable [t]] [("t","i")]
      [ method "itraverse" [unary "f",ty "a",ty "b"] [requires "Applicative" [f]] $ (i ~> a ~> f @@ b) ~> t @@ a ~> f @@ (t @@ b)
      ]
  , Decl C.SemialignWithIndex C.SemialignPackage "Data.Semialign.Indexed" [ty "i",unary "f"]
      [parent C.FunctorWithIndex [i,f],parent C.Semialign [f]] [("f","i")]
      [ method "ialignWith" [ty "a",ty "b",ty "c"] [] $ (i ~> con "These" @@ a @@ b ~> c) ~> f @@ a ~> f @@ b ~> f @@ c
      ]
  , Decl C.ZipWithIndex C.SemialignPackage "Data.Semialign.Indexed" [ty "i",unary "f"]
      [parent C.SemialignWithIndex [i,f],parent C.Zip [f]] [("f","i")]
      [ method "izipWith" [ty "a",ty "b",ty "c"] [] $ (i ~> a ~> b ~> c) ~> f @@ a ~> f @@ b ~> f @@ c
      ]
  , Decl C.RepeatWithIndex C.SemialignPackage "Data.Semialign.Indexed" [ty "i",unary "f"]
      [parent C.ZipWithIndex [i,f],parent C.Repeat [f]] [("f","i")]
      [ method "irepeat" [ty "a"] [] $ (i ~> a) ~> f @@ a
      ]
  , Decl C.Filterable C.WitherablePackage "Witherable" [unary "f"]
      [parent C.Functor [f]] []
      ([ method "mapMaybe" [ty "a",ty "b"] [] $ (a ~> con "Maybe" @@ b) ~> f @@ a ~> f @@ b
      , method "catMaybes" [ty "a"] [] $ f @@ (con "Maybe" @@ a) ~> f @@ a
      , method "filter" [ty "a"] [] $ (a ~> con "Bool") ~> f @@ a ~> f @@ a
      ] ++ [method "drain" [ty "a",ty "b"] [] (f @@ a ~> f @@ b) | newWither])
  , Decl C.Witherable C.WitherablePackage "Witherable" [unary "t"]
      [parent C.Traversable [t],parent C.Filterable [t]] []
      [ method "wither" [unary "f",ty "a",ty "b"] [requires "Applicative" [f]] $ (a ~> f @@ (con "Maybe" @@ b)) ~> t @@ a ~> f @@ (t @@ b)
      , method "witherM" [unary "m",ty "a",ty "b"] [requires "Monad" [m]] $ (a ~> m @@ (con "Maybe" @@ b)) ~> t @@ a ~> m @@ (t @@ b)
      , method "filterA" [unary "f",ty "a"] [requires "Applicative" [f]] $ (a ~> f @@ con "Bool") ~> t @@ a ~> f @@ (t @@ a)
      , method "witherMap" [unary "m",ty "b",ty "r",ty "a"] [requires "Applicative" [m]] $ (t @@ b ~> r) ~> (a ~> m @@ (con "Maybe" @@ b)) ~> t @@ a ~> m @@ r
      ]
  , Decl C.FilterableWithIndex C.WitherablePackage "Witherable" [ty "i",unary "t"]
      [parent C.FunctorWithIndex [i,t],parent C.Filterable [t]] [("t","i")]
      [ method "imapMaybe" [ty "a",ty "b"] [] $ (i ~> a ~> con "Maybe" @@ b) ~> t @@ a ~> t @@ b
      , method "ifilter" [ty "a"] [] $ (i ~> a ~> con "Bool") ~> t @@ a ~> t @@ a
      ]
  , Decl C.WitherableWithIndex C.WitherablePackage "Witherable" [ty "i",unary "t"]
      ([parent C.TraversableWithIndex [i,t]] ++
       [parent C.FilterableWithIndex [i,t] | newWither] ++ [parent C.Witherable [t]]) [("t","i")]
      [ method "iwither" [unary "f",ty "a",ty "b"] [requires "Applicative" [f]] $ (i ~> a ~> f @@ (con "Maybe" @@ b)) ~> t @@ a ~> f @@ (t @@ b)
      , method "iwitherM" [unary "m",ty "a",ty "b"] [requires "Monad" [m]] $ (i ~> a ~> m @@ (con "Maybe" @@ b)) ~> t @@ a ~> m @@ (t @@ b)
      , method "ifilterA" [unary "f",ty "a"] [requires "Applicative" [f]] $ (i ~> a ~> f @@ con "Bool") ~> t @@ a ~> f @@ (t @@ a)
      ]
  , Decl C.Distributive C.DistributivePackage "Data.Distributive" [unary "g"]
      [parent C.Functor [g]] []
      [ method "distribute" [unary "f",ty "a"] [requires "Functor" [f]] $ f @@ (g @@ a) ~> g @@ (f @@ a)
      , method "collect" [unary "f",ty "a",ty "b"] [requires "Functor" [f]] $ (a ~> g @@ b) ~> f @@ a ~> g @@ (f @@ b)
      , method "distributeM" [unary "m",ty "a"] [requires "Monad" [m]] $ m @@ (g @@ a) ~> g @@ (m @@ a)
      , method "collectM" [unary "m",ty "a",ty "b"] [requires "Monad" [m]] $ (a ~> g @@ b) ~> m @@ a ~> g @@ (m @@ b)
      ]
  , Decl C.Representable C.Adjunctions "Data.Functor.Rep" [unary "f"]
      [parent C.Distributive [f]] []
      [ method "tabulate" [ty "a"] [] $ (con "Rep" @@ f ~> a) ~> f @@ a
      , method "index" [ty "a"] [] $ f @@ a ~> con "Rep" @@ f ~> a
      ]
  , Decl C.Adjunction C.Adjunctions "Data.Functor.Adjunction" [unary "f",unary "u"]
      [parent C.Functor [f],parent C.Representable [u]] [("f","u"),("u","f")]
      [ method "unit" [ty "a"] [] $ a ~> u @@ (f @@ a)
      , method "counit" [ty "a"] [] $ f @@ (u @@ a) ~> a
      , method "leftAdjunct" [ty "a",ty "b"] [] $ (f @@ a ~> b) ~> a ~> u @@ b
      , method "rightAdjunct" [ty "a",ty "b"] [] $ (a ~> u @@ b) ~> f @@ a ~> b
      ]
  , Decl C.ContraRepresentable C.Adjunctions "Data.Functor.Contravariant.Rep" [unary "f"]
      [parent C.Contravariant [f]] []
      [ method "tabulate" [ty "a"] [] $ (a ~> con "Contra.Rep" @@ f) ~> f @@ a
      , method "index" [ty "a"] [] $ f @@ a ~> a ~> con "Contra.Rep" @@ f
      , method "contramapWithRep" [ty "b",ty "a"] [] $ (b ~> eitherT @@ a @@ (con "Contra.Rep" @@ f)) ~> f @@ a ~> f @@ b
      ]
  , Decl C.ContraAdjunction C.Adjunctions "Data.Functor.Contravariant.Adjunction" [unary "f",unary "g"]
      [parent C.Contravariant [f],parent C.ContraRepresentable [g]] [("f","g"),("g","f")]
      [ method "unit" [ty "a"] [] $ a ~> g @@ (f @@ a)
      , method "counit" [ty "a"] [] $ a ~> f @@ (g @@ a)
      , method "leftAdjunct" [ty "b",ty "a"] [] $ (b ~> f @@ a) ~> a ~> g @@ b
      , method "rightAdjunct" [ty "a",ty "b"] [] $ (a ~> g @@ b) ~> b ~> f @@ a
      ]
  , Decl C.ComonadApply C.ComonadPackage "Control.Comonad" [unary "w"]
      [parent C.Comonad [w]] []
      [ method "<@>" [ty "a",ty "b"] [] $ w @@ (a ~> b) ~> w @@ a ~> w @@ b
      , method "@>" [ty "a",ty "b"] [] $ w @@ a ~> w @@ b ~> w @@ b
      , method "<@" [ty "a",ty "b"] [] $ w @@ a ~> w @@ b ~> w @@ a
      ]
  , Decl C.ComonadEnv C.ComonadPackage "Control.Comonad.Env.Class" [ty "e",unary "w"]
      [parent C.Comonad [w]] [("w","e")]
      [ method "ask" [ty "a"] [] $ w @@ a ~> e
      ]
  , Decl C.ComonadStore C.ComonadPackage "Control.Comonad.Store.Class" [ty "s",unary "w"]
      [parent C.Comonad [w]] [("w","s")]
      [ method "pos" [ty "a"] [] $ w @@ a ~> s
      , method "peek" [ty "a"] [] $ s ~> w @@ a ~> a
      , method "peeks" [ty "a"] [] $ (s ~> s) ~> w @@ a ~> a
      , method "seek" [ty "a"] [] $ s ~> w @@ a ~> w @@ a
      , method "seeks" [ty "a"] [] $ (s ~> s) ~> w @@ a ~> w @@ a
      , method "experiment" [unary "f",ty "a"] [requires "Functor" [f]] $ (s ~> f @@ s) ~> w @@ a ~> f @@ a
      ]
  , Decl C.ComonadTraced C.ComonadPackage "Control.Comonad.Traced.Class" [ty "m",unary "w"]
      [parent C.Comonad [w]] [("w","m")]
      [ method "trace" [ty "a"] [] $ m ~> w @@ a ~> a
      ]
  ]
