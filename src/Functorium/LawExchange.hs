{-# LANGUAGE OverloadedStrings, DeriveGeneric #-}
{-# OPTIONS_GHC -O0 #-}

-- | The wire vocabulary. No TH names, quotation lookups, rendered equations,
-- reverse links, class verdicts or hierarchy entries cross this boundary.
module Functorium.LawExchange (Exchange, encodeBook, readBook) where

import Control.Monad (unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Foldable (toList)
import qualified Data.IntMap as IntMap
import qualified Data.List.NonEmpty as NE
import Data.List (nub)
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Identifiers
import Functorium.Law
import qualified Functorium.Laws as Book
import GHC.Generics (Generic)

-- Only law sets need their own class context. A presentation's class
-- comes from the equivalence relation, a class law's from its owner.
data Block = Block { owner :: Owner, definitions :: [LawF Symbol] } deriving (Generic, Eq)
-- The same sentence can be published at multiple locations, and
-- different readings of it can concern different owners.
type Link = (Int, NE.NonEmpty Int)

data Exchange = Exchange
  { symbols :: [(LawIdentifier,Maybe (Int,String),Maybe String)]
  , blocks :: [Block]
  , contexts :: [(String, ClassId)]
  , quotations :: [Text]
  , claims :: [Assertion]
  , modules :: [(Package, ModuleF Link)]
  , works :: [DocumentF Link]
  , editorial :: [OurStatement]
  , observations :: [LawCase]
  , articles :: Map ConceptId LawSource
  } deriving (Generic, Eq)

instance ToJSON Block
instance FromJSON Block
instance ToJSON Exchange
instance FromJSON Exchange

type Groups = Map Owner [Law]

encodeBook :: Map ConceptId LawSource -> LawRecord -> [LawCase] -> Groups -> Exchange
encodeBook sources record cases groups =
  Exchange [(r,fixity r,role r) | r <- refs]
    [Block who (map (fmap (table Map.!)) ls) | (who,ls) <- Map.toAscList groups]
    [(show k,Book.transformationOwner k) | SetOwner k <- Map.keys groups]
    (Map.keys quotes) (Map.keys facts)
    [(p,fmap link m) | (p,m) <- ms]
    (map (fmap link) ds) (ourStatements record) cases sources
  where
    ms = [(pkgName p,m) | p <- recordPackages record, m <- pkgModules p]
    ds = documents record
    ps = concatMap (toList . snd) ms ++ concatMap toList ds
    intern xs = Map.fromList (zip (Map.keys (Map.fromList [(x,()) | x <- xs])) [0..])
    quotes = intern (map quotationText ps)
    facts = intern (concatMap (toList . assertions) ps)
    link (Passage t as) = (quotes Map.! t,fmap (facts Map.!) as)
    role r = lookup r [(builtin QPair,"pair"),(builtin QMinus,"minus"),
                       (builtin QDot,"dot"),(builtin QId,"identity")]
    fixity r = case operator r of Just (Operator n a) -> Just (n, show a); _ -> Nothing
    table = Map.fromList (zip refs (map Symbol [0..]))
    refs = Map.keys (Map.fromList [(r,()) | ls <- Map.elems groups, l <- ls, r <- identifiers l])

-- Expand only for Haskell consumers. Reject unknown or repeated keys,
-- changed fixities and any extra or noncanonical entries in the dictionary.
readBook :: Map Package Text -> Value
         -> Parser (Map ConceptId LawSource, LawRecord, [LawCase], Groups, [LawSet])
readBook versions value = do
  index <- parseJSON value
  let entriesById = IntMap.fromList (zip [0..] [r | (r,_,_) <- symbols index])
      ref (Symbol i) = maybe (fail "Missing symbol") pure (IntMap.lookup i entriesById)
      audited = either (fail . Text.unpack) pure
      expand l = traverse ref l >>= audited . validateLaw
      group (Block who ls) = do
        xs <- traverse expand ls >>= audited . uniqueLaws
        pure (who,xs)
      lookupId table i = maybe (fail "Missing reading reference") pure (IntMap.lookup i table)
      quote = lookupId (IntMap.fromList (zip [0..] (quotations index)))
      fact = lookupId (IntMap.fromList (zip [0..] (claims index)))
      passage (t,as) = Passage <$> quote t <*> traverse fact as
  ms <- traverse (traverse (traverse passage)) (modules index)
  ds <- traverse (traverse passage) (works index)
  let record = LawRecord
        [PackageRecord p v [m | (pkg,m) <- ms, pkg == p] | p <- nub (map fst ms), Just v <- [Map.lookup p versions]]
        ds (editorial index)
      sources = articles index
      cases = observations index
  groups <- Map.fromList <$> traverse group (blocks index)
  let canonical = encodeBook sources record cases groups
  unless (index == canonical && value == toJSON canonical) (fail "Noncanonical law index")
  unless (Map.keysSet groups == Map.keysSet (Map.fromList [(k,()) | (k,_,_) <- Book.book]))
    (fail "Incomplete law owner inventory")
  sets <- audited (validateLawSets [LawSet k ls | (SetOwner k,rows) <- Map.toList groups, Just ls <- [NE.nonEmpty rows]])
  audited $ validateReadings record
    [(LawRef who (name l),equationIn c l) | (who,c,_) <- Book.book, l <- groups Map.! who]
  unless (cases == Book.lawCases) (fail "Changed executable observations")
  unless (all (\(who,_,ls) -> groups Map.! who == ls) Book.book) (fail "Law differs from the typed book")
  pure (sources,record,cases,groups,sets)
