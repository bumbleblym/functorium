{-# LANGUAGE TemplateHaskell #-}
{-# OPTIONS_GHC -O0 #-}

-- | Resolve the external vocabulary and operator declarations with GHC.
module Functorium.LawNames
  ( Quotation (..), quotation, methodOperator, globalInfo, uniqueNames ) where

import Control.Arrow ((>>>), (***), (+++), first, left)
import Control.Monad (forM, unless)
import Data.Function (fix)
import Data.Functor.Compose (Compose (..))
import Data.Functor.Identity (Identity (..))
import Data.Key (keyed, lookupDefault)
import qualified Data.Map.Strict as Map
import Data.Monoid (Dual (..), Endo (..))
import qualified Data.Set as Set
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

-- | Authored references select a quote, never a possibly ambiguous spelling.
data Quotation
  = QId | QDot | QMap | QDollar | QThen | QBoth
  | QSplit | QFirst | QLeftArrow | QConst | QEither | QAbsurd
  | QFst | QSnd | QFix | QAppEndo | QUncurry | QGetDual
  | QFlip | QFmapDefault | QFoldMapDefault | QSwap | QKeyed | QLookupDefault
  | QIdentity | QCompose | QLeft | QRight | QJust | QEndo
  | QDual | QThese | QThat | QThis | QUnit | QPair
  | QCons | QNil
  deriving (Eq, Ord, Enum, Bounded, Show)

type Entry = (Text,Text,Maybe Int,Maybe Operator)

uniqueNames :: Ord k => [(k,a)] -> Either String (Map.Map k a)
uniqueNames xs
  | Map.size table == length xs = Right table
  | otherwise = Left "Duplicate law name identity"
  where table = Map.fromList xs

-- GHC supplies the defining module, namespace, constructor arity and fixity.
-- Fail at splice time on collisions, including non-symbolic declarations.
vocabulary :: ([(Quotation,Entry)], [((ClassId,Text),Operator)])
vocabulary = $(do
  let symbolic n = any (`elem` ("!#$%&*+./<=>?@\\^|-~:" :: String)) (take 1 (TH.nameBase n))
      opInfo n = do
        TH.Fixity p a <- maybe TH.defaultFixity id <$> TH.reifyFixity n
        let assoc = case a of
              TH.InfixL -> [| AssociatesLeft |]
              TH.InfixR -> [| AssociatesRight |]
              TH.InfixN -> [| NonAssociative |]
        [| Operator p $assoc |]
      arity (TH.ForallT _ _ t) = arity t
      arity (TH.AppT (TH.AppT TH.ArrowT _) t) = 1 + arity t
      arity (TH.AppT (TH.AppT (TH.AppT TH.MulArrowT _) _) t) = 1 + arity t
      arity _ = 0 :: Int
      fixity n = if symbolic n then [| Just $(opInfo n) |] else [| Nothing |]
      names =
        [ ('QId,'id), ('QDot,'(.)), ('QMap,'(<$>))
        , ('QDollar,'($)), ('QThen,'(>>>)), ('QBoth,'(***))
        , ('QSplit,'(+++)), ('QFirst,'first), ('QLeftArrow,'left)
        , ('QConst,'const), ('QEither,'either), ('QAbsurd,'absurd)
        , ('QFst,'fst), ('QSnd,'snd), ('QFix,'fix)
        , ('QAppEndo,'appEndo), ('QUncurry,'uncurry), ('QGetDual,'getDual)
        , ('QFlip,'flip), ('QFmapDefault,'fmapDefault), ('QFoldMapDefault,'foldMapDefault)
        , ('QSwap,'swap), ('QKeyed,'keyed), ('QLookupDefault,'lookupDefault)
        , ('QIdentity,'Identity), ('QCompose,'Compose), ('QLeft,'Left)
        , ('QRight,'Right), ('QJust,'Just), ('QEndo,'Endo)
        , ('QDual,'Dual), ('QThese,'These), ('QThat,'That)
        , ('QThis,'This), ('QUnit,'()), ('QPair,'(,))
        , ('QCons,'(:)), ('QNil,'[])
        ]
      methodsByOwner = [(classId d,n) | d <- declarations, MethodDecl n _ <- methods d]
      distinct xs = unless (Set.size (Set.fromList xs) == length xs) (fail "Duplicate law name identity")
  distinct (map fst names)
  distinct (map snd names)
  distinct [(TH.nameModule n,TH.nameBase n) | (_,n) <- names]
  distinct [(c,TH.nameBase n) | (c,n) <- methodsByOwner]
  entries <- forM names $ \(tag,n) -> do
    m <- maybe (fail ("Unqualified law name " ++ show n)) pure (TH.nameModule n)
    let label = TH.nameBase n
    con <- TH.reify n >>= \info -> case info of
      TH.DataConI _ t _ -> pure (Just (arity t))
      TH.VarI{} -> pure Nothing
      TH.ClassOpI{} -> pure Nothing
      _ -> fail ("Expected a function or constructor " ++ show n)
    [| ($(TH.conE tag),(Text.pack label,Text.pack m,con,$(fixity n))) |]
  ops <- forM (filter (symbolic . snd) methodsByOwner) $ \(c,n) -> do
    let i = fromEnum c
        label = TH.nameBase n
    [| ((toEnum i,Text.pack label),$(opInfo n)) |]
  [| ($(TH.listE (map pure entries)), $(TH.listE (map pure ops))) |])

quotes :: Map.Map Quotation Entry
quotes = either error id (uniqueNames (fst vocabulary))

quotation :: Quotation -> (Text,Text,Maybe Int)
quotation key = let (n,m,k,_) = quotes Map.! key in (n,m,k)

globals :: Map.Map (Text,Text) (Maybe Int,Maybe Operator)
globals = either error id $ uniqueNames
  [((m,n),(k,op)) | (n,m,k,op) <- Map.elems quotes]

globalInfo :: Text -> Text -> Maybe (Maybe Int,Maybe Operator)
globalInfo m n = Map.lookup (m,n) globals

methodOperators :: Map.Map (ClassId,Text) Operator
methodOperators = either error id (uniqueNames (snd vocabulary))

methodOperator :: ClassId -> Text -> Maybe Operator
methodOperator c n = Map.lookup (c,n) methodOperators
