{-# LANGUAGE OverloadedStrings #-}
-- | Check the transition from the published, line-addressed edition.
-- The old key is computed here only, never by the current producer.
module Review.Migration (Move, rekey, upgradeLedger, verify, frozen, boundary) where

import Control.Monad (unless)
import Data.Aeson (Value(String), encode, toJSON)
import qualified Data.ByteString as BS
import qualified Data.ByteString.Lazy as BL
import Data.Foldable (toList)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as UTF8
import Functorium.Law (Site(..))
import qualified Functorium.Law.Facts as F
import Functorium.Law.Record (Address(..), Batch(..), Judgement(..))
import Functorium.Law.Source (Source, Quote(..), Slot(..), contentAddress, subjects, sha)

type Move = (Text,Text,Text)

upgradeLedger :: M.Map Text Text -> [Batch a] -> [Batch a]
upgradeLedger migration = map upgrade
  where
    upgrade b = b {judgements = fmap moveJudgement (judgements b)}
    moveJudgement j = let Address a = passage j in j {passage=Address (M.findWithDefault a a migration)}

frozen :: BS.ByteString -> BS.ByteString -> Either String ()
frozen initial submitted = unless (initial == submitted) (Left "Edited address migration")

boundary :: Bool -> M.Map Text Text -> S.Set Text -> Either String ()
boundary released migration keys
  | released && S.fromList (M.elems migration) `S.isSubsetOf` keys =
      Left "Published ledger uses content keys. Retire the address migration and its verifier."
  | released = unless (M.keysSet migration `S.isSubsetOf` keys) (Left "Missing released judgement")
  | otherwise = do
      unless (M.keysSet migration `S.disjoint` keys) (Left "Old address in candidate judgement")
      unless (S.fromList (M.elems migration) `S.isSubsetOf` keys) (Left "Missing re-keyed judgement")


-- The original pin (including the retrieval digest), site and exact words
-- were all part of a released address.
original :: Slot -> Site -> Text -> Text
original slot at txt =
  let parts = case slot of
        ModuleSlot _ ks _ -> ks
        DocumentSlot p k l -> [toJSON p,String k,toJSON l]
        Own{} -> error "Local observations never had source lines"
  in sha (BL.toStrict (encode (parts,at)) <> "\0" <> UTF8.encodeUtf8 txt)

-- Recover the original line exclusively from the released catalogue.
-- Match the old public abbreviation before consulting the proposed map.
verify :: Source -> F.Normal -> M.Map Text Text -> Either String [Move]
verify source normal submitted = do
  let (active,archive) = subjects source
      inputs = [(slot,q) | r <- active ++ archive, (slot,q) <- toList r,
                case slot of Own{} -> False; _ -> True]
      sites = M.fromListWith (++) [(txt,[(key,at)]) | r <- F.readings normal,
              F.WordsAt (key,_) txt (Just at) _ _ <- toList r]
      move (slot,q@(Quote txt through)) =
        let Address new = contentAddress slot q
            keys = [old | (key,at@(Site _ origin)) <- M.findWithDefault [] txt sites,
                    through == origin, let old = original slot at txt, T.take 16 old == key]
        in case keys of
          [old] -> Right (old,new,txt)
          _ -> Left ("No unique released site for " ++ show slot)
  moves <- traverse move inputs
  unless (length moves == sum (length <$> sites)) (Left "Unmatched published quotations")
  check moves submitted
  pure moves

check :: [Move] -> M.Map Text Text -> Either String ()
check moves submitted = do
  let expected = M.fromList [(old,new) | (old,new,_) <- moves]
  unless (M.size expected == length moves && S.size (S.fromList (M.elems expected)) == length moves)
    (Left "Ambiguous address transition")
  unless (expected == submitted) (Left "Address migration differs from the published quotations")

-- Predict the entire new record from the published one. Replace only
-- reference fields. Even the same digits in quoted prose must survive.
rekey :: [Move] -> F.Normal -> F.Normal
rekey moves normal = normal
  { F.readings = map (fmap passageAt) (F.readings normal)
  , F.propositions = map credit (F.propositions normal) }
  where
    keys = M.fromList [(T.take 16 old,T.take 16 new) | (old,new,_) <- moves]
    rename (k,v) = (M.findWithDefault k k keys,v)
    passageAt w = w { F.sourceRef = rename (F.sourceRef w) }
    credit row = row { F.attributions = map rename (F.attributions row) }
