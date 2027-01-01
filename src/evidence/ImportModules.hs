{-# LANGUAGE OverloadedStrings #-}
-- GHC -F preprocessor. Import every exposed module in the dependency
-- closure before discovery. Re-exports use the exposing module's name.
import Control.Monad (unless, when)
import qualified Data.ByteString.Char8 as B
import Data.List (sort)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Distribution.Fields (Field(..),FieldLine(..),Name(..),SectionArg(..),readFields)
import Distribution.Parsec (explicitEitherParsec, parsec, parsecCommaList)
import Distribution.Types.Dependency (depPkgName)
import Distribution.Types.PackageName (unPackageName)
import GHC.Unit.Database
import GHC.Unit.Types (unitIdString,wiredInUnitIds)
import System.Environment (getArgs,lookupEnv)
import System.FilePath ((</>),splitSearchPath)
import System.Process (readProcess)

roots :: B.ByteString -> Either String [String]
roots src = case readFields src of
  Left err -> Left (show err)
  Right fs -> case [B.unlines [s | FieldLine _ s <- body]
                   | Section (Name _ "common") [SecArgName _ "ecosystem"] fields <- fs
                   , Field (Name _ "build-depends") body <- fields] of
    [deps] -> map (unPackageName . depPkgName) <$>
      explicitEitherParsec (parsecCommaList parsec) (B.unpack deps)
    _ -> Left "Expected one ecosystem dependency field"

-- The Nix library builds use a separate Cabal package database. In the
-- development shell the compiler's global cache includes dependencies.
installed :: IO [DbUnitInfo]
installed = do
  global <- takeWhile (/= '\n') <$> readProcess "ghc" ["--print-global-package-db"] ""
  scoped <- lookupEnv "FUNCTORIUM_PACKAGE_DB"
  extra <- lookupEnv "GHC_PACKAGE_PATH"
  let paths = global : maybe (maybe [] splitSearchPath extra) pure scoped
  concat <$> mapM (readPackageDbForGhc . (</> "package.cache")) (filter (\p -> p /= "." && p /= "") paths)

data Unit = Unit { identifier :: String, package :: String, mainLibrary :: Bool, dependencies :: [String], exposed :: [String] }
  deriving (Eq,Show)

unit :: DbUnitInfo -> Unit
unit u = Unit (B.unpack (unitId u)) (B.unpack (unitPackageName u)) (unitComponentName u == Nothing)
              (map B.unpack (unitDepends u)) (map (B.unpack . fst) (unitExposedModules u))

closure :: [Unit] -> [String] -> Either String [Unit]
closure database packages = traverse root packages >>= walk Map.empty
  where
    db = Map.fromList [(identifier u,u) | u <- database]
    root name = case [u | u <- Map.elems db, mainLibrary u, package u == name] of
      [u] | not (null (exposed u)) -> Right (identifier u)
      _ -> Left ("Expected one installed evidence root with exposed modules: " ++ name)
    walk seen [] = Right (Map.elems seen)
    walk seen (key:pending)
      | Map.member key seen = walk seen pending
      | Just u <- Map.lookup key db = walk (Map.insert key u seen) (dependencies u ++ pending)
      | otherwise = Left ("Missing installed dependency " ++ key)

-- TH reports wired-in names under their unversioned unit identity.
unitIds :: Unit -> [String]
unitIds u = identifier u : [package u | package u `elem` wired]
  where wired = map unitIdString wiredInUnitIds

units :: [Unit] -> [(String,String)]
units us = Set.toList (Set.fromList [(key,package u) | u <- us, key <- unitIds u])

aliases :: [Unit] -> [(String,String,String)]
aliases us = [(p,m,"Exposed" ++ show i) | (i,(p,m)) <- zip [1::Int ..] entries]
  where entries = sort [(package u,m) | u <- us, m <- exposed u]

preprocess :: [Unit] -> FilePath -> String -> String
preprocess us original src = unlines $
    ("{-# LINE 1 " ++ show original ++ " #-}") : concatMap emit (lines src)
  where
    modules = aliases us
    emit "-- Import exposed modules here." =
      ["import qualified " ++ show p ++ " " ++ m ++ " as " ++ a | (p,m,a) <- modules]
    emit "  -- Read the installed closure." =
      ["  let exposedModules = " ++ show modules, "      installedUnits = " ++ show (units us)]
    emit "-- Class imports." =
      ["installedImports = " ++ show [(unitIds u, package u, exposed u) | u <- us]]
    emit line = [line]

main :: IO ()
main = do
  [original,input,output] <- getArgs
  deps <- either fail pure . roots =<< B.readFile "functorium-evidence.cabal"
  when (null deps) (fail "Empty evidence roots")
  database <- installed
  us <- either fail pure (closure (map unit database) deps)
  let selected = Set.fromList (map identifier us)
      expected = Set.fromList [(B.unpack (unitPackageName u),B.unpack name)
                             | u <- database, Set.member (B.unpack (unitId u)) selected,
                               (name,_) <- unitExposedModules u]
      actual = Set.fromList [(p,m) | (p,m,_) <- aliases us]
  unless (expected == actual) (fail "Qualified imports disagree with exposed modules in the installed closure")
  writeFile output . preprocess us original =<< readFile input
