{-# LANGUAGE OverloadedStrings #-}
-- | The public inventory from GHCi is independent of the stored module
-- slots. ':browse' retains methods inside their class declarations.
module Functorium.Law.Inventory (inventory) where

import Control.Monad (forM_, unless)
import Data.Char (isUpper,isLower)
import Data.Either (isLeft)
import Data.List (sort,nub)
import qualified Data.Map.Strict as M
import Data.Text (Text)
import qualified Data.Text as T
import Functorium.Identifiers (classKey,packageName)
import Functorium.Law.Reading
import Functorium.Law.Source
import System.Exit (ExitCode(..))
import System.Process (readProcessWithExitCode)

type Exports = M.Map Text ([Text],M.Map Text [Text])

unqualify :: Text -> Text
unqualify label = stripModule $ case T.breakOn ":" (T.dropAround (`elem` ("()" :: String)) label) of
  (prefix,rest) | starts isLower prefix, starts isUpper (T.drop 1 rest) -> T.drop 1 rest
  _ -> T.dropAround (`elem` ("()" :: String)) label
  where
    starts f = maybe False (f . fst) . T.uncons
    stripModule s = case T.breakOn "." s of
      (p,r) | starts isUpper p, not (T.null r) -> stripModule (T.tail r)
      _ -> s

declarations :: [Text] -> ([Text],M.Map Text [Text])
declarations [] = ([],M.empty)
declarations (ln:rest)
  | Just cls <- T.stripPrefix "class " ln
  , name:_ <- T.words (last (T.splitOn "=> " cls)) =
      let who = unqualify name
          (body,other) = span (T.isPrefixOf " ") rest
          (values,classes) = declarations other
      in (values,M.insert who (concatMap signature body) classes)
  | otherwise =
      let additional
            | T.isPrefixOf "data " ln || T.isPrefixOf "newtype " ln =
                concatMap signature (drop 1 (T.split (\x -> x == '{' || x == ',') ln))
            | T.isPrefixOf " " ln = []
            | otherwise = signature ln
          (values,classes) = declarations rest
      in (additional ++ values,classes)
  where
    signature s = case T.words s of
      name:"::":_ | let k = unqualify name, Just (c,_) <- T.uncons k,
                     not (isUpper c || c == ':') -> [k]
      _ -> []

parseExports :: [Text] -> Exports
parseExports [] = M.empty
parseExports (ln:rest)
  | Just key <- T.stripPrefix "@" ln =
      let (body,other) = break (T.isPrefixOf "@") rest
      in M.insert key (declarations body) (parseExports other)
  | otherwise = parseExports rest

check :: [ModuleF p] -> Exports -> Either String ()
check rows exports = do
  unless (sort (map modName rows) == M.keys exports) (Left "Missing or repeated module reading")
  let hierarchy = [last (T.splitOn "/" (classKey (clsName c))) | m <- rows, c <- modClasses m]
  forM_ rows $ \m -> do
    let key = modName m
        (fs,cs) = exports M.! key
        slots = sort (map fst (modFunctions m))
        more = sort [(k,sort (map fst methods)) | OtherClass k _ methods <- modAdditional m]
        extra = [(k,sort (nub methods)) | (k,methods) <- M.toList cs,k `notElem` hierarchy]
        compareSlots kind a b = unless (a == b)
          (Left (T.unpack key ++ " " ++ kind ++ " inventory changed: " ++ show a ++ " /= " ++ show b))
    compareSlots "function" slots (sort (nub fs))
    compareSlots "class" more extra

inventory :: IO ()
inventory = do
  let example = parseExports ["@Example","class Public.C t => Other t where","  op :: t -> t",
            "newtype Box a = B {field :: a}","Data.Example.fun :: Int"]
      extra = OtherClass "Other" (Just []) [("op",Just [])]
      sample = ModuleDocs "Example" [] [] [] [] [extra] [("fun",Just []),("field",Just [])]
      verify rows = check rows example
  either fail pure (verify [sample])
  unless (all (isLeft . verify) [[sample {modFunctions=[]}],[sample {modAdditional=[extra,extra]}],
          [sample {modAdditional=[OtherClass "Other" Nothing []]}],[sample,sample],[]])
    (fail "Accepted a missing or repeated class, method, function or module")
  Source rs _ _ _ <- load "src/laws"
  let rows = [(packageName p,m) | ModuleReading p _ m <- rs]
      group = M.fromListWith (flip (++)) [(p,[modName m]) | (p,m) <- rows]
      arg "base" _ = "base"
      arg p names = p <> " (" <> T.intercalate ", " names <> ")"
      flags = ["-v0","-ignore-dot-ghci","-hide-all-packages"] ++
              concat [["-package",T.unpack (arg p names)] | (p,names) <- M.toList group]
      command m = ["putStrLn \"@" <> modName m <> "\" ",":browse " <> modName m]
      input = T.unlines (":set -dppr-cols=100000":concatMap (command . snd) rows)
  (rc,out,err) <- readProcessWithExitCode "ghci" flags (T.unpack input)
  unless (rc == ExitSuccess && not ("error:" `T.isInfixOf` T.toLower (T.pack err))) (fail err)
  either fail pure (check (map snd rows) (parseExports (T.lines (T.pack out))))
  putStrLn "Verified exported function and class slots against GHC"
