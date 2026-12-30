{-# LANGUAGE OverloadedStrings #-}
module Main where
import Control.Monad (unless)
import Functorium.Dual (dual)
import Functorium.Variance
import Functorium.Law.Syntax
import Functorium.Law.Typing
import Functorium.Ty
import Data.Either (isLeft, isRight)
import Data.List (sort)
import Functorium.Universe (universe)
import Data.List.NonEmpty (NonEmpty(..))

main :: IO ()
main = do
  -- Quantify over the independent Boolean product. Testing only the
  -- exported list would let a missing variance validate its own image.
  let table = VarianceF <$> universe <*> universe
      faithful values lookupAt =
        sort values == sort table &&
        and [lookupAt v Positive == p && lookupAt v Negative == n &&
             tabulate (lookupAt v) == v && dual v == VarianceF n p
            | v@(VarianceF p n) <- values]
  unless (faithful variances index && not (faithful (drop 1 variances) index) &&
          not (faithful variances (\v -> index v . dual)))
    (fail "Variance must preserve both directions exactly once")
  let x = Variable "x"
      a = singletonName 'a'
      v = App (Var a) []
      one = unit Product
      zero = unit Sum
      poly = Signature (quantifyTy Universal [Binder a Type] (fun v v))
      bad = Ref (Signature zero)
      ident = Lambda ("y" :| []) "y"
      local = Ref (Definition "f")
      law ps = Law "identity" (ForAll ("x" :| []) : ps)
      typed ps l r rs = checkLaw (fun one one) (law ps (Conclusion l r rs))
  unless (isRight (typed [Define "f" ident] (local :@ x) x [Ref poly :@ x]) &&
          isRight (typed [Define "f" ident,Assuming (local :@ bad) bad] (local :@ x) x []))
    (fail "Polymorphic reference or local definition failed")
  unless (all isLeft
    [typed [] x x [bad], typed [] bad bad [], typed [] (x :@ x) x [],
     typed [] (Ref (Signature (fun zero one)) :@ x) x [],
     typed [Assuming bad x] x x [], typed [Define "f" local] x x [],
     typed [Define "f" (Lambda ("z" :| []) ("z" :@ "z"))] x x [],
     typed [] (Lambda (Match (Signature (fun zero zero)) ["z"] :| []) "z" :@ x) x [],
     checkLaw (fun v one) (law [] (Conclusion x x []))])
    (fail "Ill-typed law accepted")
