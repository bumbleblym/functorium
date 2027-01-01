{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}
-- Avoid specialising generic codecs used only during record loading.
{-# OPTIONS_GHC -O0 #-}

-- | Persistent inputs. Only a judgement can supply a statement. The
-- passage key commits to its pinned slot, any re-export and verbatim text.
module Functorium.Law.Record
  ( Address(..), Window(..), Record(..), Batch(..), Judgement(..), Statement(..)
  , Recorded(..), Revision(..), current, resolve, parseSource ) where

import Control.Monad (foldM, unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
import qualified Data.Aeson.KeyMap as KM
import Functorium.Identifiers (ClassId, packageName, classKey)
import Functorium.Declarations (ClassDecl(..), declarations)
import Data.Char (isHexDigit)
import Data.Foldable (toList)
import Data.List.NonEmpty (NonEmpty)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import GHC.Generics (Generic)
import Functorium.Law.Reading (Dated(..), Pin, Reading(..), ReadingItem, Site, Target, opts, presentFields, closedTag, validDate, validTime)

newtype Address = Address Text deriving (Eq,Ord,Show)
instance ToJSON Address where toJSON (Address k) = String k
instance FromJSON Address where
  parseJSON = withText "passage address" $ \s ->
    if T.length s == 64 && T.all isHexDigit s then pure (Address s) else fail "Invalid passage address"

data Window = Window { address :: Address, quotationText :: Text, site :: Maybe Site }
  deriving (Eq,Show,Generic)
instance ToJSON Window where toJSON = genericToJSON opts
instance FromJSON Window where parseJSON = presentFields $ genericParseJSON opts

data Record = Record { readings :: [Reading Window], archive :: [Reading Window], unread :: [(Text,Pin)] }
  deriving (Eq,Show,Generic)
-- The original module slots are part of SHA-addressed quotations.
-- Resolve their source occurrences within the recorded public import,
-- independent of the display prefix a later edition chooses.
instance ToJSON Record where toJSON = genericToJSON opts
instance FromJSON Record where parseJSON = genericParseJSON opts

-- A label in an authored source slot is part of the address. Keep it
-- across dictionary renames and resolve the identity independently.
parseSource :: FromJSON p => Value -> Parser ([Reading p],[Reading p],[(Text,Pin)],M.Map (ClassId,Text) Text)
parseSource = withObject "record" $ \o -> do
    unless (KM.size o == 3) (fail "Unknown record field")
    let layer k = traverse source =<< o .: k
        source (Object r) | Just (Object m) <- KM.lookup "module" r = do
          p <- r .: "package"
          home <- m .: "name"
          let slot = withObject "class slot" $ \c -> do
                label <- c .: "name"
                let matches d = classPackage d == p && classModule d == home &&
                      case T.splitOn "/" (classKey (classId d)) of
                        ["class",pkg,modul,n] -> pkg == packageName p && modul == home &&
                          (label == n || ("." <> n) `T.isSuffixOf` label)
                        _ -> False
                case filter matches declarations of
                  [d] -> pure ((classId d,label),Object (KM.insert "name" (toJSON (classId d)) c))
                  _ -> fail ("Unknown class in source slot " ++ T.unpack label)
          cs <- traverse slot =<< m .: "classes"
          item <- parseJSON (Object (KM.insert "module" (Object (KM.insert "classes" (Array (fmap snd cs)) m)) r))
          case item of
            ModuleReading _ v _ -> pure (item,[((k,v),name) | ((k,name),_) <- toList cs])
            _ -> fail "Expected a module reading"
        source other = do item <- parseJSON other; pure (item,[])
    (rs,labels) <- unzip <$> layer "readings"
    (old,prior) <- unzip <$> layer "archive"
    waiting <- o .: "unread"
    pure (rs,old,waiting,M.fromList (concat (prior ++ labels)))

-- An assertion refers to a typed term, instance or hierarchy proposition
-- through the book's own vocabulary. References and coverage decisions
-- are reviewed statements too. A quotation may have all three.
data Statement a = Assertion a | Reference Target Text | Coverage ReadingItem
  deriving (Eq,Show,Generic)
instance ToJSON a => ToJSON (Statement a) where toJSON = genericToJSON opts
instance FromJSON a => FromJSON (Statement a) where parseJSON = closedTag (genericParseJSON opts)

-- The first Git attestation dates an inherited judgement but cannot
-- establish who made it. New reviews name their judge and UTC instant.
data Recorded = Repository Text Text | Judged Text Text deriving (Eq,Show,Generic)
instance ToJSON Recorded where toJSON = genericToJSON opts
instance FromJSON Recorded where parseJSON = closedTag (genericParseJSON opts)

data Judgement a = Judgement
  { passage :: Address, supersedes :: Maybe Int, statements :: NonEmpty (Statement a), recorded :: Recorded }
  deriving (Eq,Show,Generic)
instance ToJSON a => ToJSON (Judgement a) where toJSON = genericToJSON opts
instance FromJSON a => FromJSON (Judgement a) where parseJSON = presentFields $ genericParseJSON opts

-- Share the provenance of a review session, including the migration.
data Batch a = Batch
  { reviewer :: Text, date :: Text, reason :: Text
  , judgements :: NonEmpty (Judgement a) }
  deriving (Eq,Show,Generic)
instance ToJSON a => ToJSON (Batch a) where toJSON = genericToJSON opts
instance FromJSON a => FromJSON (Batch a) where parseJSON = genericParseJSON opts

-- Revisions start at 1 independently for each passage. There is no
-- editable current flag. Each append must cite the tip it supersedes.
data Revision a = Revision Int Text (NonEmpty (Statement a)) deriving (Eq,Show)

current :: [Batch a] -> Parser (M.Map Address (Revision a))
current = foldM append M.empty
  where
    sha k = T.length k == 40 && T.all isHexDigit k
    append prior (Batch who day why js) = do
      unless (all (not . T.null . T.strip) [who,why] && validDate day)
        (fail "Incomplete judgement provenance")
      foldM (update day) prior js
    update day prior (Judgement key replaces body receipt) = do
      moment <- case receipt of
        Repository rev time
          | sha rev && validTime time && T.take 10 time <= day -> pure time
        Judged who time
          | not (T.null (T.strip who)) && validTime time && T.take 10 time == day -> pure time
        _ -> fail ("Incomplete or inconsistent review receipt for " ++ show key)
      n <- case (M.lookup key prior,replaces) of
        (Nothing,Nothing) -> pure 1
        (Just (Revision k earlier _),Just i) | k == i && earlier < moment -> pure (k+1)
        _ -> fail ("Forked, missing or backdated revision for " ++ show key)
      pure (M.insert key (Revision n moment body) prior)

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
