{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE AllowAmbiguousTypes, KindSignatures, ScopedTypeVariables, TypeApplications #-}
{-# LANGUAGE TypeFamilies, FlexibleContexts, OverloadedStrings, NoMonoLocalBinds #-}
{-# LANGUAGE NoMonomorphismRestriction, RankNTypes, TemplateHaskell #-}

-- | Typed class, presentation and transformation laws.
module Functorium.Law.Typed (classLaws, formLaws, transformationSets, supplementary, credits, bookClaims, observeBook) where

import Control.Exception (ErrorCall (..), try, throwIO)
import Control.Monad (unless)
import Data.IORef
import Data.Functor.Identity (Identity (..))
import Data.Foldable (toList)
import qualified Functorium.LawTypes as T
import qualified Data.Map.Strict as Map
import qualified Data.Text as Text
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Book
import Functorium.Law.Check

$(checkBook)

classLaws :: ClassId -> [Law]
classLaws c = let Article _ _ _ specs = article c in map (resolved c []) specs

formLaws :: PresentationId -> [Law]
formLaws f = map (resolved (formOwner f) (formVocabulary f)) (formSpecs f)

transformationSets :: [LawSet]
transformationSets = either (error . Text.unpack) id $ validateLawSets
  [LawSet key (fmap (resolved c []) specs)
  | key <- [minBound..maxBound], let (c,specs) = transformationSpecs key]

credits :: [Spec] -> Map.Map Text.Text Status
credits specs = Map.fromList [(name l,credit) | Spec credit _ l <- specs]

supplementary :: Map.Map Text.Text (Map.Map Text.Text Status)
supplementary = Map.fromList $
  [(conceptName (Form f), credits (formSpecs f)) | f <- [minBound..maxBound]] ++
  [(Text.pack (show k), credits (toList specs))
  | k <- [minBound..maxBound], let (_,specs) = transformationSpecs k]

-- Use the resolved equations the exporter consumes, including presentations
-- and the laws used as premises. A documentation edit only needs this value.
bookClaims :: [(LawRef, Status, Text.Text)]
bookClaims = concat $
  [rows c ClassLaw (credits specs) (classLaws c)
  | c <- [minBound..maxBound], let Article _ _ _ specs = article c] ++
  [rows (formOwner f) (PresentationLaw f) (supplementary Map.! conceptName (Form f)) (formLaws f) | f <- [minBound..maxBound]] ++
  [rows (fst (transformationSpecs k)) (TransformationLaw k)
     (supplementary Map.! Text.pack (show k)) (toList (conditions s))
  | s <- transformationSets, let k = lawSetId s]
  where
    rows owner qualify labels ls =
      [(LawRef owner (qualify (name l)), labels Map.! name l, equation l) | l <- ls]

-- Witnesses exercise the actual generated sides, including effectful choice.
-- A matching sample is deliberately weaker than a proof. A mismatch is
-- decisive for the given instance. Keep both results for the reader.
observeBook :: IO [LawCase]
observeBook = do
  let observe :: (Eq a, Show a) => ClassId -> Text.Text -> Text.Text -> Text.Text -> Bool -> (a,a) -> IO LawCase
      observe cls law inst input expected (x,y) = do
        let ref = LawRef cls (ClassLaw law)
            result = if x == y then Agrees else Differs
        unless ((result == Agrees) == expected) (fail ("Unexpected result for " ++ show (ref,inst,x,y)))
        pure (LawCase ref inst input result (Text.pack (show x)) (Text.pack (show y)))
      alt = observe Alt
      apply = alt "Left distribution (Apply)"
      caught = alt "Left catch"
      inc = (+1) :: Int -> Int
      n = 0 :: Int
      keep x = if x == n then Nothing else Just x
      dist = observe_Alt_RightDistributionWithApply
      catchLaw = observe_Alt_LeftCatch
      pair f (x,y) = (f x,f y)
      -- Use a fresh reference on each side, failing on the first read.
      -- The distributed side tries a second computation.
      run side = do
        ref <- newIORef False
        let action = do
              seen <- atomicModifyIORef' ref (\old -> (True,old))
              if seen then pure n else throwIO (ErrorCall "first call")
        try (side (dist (pure id) (pure inc) action)) :: IO (Either ErrorCall Int)
      (chooseAlt,chooseAlternative) = observe_Alt_AgreementWithAlternative @IO @Int
      attempt choice = try (choice (throwIO (ErrorCall "non-IO exception")) (pure n)) :: IO (Either ErrorCall Int)
  zipTest <- observe Zip "Converse distribution" "Zip []" "xs = [], ys = zs = [0]" False
    (observe_Zip_Converse ([] :: [Int]) [n] [n])
  unless ((caseLeft zipTest,caseRight zipTest) == ("[(That 0,That 0)]","[(That 0,These 0 0)]"))
    (fail "Zip counterexample differs from the quoted results")
  let outcome = either (const "ErrorCall") show
  failure <- pair outcome <$> ((,) <$> run fst <*> run snd)
  agreement <- pair outcome <$> ((,) <$> attempt chooseAlt <*> attempt chooseAlternative)
  let (x,y) = catchLaw n (throwIO (ErrorCall "unused") :: IO Int)
  output <- (,) <$> x <*> y
  sequence
    [ pure zipTest
    , apply "Alt []" "a = [id], b = [succ], c = [0]" True (dist [id] [inc] [n])
    , apply "Alt Maybe" "a = Nothing, b = Just succ, c = Just 0" True (dist Nothing (Just inc) (Just n))
    , apply "Alt Identity" "a = Identity id, b = Identity succ, c = Identity 0" True
        (dist (Identity id) (Identity inc) (Identity n))
    , apply "Alt (Either a)" "a = Right id, b = Left 1, c = Left 2" False
        (dist (Right (id :: Int -> Int)) (Left (1::Int)) (Left 2))
    , apply "Alt (ExceptT e f)" "a = pure id, b throws b, c throws c in ExceptT String Maybe" False
        (pair T.runExceptions (dist (pure (id :: Int -> Int)) (T.raise "b") (T.raise "c")))
    , apply "Alt IO" "a = pure id, b = pure succ, c throws once then returns 0" False failure
    , caught "Alt []" "a = 0, b = [1]" False (catchLaw n [1])
    , caught "Alt Maybe" "a = 0, b = Just 1" True (catchLaw n (Just 1))
    , caught "Alt Identity" "a = 0, b = Identity 1" True (catchLaw n (Identity 1))
    , caught "Alt (Either a)" "a = 0, b = Left 1" True (catchLaw n (Left (1::Int)))
    , caught "Alt (ExceptT e f)" "a = 0, b = pure 1 in ExceptT String Maybe" True
        (pair T.runExceptions (catchLaw n (pure 1 :: T.Exceptions Int)))
    , caught "Alt IO" "a = 0, b throws if run" True output
    , alt "Agreement with Alternative" "Alt IO" "throw a non-IO exception, then return 0" False agreement
    , alt "Right distribution with Bind" "Alt Maybe" "m = Just 0, n = Just 1, f rejects 0" False
        (observe_Alt_RightDistributionWithBind (Just n) (Just 1) keep)
    , alt "Right distribution with Monad" "Alt Maybe" "m = Just 0, n = Just 1, f rejects 0" False
        (observe_Alt_RightDistributionWithMonad (Just n) (Just 1) keep)
    , alt "Right distribution with Bind" "Alt []" "m = [0], n = [1], f = pure" True
        (observe_Alt_RightDistributionWithBind [n] [1] pure)
    , alt "Right distribution with Monad" "Alt []" "m = [0], n = [1], f = pure" True
        (observe_Alt_RightDistributionWithMonad [n] [1] pure)
    ]
