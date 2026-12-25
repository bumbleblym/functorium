{-# LANGUAGE OverloadedStrings #-}
module Printer (checkPrinter) where

import Control.Monad (forM_)
import Data.Either (isLeft)
import Data.List.NonEmpty (NonEmpty (..))
import Functorium.Model
import Laws (check)

checkPrinter :: IO ()
checkPrinter = do
  let quoted = either (error . show) Ref . builtin
      dot = quoted "."
      apply = Ref (MethodRef Applicative "<*>")
      mapping = quoted "<$>"
      unit = quoted "()"
      lam v = Lambda (v :| [])
      pretty = renderExpr operator
      -- Equal precedences with conflicting or absent associativity.
      custom (Local "##") = Just (Operator 4 AssociatesRight)
      custom (Local "==") = Just (Operator 4 NonAssociative)
      custom r = operator r
      eq = Ref (Local "==")
      otherOp = Ref (Local "##")
  forM_
    [ (dot, "(.)")
    , (dot :@ "f", "(f .)")
    , (lam "x" (dot :@ "x" :@ "f"), "(. f)")
    , (lam "x" (dot :@ "x" :@ ("g" :@ "x")), "\\x -> x . g x")
    , (dot :@ "f" :@ (dot :@ "g" :@ "h"), "f . g . h")
    , (dot :@ (dot :@ "f" :@ "g") :@ "h", "(f . g) . h")
    , (dot :@ (dot :@ "f" :@ "g"), "((f . g) .)")
    , (dot :@ "f" :@ "g" :@ "x", "(f . g) x")
    , ("f" :@ ("g" :@ "x") :@ "y", "f (g x) y")
    , (apply :@ (mapping :@ "f" :@ "a") :@ "b", "f <$> a <*> b")
    , (apply :@ "f" :@ (apply :@ "g" :@ "x"), "f <*> (g <*> x)")
    , (mapping :@ (dot :@ "f" :@ "g") :@ "x", "f . g <$> x")
    , (dot :@ "f" :@ (mapping :@ "g" :@ "x"), "f . (g <$> x)")
    , (lam (Lazy (Match (either (error . show) id (builtin "(,)")) [Wildcard,"d"]))
         (quoted "(,)" :@ "d" :@ unit), "\\ ~(_, d) -> (d, ())")
    , ("h" :@ lam "x" "x", "h (\\x -> x)")
    , (quoted ":" :@ "x" :@ quoted "[]", "x : []")
    ] $ \(term,expected) -> check ("print " ++ show expected) (pretty term == expected)
  check "mixed associativity on both sides and non-associative operators" $
    map (renderExpr custom)
      [apply :@ (otherOp :@ "x" :@ "y") :@ "z",otherOp :@ "x" :@ (apply :@ "y" :@ "z"),
       eq :@ (eq :@ "x" :@ "y") :@ (eq :@ "y" :@ "z")] ==
      ["(x ## y) <*> z","x ## (y <*> z)","(x == y) == (y == z)"]
  let vars = ForAll ("x" :| ["y"])
      law ps x = Law "Scope" ps (x :| ["y", "x"])
      local = Ref (Local "f")
      valid = law [vars,Define "f" (lam "a" "a"),Assuming "x" "y"] (local :@ "x")
  check "definition and premise scope across an equality chain" $
    validateLaw valid == Right valid &&
    equation valid == "let f = \\a -> a in\nx = y  ⇒  f x = y = x"
  forM_
    [ law [] "x", law [vars] "typo", law [vars,vars] "x"
    , law [vars] (lam "x" "x"), law [vars] (Lambda ("a" :| ["a"]) "a")
    , law [vars] (lam "a" "a" :@ "a"), law [vars,Strict "z"] "x"
    , law [vars,Assuming "x" "z"] "x", law [vars,Define "f" local] local
    , law [vars,Define "f" "x"] "f", law [vars] (Ref (Local "x"))
    , law [vars,Define "bad name" "x"] "y", law [vars,Define "f" "x",Define "f" "y"] "x"
    , law [vars] (lam (Match (MethodRef Functor "fmap") ["a"]) "a")
    , law [vars,Define "f" (lam "a" "a")] "a"
    ] $ \invalid -> check ("reject " ++ show invalid) (isLeft (validateLaw invalid))
