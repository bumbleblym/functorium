{-# LANGUAGE TemplateHaskell #-}
{-# OPTIONS_GHC -O0 #-}

-- | Resolve the external vocabulary and operator declarations with GHC.
module Functorium.LawNames (global, operator) where

import Control.Arrow ((>>>), (***), (+++), first, left)
import Control.Monad (forM)
import Data.Function (fix)
import Data.Functor.Compose (Compose (..))
import Data.Functor.Identity (Identity (..))
import Data.Key (keyed, lookupDefault)
import qualified Data.Map.Strict as Map
import Data.Monoid (Dual (..), Endo (..))
import Data.Text (Text)
import qualified Data.Text as Text
import Data.These (These (..))
import Data.Traversable (fmapDefault, foldMapDefault)
import Data.Tuple (swap)
import Data.Void (absurd)
import Functorium.Declarations
import Functorium.Identifiers (ClassId)
import Functorium.Law.Syntax
import qualified Language.Haskell.TH as TH

-- Only symbolic names use infix notation. A missing declaration has
-- Haskell's default fixity. The same spelling can have different owners.
vocabulary :: ([(Text,((Text,Bool),Maybe Operator))], [((ClassId,Text),Operator)])
vocabulary = $(do
  let symbolic n = any (`elem` ("!#$%&*+./<=>?@\\^|-~:" :: String)) (take 1 (TH.nameBase n))
      opInfo n = do
        TH.Fixity p a <- maybe TH.defaultFixity id <$> TH.reifyFixity n
        let assoc = case a of
              TH.InfixL -> [| AssociatesLeft |]
              TH.InfixR -> [| AssociatesRight |]
              TH.InfixN -> [| NonAssociative |]
        [| Operator p $assoc |]
  globals <- forM
    [ 'id, '(.), '(<$>), '($), '(>>>), '(***), '(+++), 'first, 'left
    , 'const, 'either, 'absurd, 'fst, 'snd, 'fix, 'appEndo, 'uncurry, 'getDual, 'flip
    , 'fmapDefault, 'foldMapDefault, 'swap, 'keyed, 'lookupDefault
    , 'Identity, 'Compose, 'Left, 'Right, 'Just, 'Endo, 'Dual, 'These, 'That, 'This
    , '(), '(,), '(:), '[]
    ] $ \n -> do
      m <- maybe (fail ("Unqualified law name " ++ show n)) pure (TH.nameModule n)
      let label = TH.nameBase n
          op = if symbolic n then [| Just $(opInfo n) |] else [| Nothing |]
      con <- TH.reify n >>= \info -> case info of
        TH.DataConI{} -> pure True
        TH.VarI{} -> pure False
        TH.ClassOpI{} -> pure False
        _ -> fail ("Expected a function or constructor " ++ show n)
      [| (Text.pack label,((Text.pack m,con),$op)) |]
  ops <- sequence
    [ let i = fromEnum (classId d)
          label = TH.nameBase n
      in [| ((toEnum i,Text.pack label),$(opInfo n)) |]
    | d <- declarations, MethodDecl n _ <- methods d, symbolic n ]
  [| ($(TH.listE (map pure globals)), $(TH.listE (map pure ops))) |])

builtins :: Map.Map Text ((Text,Bool), Maybe Operator)
builtins = Map.fromList (fst vocabulary)

global :: Text -> Maybe (Text,Bool)
global n = fst <$> Map.lookup n builtins

methodOperators :: Map.Map (ClassId,Text) Operator
methodOperators = Map.fromList (snd vocabulary)

operator :: ReferenceTo ClassId origin -> Maybe Operator
operator (Builtin n _) = Map.lookup n builtins >>= snd
operator (MethodRef c n) = Map.lookup (c,n) methodOperators
operator _ = Nothing
