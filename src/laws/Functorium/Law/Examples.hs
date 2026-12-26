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
import Data.Typeable (Typeable, typeRep, typeRepTyCon, tyConName)
import Functorium.Declarations
import Functorium.Law
import Functorium.Law.Book
import Functorium.Law.Check
import qualified Functorium.LawTypes as T
import qualified Functorium.Term as Term

$(experiments [''Alt_RightDistributionWithApply, ''Alt_LeftCatch, ''Alt_AgreementWithAlternative,
               ''Alt_RightDistributionWithBind, ''Alt_RightDistributionWithMonad, ''Zip_Converse])

heads :: LawRef -> [(Text,Text)]
heads (LawRef (ClassOwner cls) _) =
  [(Text.takeWhile (/=' ') (Term.renderTerm arg),
    Term.renderConstraint (Term.Class (className cls) [arg]))
  | decl <- instanceDecls (declaration cls), [arg] <- [instanceArguments decl]]
heads _ = []

knownHead :: LawRef -> Text -> Bool
knownHead ref key = length (filter ((==key) . snd) (heads ref)) == 1

observe :: forall f a. (Typeable f, Eq a, Show a)
        => Support -> Text -> Outcome -> Sides f a -> IO LawCase
observe support input expected (Sides ref _ x y) = do
  let constructor = typeRepTyCon (typeRep (Proxy @f))
      nameOf | constructor == typeRepTyCon (typeRep (Proxy @[])) = "[]"
             | otherwise = Text.pack (tyConName constructor)
      result = if x == y then Agrees else Differs
  inst <- case [i | (n,i) <- heads ref, n == nameOf] of
    [i] -> pure i
    _ -> fail ("No unique instance for " ++ show (ref,nameOf))
  unless (result == expected) (fail ("Unexpected result for " ++ show (ref,inst,x,y)))
  let witness = LawCase ref inst input support (Text.pack (show x)) (Text.pack (show y))
  unless (caseOutcome witness == result) (fail "The printed results do not preserve typed equality")
  pure witness

-- Render bindings from the very values passed to the generated equation.
-- Adjacent equal assignments share their right side as in "y = z = 0".
quoted3 :: (Show a,Show b,Show c,Eq r,Show r,Typeable f)
        => (a -> b -> c -> Sides f r) -> a -> b -> c -> IO LawCase
quoted3 law x y z = do
  let sides@(Sides _ vars _ _) = law x y z
      bindings = zip vars [show x,show y,show z]
      group [] = []
      group ((v,t):rest) = let (same,more) = span ((==t) . snd) rest
                           in Text.intercalate " = " (map Text.pack (v:map fst same ++ [t])) : group more
  unless (length vars == 3) (fail "Wrong number of quoted inputs")
  observe ByQuotation (Text.intercalate " and " (group bindings)) Differs sides

observeBook :: IO [LawCase]
observeBook = do
  let reason why = observe (ByReason why)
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
      rejection = reason "The first choice commits to 0 before binding. Choosing after binding recovers with 1."
      single = reason "With a single function result per element, both expressions preserve list order."
  a <- run first
  b <- run second
  let Sides r vs _ _ = dist (pure id) (pure inc) (pure n :: IO Int)
      failure = Sides r vs (outcome a) (outcome b) :: Sides IO String
  agreement <- traverse attempt (observe_Alt_AgreementWithAlternative @IO @Int)
  output <- sequenceA (catchLaw n (throwIO (ErrorCall "unused") :: IO Int))
  sequence
    [ quoted3 observe_Zip_Converse ([] :: [Int]) [n] [n]
    , reason "List application visits each function in order."
        "a = [id], b = [succ], c = [0]" Agrees (dist [id] [inc] [n])
    , reason "Only the second function is present."
        "a = Nothing, b = Just succ, c = Just 0" Agrees (dist Nothing (Just inc) (Just n))
    , reason "Choice always keeps the first value."
        "a = Identity id, b = Identity succ, c = Identity 0" Agrees (dist (Identity id) (Identity inc) (Identity n))
    , reason "The failed application keeps the argument error. Distributed choice keeps the second error."
        "a = Right id, b = Left 1, c = Left 2" Differs (dist (Right (id :: Int -> Int)) (Left (1::Int)) (Left 2))
    , reason "Distributed choice concatenates both errors."
        "a = pure id, b throws b, c throws c in ExceptT String Maybe" Differs
        (fmap T.runExceptions (dist (pure (id :: Int -> Int)) (T.raise "b") (T.raise "c")))
    , reason "The distributed expression retries the action after its first exception."
        "a = pure id, b = pure succ, c throws once then returns 0" Differs failure
    , reason "List choice appends the second list." "a = 0, b = [1]" Differs (catchLaw n [1])
    , reason "Just 0 succeeds immediately." "a = 0, b = Just 1" Agrees (catchLaw n (Just 1))
    , reason "Identity selects its first argument." "a = 0, b = Identity 1" Agrees (catchLaw n (Identity 1))
    , reason "A Right value succeeds immediately." "a = 0, b = Left 1" Agrees (catchLaw n (Left (1::Int)))
    , reason "The first action returns Right 0." "a = 0, b = pure 1 in ExceptT String Maybe" Agrees
        (fmap T.runExceptions (catchLaw n (pure 1 :: T.Exceptions Int)))
    , reason "The fallback is never executed." "a = 0, b throws if run" Agrees output
    , reason "Alt IO catches SomeException. Alternative IO catches only IO exceptions, so ErrorCall escapes."
        "throw a non-IO exception, then return 0" Differs (fmap outcome agreement)
    , rejection "m = Just 0, n = Just 1, f rejects 0" Differs
        (observe_Alt_RightDistributionWithBind (Just n) (Just 1) keep)
    , rejection "m = Just 0, n = Just 1, f rejects 0" Differs
        (observe_Alt_RightDistributionWithMonad (Just n) (Just 1) keep)
    , single "m = [0], n = [1], f = pure" Agrees (observe_Alt_RightDistributionWithBind [n] [1] pure)
    , single "m = [0], n = [1], f = pure" Agrees (observe_Alt_RightDistributionWithMonad [n] [1] pure)
    ]
