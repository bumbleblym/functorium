-- Small fixed examples run once in the audit splice. Skip specialisation of witness calls.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE TemplateHaskell, KindSignatures, TypeApplications, ScopedTypeVariables, OverloadedStrings #-}
{-# LANGUAGE NoMonomorphismRestriction, NoMonoLocalBinds, FlexibleContexts #-}

-- | Authored experiments. Their generated functions carry the law key and
-- the type of its bound parameter, so neither is copied into a fixture.
module Functorium.Law.Examples (observeBook, knownHead) where

import Control.Exception (ErrorCall (..), try, throwIO)
import Control.Monad (unless)
import Data.Functor.Identity (Identity (..))
import Data.IORef
import Data.Proxy (Proxy (..))
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Typeable (Typeable, typeRep, typeRepTyCon, tyConName, tyConModule, tyConPackage)
import qualified Data.Map.Strict as Map
import qualified Functorium.Constructors as C
import qualified Language.Haskell.TH as H
import Functorium.Declarations
import Functorium.Reification (fromTH)
import Functorium.Law
import Functorium.Law.Book
import Functorium.Law.Check
import qualified Functorium.LawTypes as T
import qualified Functorium.Term as Term

$(experiments [''Alt_RightDistributionWithApply, ''Alt_LeftCatch, ''Alt_AgreementWithAlternative,
               ''Alt_RightDistributionWithBind, ''Alt_RightDistributionWithMonad, ''Zip_Converse])

heads :: LawRef -> [(Term.Head,[Text])]
heads (LawRef (ClassOwner cls) _) =
  [(h,key) | decl <- instanceDecls (declaration cls), Just key <- [headKey decl], [Term.App h _] <- [instanceArguments decl]]
heads _ = []

knownHead :: LawRef -> [Text] -> Bool
knownHead ref key = length (filter ((==key) . snd) (heads ref)) == 1

observe :: forall f a. (Typeable f, Eq a, Show a)
        => Text -> Text -> Outcome -> Sides f a -> IO Observation
observe support input expected (Sides ref _ x y) = do
  let constructor = typeRepTyCon (typeRep (Proxy @f))
      identity = (Just (tyConPackage constructor), Just (tyConModule constructor), tyConName constructor)
      matches = [h | n <- Map.keys C.byGHC,
                  (H.namePackage n,H.nameModule n,H.nameBase n) == identity,
                  Right (Term.App h []) <- [fromTH (H.ConT n)]]
      result = if x == y then Agrees else Differs
  inst <- case [i | (h,i) <- heads ref, h `elem` matches] of
    [i] -> pure i
    _ -> fail ("No unique instance for " ++ show (ref,identity))
  unless (result == expected) (fail ("Unexpected result for " ++ show (ref,inst,x,y)))
  let witness = Observation (LawSubject ref) inst input support (Text.pack (show x)) (Text.pack (show y))
  unless (caseOutcome witness == result) (fail "The printed results do not preserve typed equality")
  pure witness

-- Render bindings from the very values passed to the generated equation.
-- Adjacent equal assignments share their right side as in "y = z = 0".
quoted3 :: (Show a,Show b,Show c,Eq r,Show r,Typeable f)
        => (a -> b -> c -> Sides f r) -> a -> b -> c -> IO Observation
quoted3 law x y z = do
  let sides@(Sides _ vars _ _) = law x y z
      bindings = zip vars [show x,show y,show z]
      group [] = []
      group ((v,t):rest) = let (same,more) = span ((==t) . snd) rest
                           in Text.intercalate " = " (map Text.pack (v:map fst same ++ [t])) : group more
  unless (length vars == 3) (fail "Wrong number of quoted inputs")
  observe "zip-lists" (Text.intercalate " and " (group bindings)) Differs sides

observeBook :: IO [Observation]
observeBook = do
  let reason = observe
      inc = (+1) :: Int -> Int
      n = 0 :: Int
      keep x = if x == n then Nothing else Just x
      dist = observe_Alt_RightDistributionWithApply
      catchLaw = observe_Alt_LeftCatch
      -- Each side starts with the same fresh state.
      run side = do
        ref <- newIORef False
        let action = do
              seen <- atomicModifyIORef' ref (\old -> (True,old))
              if seen then pure n else throwIO (ErrorCall "first call")
        try (side (dist (pure id) (pure inc) action)) :: IO (Either ErrorCall Int)
      attempt choice = try (choice (throwIO (ErrorCall "non-IO exception")) (pure n)) :: IO (Either ErrorCall Int)
      outcome = either (const "ErrorCall") show
      first (Sides _ _ a _) = a
      second (Sides _ _ _ b) = b
  a <- run first
  b <- run second
  let Sides r vs _ _ = dist (pure id) (pure inc) (pure n :: IO Int)
      failure = Sides r vs (outcome a) (outcome b) :: Sides IO String
  agreement <- traverse attempt (observe_Alt_AgreementWithAlternative @IO @Int)
  output <- sequenceA (catchLaw n (throwIO (ErrorCall "unused") :: IO Int))
  sequence
    [ quoted3 observe_Zip_Converse ([] :: [Int]) [n] [n]
    , reason "list-order"
        "a = [id], b = [succ], c = [0]" Agrees (dist [id] [inc] [n])
    , reason "one-function"
        "a = Nothing, b = Just succ, c = Just 0" Agrees (dist Nothing (Just inc) (Just n))
    , reason "constant-choice"
        "a = Identity id, b = Identity succ, c = Identity 0" Agrees (dist (Identity id) (Identity inc) (Identity n))
    , reason "argument-error"
        "a = Right id, b = Left 1, c = Left 2" Differs (dist (Right (id :: Int -> Int)) (Left (1::Int)) (Left 2))
    , reason "combined-errors"
        "a = pure id, b throws b, c throws c in ExceptT String Maybe" Differs
        (fmap T.runExceptions (dist (pure (id :: Int -> Int)) (T.raise "b") (T.raise "c")))
    , reason "retry"
        "a = pure id, b = pure succ, c throws once then returns 0" Differs failure
    , reason "append" "a = 0, b = [1]" Differs (catchLaw n [1])
    , reason "first-just" "a = 0, b = Just 1" Agrees (catchLaw n (Just 1))
    , reason "keep-identity" "a = 0, b = Identity 1" Agrees (catchLaw n (Identity 1))
    , reason "first-right" "a = 0, b = Left 1" Agrees (catchLaw n (Left (1::Int)))
    , reason "first-success" "a = 0, b = pure 1 in ExceptT String Maybe" Agrees
        (fmap T.runExceptions (catchLaw n (pure 1 :: T.Exceptions Int)))
    , reason "skip-fallback" "a = 0, b throws if run" Agrees output
    , reason "catch-range"
        "throw a non-IO exception, then return 0" Differs (fmap outcome agreement)
    , reason "reject-bind" "m = Just 0, n = Just 1, f rejects 0" Differs
        (observe_Alt_RightDistributionWithBind (Just n) (Just 1) keep)
    , reason "reject-monad" "m = Just 0, n = Just 1, f rejects 0" Differs
        (observe_Alt_RightDistributionWithMonad (Just n) (Just 1) keep)
    , reason "pure-bind" "m = [0], n = [1], f = pure" Agrees (observe_Alt_RightDistributionWithBind [n] [1] pure)
    , reason "pure-monad" "m = [0], n = [1], f = pure" Agrees (observe_Alt_RightDistributionWithMonad [n] [1] pure)
    ]
