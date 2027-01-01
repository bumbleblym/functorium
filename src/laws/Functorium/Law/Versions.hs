{-# LANGUAGE OverloadedStrings #-}
-- | Compare the reading's package dependencies at three release lines.
module Functorium.Law.Versions (versions,controls) where

import Control.Monad (forM,unless)
import Data.Aeson
import Data.Aeson.Types (parseEither)
import Data.Char (isDigit)
import Data.Either (isLeft)
import Data.Foldable (toList)
import Data.List (transpose)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.Encoding as UTF8
import Functorium.Identifiers (packageName,Package(ExternalPackage))
import Functorium.Law.Reading
import Functorium.Law.Source
import Functorium.Law.Locate (fetch, parallel)
import System.Process (readProcess)
import System.FilePath ((</>))

packages :: Source -> [Text]
packages (Source rs old waiting _) =
  let allRows = rs ++ old
      through = [p | r <- allRows, Quote _ (Just p) <- toList r]
      targets = [pin d | DocumentReading d <- allRows] ++ map snd waiting ++ through
  in S.toList (S.fromList ([packageName pkg | ModuleReading pkg _ _ <- allRows] ++
                           [name | p <- targets, Just name <- [packageOf p]]))

-- Hackage lists deprecated versions too. Compare every dotted component
-- numerically and refuse incomplete release feeds.
latest :: [Text] -> Either String Text
latest [] = Left "Empty Hackage release list"
latest releases = do
  let number t | T.null t || not (T.all isDigit t) = Left ("Malformed release " ++ T.unpack t)
               | otherwise = Right (read (T.unpack t) :: Integer)
  nums <- traverse (traverse number . T.splitOn ".") releases
  pure (snd (maximum (zip nums releases)))

-- The boot package set follows the selected compiler. Read its database
-- when nixpkgs does not supply a distinct derivation.
nixpkgs :: Text -> [Text] -> IO [Text]
nixpkgs ref names = do
  let hs = "(builtins.getFlake \"github:" <> ref <> "\").legacyPackages.${builtins.currentSystem}.haskellPackages"
      expression = "let hs = " <> hs <> "; in builtins.map (k: hs.${k}.version or null) [" <>
                   T.unwords (map (T.pack . show) names) <> "]"
      command args expr = readProcess "nix" (args ++ ["--impure","--expr",T.unpack expr]) ""
  raw <- command ["eval","--json"] expression
  found <- either fail pure (eitherDecodeStrict' (UTF8.encodeUtf8 (T.pack raw)))
  unless (length found == length names) (fail "Incomplete nixpkgs package query")
  ghc <- if Nothing `elem` found then do
            compiler:_ <- lines <$> command ["build","--no-link","--print-out-paths"] (hs <> ".ghc")
            pure compiler
         else pure ""
  forM (zip names found) $ \(name,entry) -> case entry of
    Just v -> pure v
    Nothing -> do
      out <- readProcess (ghc </> "bin/ghc-pkg")
        ["--global","--no-user-package-db","field",T.unpack name,"version","--simple-output"] ""
      case words out of
        [v] -> pure (T.pack v)
        _ -> fail ("Ambiguous or absent package " ++ T.unpack name)

versions :: IO ()
versions = do
  root <- decodeFile "flake.lock"
  let lock o = do
        nodes <- o .: "nodes"
        base <- nodes .: "root" >>= (.: "inputs") >>= (.: "nixpkgs")
        node <- nodes .: base
        orig <- node .: "original"
        repo <- (\owner name -> owner <> "/" <> name) <$> orig .: "owner" <*> orig .: "repo"
        (,,) repo <$> orig .: "ref" <*> (node .: "locked" >>= (.: "rev"))
      request url = fetch "text" [url] >>= either fail pure . eitherDecodeStrict' . UTF8.encodeUtf8
      hackage n = do
        releases <- request ("https://hackage-content.haskell.org/package/" <> n <> ".json")
        either fail pure (latest (M.keys (releases :: M.Map Text Text)))
  (repo,branch,locked) <- either fail pure (parseEither lock root)
  response <- request ("https://api.github.com/repos/" <> repo <> "/commits/" <> branch)
  current <- either fail pure (parseEither (.: "sha") response)
  names <- packages <$> load "src/laws"
  pinned <- nixpkgs (repo <> "/" <> locked) names
  now <- if current == locked then pure pinned else nixpkgs (repo <> "/" <> current) names
  latestVersions <- parallel hackage names
  putStrLn (T.unpack (repo <> " " <> branch <> "   locked " <> locked <> "   current " <> current))
  let columns = zipWith (:) ["Package","Locked nixpkgs","Current nixpkgs","Hackage"]
                   [names,pinned,now,latestVersions]
      padded column = map (T.justifyLeft (maximum (map T.length column)) ' ') column
  mapM_ (putStrLn . T.unpack . T.stripEnd . T.intercalate "  ") (transpose (map padded columns))

controls :: IO ()
controls = do
  let header = Quote "q" (Just (ModuleSource "via" "2" "B"))
      reading = ModuleReading (ExternalPackage "owner") "1" (ModuleDocs "A" [header] [] [] [] [] [])
      pins = [("u",ReleaseFile "unread" "3" "README"),("decoy",Doi "not-a-package" "hash")]
  unless (packages (Source [reading] [] pins M.empty) == ["owner","unread","via"] &&
          latest ["2.9","2.10.1"] == Right "2.10.1" &&
          all (isLeft . latest) [[],["1.1","1.preview"],["3."]])
    (fail "Invalid release feed or package dependency projection")
