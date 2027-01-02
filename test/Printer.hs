-- Printer fixtures run once. Skip optimising the literal term trees.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
{-# LANGUAGE OverloadedStrings #-}
module Printer (checkPrinter) where

import Control.Monad (forM_)
import Data.Either (isLeft)
import Data.List.NonEmpty (NonEmpty (..))
import Functorium hiding (catalogue)
import Laws (check)

checkPrinter :: Catalogue -> IO ()
checkPrinter catalogue = do
  let quoted = Ref . builtin
      dot = quoted QDot
      apply = Ref (MethodRef Applicative "<*>")
      mapping = quoted QMap
      unit = quoted QUnit
      lam v = Lambda (v :| [])
      pretty = renderTerm operator
      -- Equal precedences with conflicting or absent associativity.
      custom (Local "-") = Just (Operator 6 AssociatesLeft)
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
    , (apply :@ (apply :@ "f" :@ "g") :@ "x", "f <*> g <*> x")
    , (apply :@ "f" :@ (apply :@ "g" :@ "x"), "f <*> (g <*> x)")
    , (mapping :@ (dot :@ "f" :@ "g") :@ "x", "f . g <$> x")
    , (dot :@ "f" :@ (mapping :@ "g" :@ "x"), "f . (g <$> x)")
    , (lam (Lazy (Match (builtin QPair) [Wildcard,"d"]))
         (quoted QPair :@ "d" :@ unit), "\\ ~(_, d) -> (d, ())")
    , ("h" :@ lam "x" "x", "h (\\x -> x)")
    , (quoted QCons :@ "x" :@ quoted QNil, "x : []")
    ] $ \(term,expected) -> check ("print " ++ show expected) (pretty term == expected)
  check "only quoted subtraction excludes a right section" $
    pretty (lam "x" (quoted QMinus :@ "x" :@ "y")) == "\\x -> x - y" &&
    renderTerm custom (lam "x" (Ref (Local "-") :@ "x" :@ "y")) == "(- y)"
  let leftTree = dot :@ (dot :@ "f" :@ "g") :@ "h"
      rightTree = dot :@ "f" :@ (dot :@ "g" :@ "h")
  check "contrast both associations only inside the conclusion" $
    equation (Law "both" [] (Conclusion leftTree "k" [rightTree])) ==
      "(f . g) . h ≡ k ≡ f . (g . h)" &&
    equation (Law "one" [Strict leftTree] (Conclusion rightTree "k" [])) ==
      "strict (f . g) . h  ⇒  f . g . h ≡ k"
  let bindOp = Ref (MethodRef Monad ">>=")
      assoc l r = equation (Law "Associativity" [] (Conclusion l r []))
      lhs = bindOp :@ (bindOp :@ "m" :@ "f") :@ "g"
      rhs = bindOp :@ "m" :@ lam "x" (bindOp :@ ("f" :@ "x") :@ "g")
  check "face the opposite operand, including a lambda body" $
    assoc lhs rhs == "(m >>= f) >>= g ≡ m >>= (\\x -> f x >>= g)" &&
    assoc lhs ("k" :@ rhs) == "m >>= f >>= g ≡ k (m >>= (\\x -> f x >>= g))" &&
    assoc lhs lhs == "m >>= f >>= g ≡ m >>= f >>= g"
  check "leave longer chains inside the facing operands minimal" $
    assoc (apply :@ (apply :@ (apply :@ "u" :@ "v") :@ "w") :@ "x")
          (apply :@ "u" :@ (apply :@ "v" :@ "w")) ==
       "(u <*> v <*> w) <*> x ≡ u <*> (v <*> w)"
  check "mixed associativity on both sides and non-associative operators" $
    map (renderTerm custom)
      [apply :@ (otherOp :@ "x" :@ "y") :@ "z",otherOp :@ "x" :@ (apply :@ "y" :@ "z"),
       eq :@ (eq :@ "x" :@ "y") :@ (eq :@ "y" :@ "z")] ==
      ["(x ## y) <*> z","x ## (y <*> z)","(x == y) == (y == z)"]
  let vars = ForAll ("x" :| ["y"])
      law ps x = Law "Scope" ps (Conclusion x "y" ["x"])
      local = Ref (Local "f")
      valid = law [vars,Define "f" (lam "a" "a"),Assuming "x" "y"] (local :@ "x")
  check "definition and premise scope across an equality chain" $
    validateLaw valid == Right valid &&
    equation valid == "let f = \\a -> a in\nx ≡ y  ⇒  f x ≡ y ≡ x"
  forM_
    [ law [] "x", law [vars] "typo", law [vars,vars] "x"
    , law [vars] (lam "x" "x"), law [vars] (Lambda ("a" :| ["a"]) "a")
    , law [vars] (lam "a" "a" :@ "a"), law [vars,Strict "z"] "x"
    , law [vars,Assuming "x" "z"] "x", law [vars,Define "f" local] local
    , law [vars,Define "f" "x"] "f", law [vars] (Ref (Local "x"))
    , law [vars,Define "bad name" "x"] "y", law [vars,Define "f" "x",Define "f" "y"] "x"
    , law [vars] (lam (Match (MethodRef Functor "fmap") ["a"]) "a")
    , law [vars,Define "f" (lam "a" "a")] "a"
    , law [vars,ForAll ("z" :| [])] "x", law [vars,Define "f" "x"] "x"
    , law [vars] (lam "a" "x"), law [vars] (lam (Match (builtin QPair) ["a","b"]) "a")
    , law [vars] (lam (Match (builtin QJust) []) "x")
    , law [vars] (lam (Match (builtin QPair) ["a"]) "a")
    , law [vars] (lam (Match (builtin QJust) ["a",Wildcard]) "a")
    , law [vars] (quoted QJust :@ "x" :@ "y"), law [vars] (unit :@ "x")
    ] $ \invalid -> check ("reject " ++ show invalid) (isLeft (validateLaw invalid))
  forM_ [minBound .. maxBound] $ \q -> do
    let use = law [vars] (quoted q)
    check ("registered quotation " ++ show q) (validateLaw use == Right use)
  check "duplicate law names are scoped to a declaration" $
    isLeft (uniqueLaws [valid,valid]) && uniqueLaws [valid] == Right [valid]
  let impostor n k = Builtin n (Global "Different.Module" k)
      chain d i = Law "Inverse" []
        (Conclusion (Ref d :@ Ref (MethodRef Representable "index") :@ Ref (MethodRef Representable "tabulate")) (Ref i) [])
  check "same spelling from another module has no special meaning" $
    operator (impostor "." Nothing) == Nothing &&
    pretty (Ref (impostor "(,)" (Just 2)) :@ "a" :@ "b") == "(,) a b" &&
    inversePair (chain (impostor "." Nothing) (builtin QId)) == Nothing &&
    inversePair (chain (builtin QDot) (impostor "id" Nothing)) == Nothing &&
    isLeft (validateLaw (chain (builtin QDot) (impostor "id" Nothing)))
  let sets = [s | s <- lawSets catalogue, case lawSetId s of ExternalSet{} -> False; _ -> True]
  check "duplicate or omitted transformation sets are rejected" $
    isLeft (validateLawSets (sets ++ sets)) &&
    isLeft (validateLawSets (drop 1 sets))
