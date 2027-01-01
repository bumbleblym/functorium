{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}
-- Each codec runs only in the audit splice. Avoid specialising Aeson.
{-# OPTIONS_GHC -O0 #-}

-- | Persistent inputs. Only a judgement can supply a statement. The
-- passage key commits to its pinned subject, site and verbatim window.
module Functorium.Law.Record
  ( Address(..), Window(..), Record(..), Batch(..), Judgement(..), Statement(..)
  , Revision(..), current, resolve ) where

import Control.Monad (foldM, unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Char (isHexDigit)
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import GHC.Generics (Generic)
import Functorium.Law.Reading (Dated(..), Pin, Reading(..), ReadingItem, Site, Target, opts, validDate)

newtype Address = Address Text deriving (Eq,Ord,Show)
instance FromJSON Address where
  parseJSON = withText "passage address" $ \s ->
    if T.length s == 64 && T.all isHexDigit s then pure (Address s) else fail "Invalid passage address"

data Window = Window { address :: Address, quotationText :: Text, site :: Maybe Site }
  deriving (Eq,Show,Generic)
instance FromJSON Window where parseJSON = genericParseJSON opts

data Record = Record { readings :: [Reading Window], archive :: [Reading Window], unread :: [(Text,Pin)] }
  deriving (Eq,Show,Generic)
instance FromJSON Record where parseJSON = genericParseJSON opts

-- An assertion refers to a typed term, instance or hierarchy proposition
-- through the book's own vocabulary. References and coverage decisions
-- are reviewed statements too. A quotation may have all three.
data Statement a = Assertion a | Reference Target Text | Coverage ReadingItem
  deriving (Eq,Show,Generic)
instance FromJSON a => FromJSON (Statement a) where parseJSON = genericParseJSON opts

data Judgement a = Judgement
  { passage :: Address, supersedes :: Maybe Int, statements :: NonEmpty (Statement a) }
  deriving (Eq,Show,Generic)
instance FromJSON a => FromJSON (Judgement a) where parseJSON = genericParseJSON opts

-- Share the provenance of a review session, including the migration.
data Batch a = Batch
  { reviewer :: Text, date :: Text, reason :: Text, inheritedFrom :: Maybe Text
  , judgements :: NonEmpty (Judgement a) }
  deriving (Eq,Show,Generic)
instance FromJSON a => FromJSON (Batch a) where parseJSON = genericParseJSON opts

-- Revisions start at 1 independently for each passage. There is no
-- editable current flag. Each append must cite the tip it supersedes.
data Revision a = Revision Int Text (NonEmpty (Statement a)) deriving (Eq,Show)

current :: [Batch a] -> Parser (M.Map Address (Revision a))
current = foldM append M.empty
  where
    append prior (Batch who day why origin js) = do
      unless (all (not . T.null . T.strip) [who,why] && validDate day &&
              all (\k -> T.length k == 40 && T.all isHexDigit k) origin)
        (fail "Incomplete judgement provenance")
      foldM (update day) prior js
    update day prior (Judgement key replaces body) = do
      n <- case (M.lookup key prior,replaces) of
        (Nothing,Nothing) -> pure 1
        (Just (Revision k earlier _),Just i) | k == i && earlier <= day -> pure (k+1)
        _ -> fail ("Forked, missing or backdated revision for " ++ show key)
      pure (M.insert key (Revision n day body) prior)

resolve :: Record -> [Batch a] -> Parser [Reading (Window, Revision a)]
resolve (Record active old _) batches = do
  latest <- current batches
  let keys = [address p | r <- active ++ old, p <- toList r]
      attach p = case M.lookup (address p) latest of
        Nothing -> fail ("Missing judgement for " ++ show (address p))
        Just j -> pure (p,j)
  unless (length keys == M.size (M.fromList [(k,()) | k <- keys])) (fail "Repeated passage address")
  let targets = [Address k | LocalReading xs <- active, x <- xs, Just k <- [obsSupersedes x]]
  unless (all (\k -> k `M.member` latest) targets) (fail "Missing full correction address")
  result <- traverse (traverse attach) active
  _ <- traverse (traverse attach) old
  unless (length keys == M.size latest) (fail "Judgement without a passage")
  pure result
