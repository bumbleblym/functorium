{-# LANGUAGE OverloadedStrings #-}

-- | Check a proposed source and its evidence against the actual reading.
-- The negative controls go through the same judgment as every real row.
module ConstructorWitnesses (checkConstructors) where

import Control.Monad (forM_, unless, when)
import Data.List (nub)
import qualified Functorium as C
import Functorium.Constructors (constructors, directionalWitnesses, known, origin)
import qualified Functorium.Declarations as D
import qualified Functorium.Term as T
import qualified Functorium.Variance as V
import Language.Haskell.TH (Q)

data Failure = WrongKind | WrongSource | VisibleInstance | MissingDirection
             | DuplicateDirection | ExtraDirection | WrongClass | WrongHead | MissingInstance
  deriving (Eq,Show)

check :: T.Constructor -> D.Origin -> [(V.Polarity,D.InstanceDecl)] -> Either Failure ()
check ctor source ws = do
  unless (known (T.constructorName ctor) == Just ctor) (Left WrongKind)
  unless (origin ctor == Just source) (Left WrongSource)
  when (source == D.Fields && not (null ws)) (Left VisibleInstance)
  let dirs = map fst ws
      lastAction (T.Arrow v _ T.Type) = v
      lastAction (T.Arrow _ _ k) = lastAction k
      lastAction T.Type = T.Invariant
      admitted = [p | source == D.Abstract
                     , T.Representational:_ <- [reverse (T.constructorRoles ctor)]
                     , p <- [V.Positive,V.Negative], V.index (lastAction (T.constructorKind ctor)) p]
  unless (nub dirs == dirs) (Left DuplicateDirection)
  unless (all (`elem` admitted) dirs) (Left ExtraDirection)
  unless (all (`elem` dirs) admitted) (Left MissingDirection)
  forM_ ws $ \(p,i) -> do
    let cls = case p of V.Positive -> C.Functor; V.Negative -> C.Contravariant
    unless (D.instanceClass i == cls) (Left WrongClass)
    case D.instanceArguments i of
      [T.App (T.Con c) args]
        | c == ctor, length args + 1 == length (T.constructorRoles c)
        , length (nub [x | T.App (T.Var x) [] <- args]) == length args -> pure ()
      _ -> Left WrongHead
    unless (null (D.instanceContext i) && i `elem` D.instanceDecls (D.declaration cls))
      (Left MissingInstance)

checkConstructors :: Q ()
checkConstructors = do
  forM_ constructors $ \c -> do
    Just src <- pure (origin c)
    either (\err -> fail (show err ++ " for " ++ show c)) pure (check c src (directionalWitnesses c))
  let unary name = T.Constructor name (T.Arrow V.Covariant T.Type T.Type) [T.Representational]
      io = unary "IO"
      visible = unary "Maybe"
      instanceOf cls c = D.InstanceDecl [] cls [T.App (T.Con c) []]
      pos = (V.Positive,instanceOf C.Functor io)
      neg = (V.Negative,instanceOf C.Contravariant io)
      conditional = (snd pos) { D.instanceContext =
        [D.Requires [] [] (T.Equal (T.unit T.Product) (T.unit T.Product))] }
      abstract = check io D.Abstract
      expect want got = unless (want == got) $
        fail ("constructor fixture expected " ++ show want ++ ", got " ++ show got)
  expect (Right ()) (abstract [pos])
  expect (Right ()) (check visible D.Fields [])
  forM_ [ (MissingDirection,abstract [])
        , (DuplicateDirection,abstract [pos,pos])
        , (ExtraDirection,abstract [pos,neg])
        , (WrongClass,abstract [(V.Positive,snd neg)])
        , (MissingInstance,abstract [(V.Positive,conditional)])
        , (WrongHead,abstract [(V.Positive,instanceOf C.Functor visible)])
        , (VisibleInstance,check visible D.Fields [(V.Positive,instanceOf C.Functor visible)])
        , (WrongKind,check (visible {T.constructorKind = T.Type}) D.Fields [])
        , (WrongSource,check visible D.Family [])
        ] $ \(why,result) -> expect (Left why) result
