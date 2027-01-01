{-# LANGUAGE OverloadedStrings #-}
{-# OPTIONS_GHC -Werror=incomplete-patterns #-}
-- | Local source proof and its smaller, text-free catalogue input.
module Functorium.Law.Locate
  ( locate, sourceControls, printSubjects, prove, collect, external, printRecord, reviewed, address, fetch, parallel ) where

import Control.Exception (bracket,throwIO)
import Control.Concurrent (forkFinally, newEmptyMVar, putMVar, takeMVar)
import Data.Aeson.Types (parseEither)
import qualified Data.ByteString as BS
import Data.Either (isLeft)
import Data.Char (isDigit)
import System.IO (openBinaryTempFile,hClose,utf8)
import GHC.IO.Encoding (getLocaleEncoding,setLocaleEncoding)
import System.IO.Error (tryIOError)
import Control.Monad (forM, forM_, filterM, unless, when)
import Data.Aeson
import qualified Data.ByteString.Lazy.Char8 as BL
import Data.Foldable (toList)
import Data.List (nub,sort)
import qualified Data.Map.Strict as M
import Data.Maybe (fromMaybe, isJust, isNothing)
import Data.Text (Text)
import qualified Data.Text as T
import qualified Data.Text.IO as T
import qualified Data.Text.Encoding as UTF8
import Functorium.Identifiers (Package(ExternalPackage),packageName)
import Functorium.Law.Reading hiding (unread, site, quotationText)
import Functorium.Law.Record hiding (address)
import Functorium.Law.Source
import Functorium.Law.Facts (Proposition, CreditF, Selection)
import System.Directory (createDirectory,removePathForcibly,doesFileExist, listDirectory, removeFile, getTemporaryDirectory)
import System.Environment (getEnv,lookupEnv)
import System.FilePath ((</>),normalise,splitDirectories,isAbsolute)
import System.Process (readProcess)

type Manifest = (FilePath, M.Map Text FilePath, FilePath, FilePath)
type Baseline = M.Map Text Context
type Editions = M.Map Pin [(Text,Text)]
data File = SourceFile Text Text [(Int,Text,Text)]

manifest :: IO Manifest
manifest = getEnv "FUNCTORIUM_PROOF" >>= decodeFile

-- Compiler subprocess pipes inherit the process locale. A Nix builder
-- may have only the C locale, even when the sources contain Unicode.
withSourceEncoding :: IO a -> IO a
withSourceEncoding action = bracket getLocaleEncoding setLocaleEncoding (const (setLocaleEncoding utf8 >> action))

readSource :: FilePath -> IO Text
readSource file = UTF8.decodeUtf8 <$> BS.readFile file

-- Haskell source layout and package version both come from Cabal.
distribution :: FilePath -> Text -> FilePath -> IO (Text,[FilePath])
distribution reader pkg root = do
  cabal <- readSource (root </> T.unpack pkg ++ ".cabal")
  version:dirs <- lines <$> readProcess reader ["directories"] (T.unpack cabal)
  pure (T.pack version,dirs)

comments :: FilePath -> Text -> IO [(Int,Text,Text)]
comments reader input = do
  raw <- T.pack <$> readProcess reader ["comments"] (T.unpack input)
  let parse chunk = case T.splitOn "\t" chunk of
        n:kind:body -> pure (read (T.unpack n),kind,T.intercalate "\t" body)
        _ -> fail "Invalid result from the GHC lexer"
  traverse parse (filter (not . T.null) (T.splitOn "\0\n" raw))

fileAt :: FilePath -> FilePath -> Text -> [FilePath] -> Pin -> IO File
fileAt reader root actual dirs target = do
  let here path = not (isAbsolute path || ".." `elem` splitDirectories path)
      get pkg ver paths hs = do
        unless (actual == ver) $ fail (T.unpack pkg ++ "-" ++ T.unpack ver ++
          " does not match package version " ++ T.unpack actual)
        found <- filterM (doesFileExist . (root </>)) (filter here (nub (map normalise paths)))
        path <- case found of
          [f] -> pure f
          _ -> fail ("Cannot uniquely locate " ++ show target ++ " in " ++ show paths)
        body <- readSource (root </> path)
        spans <- if hs then comments reader body else pure [(1,"doc",body)]
        pure (SourceFile (pkg <> "-" <> ver <> "/" <> T.pack path) body spans)
  case target of
    ModuleSource p v m -> get p v [d </> T.unpack (T.replace "." "/" m) ++ ".hs" | d <- dirs] True
    Release p v -> get p v [T.unpack p ++ ".cabal"] False
    ReleaseFile p v f -> get p v [T.unpack f] False
    _ -> fail "External publication used as package"

origin :: Slot -> Quote -> Pin
origin slot (Quote _ hint) = fromMaybe base hint
  where base = case slot of
          ModuleSlot p _ _ -> p
          DocumentSlot p _ _ -> p
          Own{} -> error "Local statements have no edition"

pinOf :: Reading p -> [Pin]
pinOf (ModuleReading p v m) = [ModuleSource (packageName p) v (modName m)]
pinOf (DocumentReading d) = [pin d]
pinOf LocalReading{} = []

-- A package description owns the check that each distributed README
-- appears in the record. Module and README proofs need just their pin.
isReadme :: Text -> Bool
isReadme = (== "readme") . T.toLower . T.takeWhile (/='.')

packageFile :: Manifest -> Pin -> [Text] -> IO File
packageFile (reader,roots,_,_) target listed = do
  pkg <- maybe (fail "Expected a package pin") pure (packageOf target)
  root <- maybe (fail ("Missing package " ++ T.unpack pkg)) pure (M.lookup pkg roots)
  (v,dirs) <- distribution reader pkg root
  case target of
    Release{} -> do
      found <- filter isReadme . map T.pack <$> listDirectory root
      unless (sort found == sort listed)
        (fail ("README inventory differs for " ++ T.unpack pkg ++ ": " ++ show found))
    _ -> pure ()
  fileAt reader root v dirs target

candidates :: Slot -> [(Text,Text)] -> [(Text,Int,Text,Text)]
candidates slot rows = [(u,1,T.replace "\r\n" "\n" t,t) | (u,t) <- rows, wanted u]
  where wanted u = case slot of
          DocumentSlot _ _ (Comment n) -> ("#issuecomment-" <> T.pack (show n)) `T.isSuffixOf` u
          DocumentSlot _ _ (Issue n) -> ("/issues/" <> T.pack (show n)) `T.isSuffixOf` u
          _ -> True

type Located = (Window,Maybe (Text,Text))
findAt :: Baseline -> M.Map Pin File -> Editions -> (Slot,Quote) -> Either String Located
findAt baseline files docs (slot,q) = do
  let target = origin slot q
      code = case slot of ModuleSlot _ _ True -> True; _ -> False
  case M.lookup target files of
    Just (SourceFile path full spans) -> do
      (_,p) <- choose baseline slot q [(path,n,b,full) | (n,k,b) <- spans, k=="doc" || code]
      pure (p,Just (path,full))
    Nothing -> do
      rows <- maybe (Left ("No source for " ++ show target)) Right (M.lookup target docs)
      (url,p) <- choose baseline slot q (candidates slot rows)
      pure (p,(,) url <$> lookup url rows)

type Positions = M.Map Text Int

-- The source proof returns just the coordinates needed for citation links.
-- Verify them against the authored text before joining its judgements.
positions :: IO Positions
positions = getEnv "FUNCTORIUM_LOCATE" >>= decodeFile

position :: Positions -> Slot -> Quote -> Either String Window
position places slot q =
  let Address k = contentAddress slot q
  in case M.lookup k places of
    Just n | n > 0 -> Right (identify slot q n)
    _ -> Left ("Missing proof position at " ++ T.unpack k ++ " " ++ show slot)

locate :: FilePath -> [Batch a] -> IO Record
locate root ledger = do
  input@(Source _ _ waiting _) <- load root
  places <- positions
  let (now,old) = subjects input
      resolveAt (Own i day,q) = local ledger i day q
      resolveAt (slot,q) = position places slot q
  either fail pure $ Record <$> traverse (traverse resolveAt) now <*> traverse (traverse resolveAt) old <*> pure waiting

-- Each proof sees only the pinned source that supplies the quotation.
-- Re-exports still name the subject of the public import.
data SourceInput = SourceInput Pin [(Slot,Quote,Address)] [Text] deriving (Eq,Show)

instance ToJSON SourceInput where
  toJSON (SourceInput target qs files) =
    object (["pin" .= target,"quotes" .= qs] ++ ["roots" .= files | Release{} <- [target]])

instance FromJSON SourceInput where
  parseJSON = withObject "source proof" $ \o -> do
    target <- o .: "pin"
    qs <- o .: "quotes"
    forM_ qs $ \(slot,q,k) -> do
      case slot of
        Own{} -> fail "Local observation in source proof"
        _ -> pure ()
      unless (origin slot q == target && contentAddress slot q == k)
        (fail "Unexpected source pin or quotation address")
    SourceInput target qs <$> case target of
      Release{} -> o .: "roots"
      _ -> pure []

groups :: Source -> Either String [SourceInput]
groups input@(Source _ _ waiting _) = do
  let (now,old) = subjects input
      readingsAt = now ++ old
      pairs = [(slot,q) | r <- readingsAt, (slot,q) <- toList r, case slot of Own{} -> False; _ -> True]
      targets = nub ([p | (_,p) <- waiting, isJust (packageOf p)] ++
                      concatMap pinOf readingsAt ++ map (uncurry origin) pairs)
      owners = nub [Release (packageName p) v | ModuleReading p v _ <- readingsAt]
      missing = filter (`notElem` targets) owners
      group target =
        let qs = [(s,q,contentAddress s q) | (s,q) <- pairs, origin s q == target]
            files = case target of
              Release p v -> [f | ReleaseFile p' v' f <- targets, p == p', v == v', isReadme f]
              _ -> []
        in SourceInput target qs files
  unless (null missing) (Left ("Missing package descriptions " ++ show missing))
  pure (map group targets)

printSubjects :: IO ()
printSubjects = load "src/laws" >>= either fail (BL.putStrLn . encode) . groups

fingerprint :: Baseline -> Located -> (Text,Context,Maybe Text)
fingerprint baseline (Window (Address key) q (Just (Site n _)),Just (path,full)) =
  let d = contextDigest (M.lookup key baseline) full n q
      reason = path <> ":" <> T.pack (show n) <> " changed or unreviewed source window"
  in (key,d,if M.lookup key baseline == Just d then Nothing else Just reason)
fingerprint _ _ = error "Cannot inspect a local quotation"

report :: Bool -> [(Text,Context,Maybe Text)] -> IO ()
report include rows = do
  let flags = M.fromList [(k,msg) | (k,_,Just msg) <- rows]
  forM_ (M.toList flags) $ \(k,msg) ->
    T.putStrLn ("::warning::Judgement " <> k <> " awaiting review — " <> msg)
  BL.putStrLn (encode (object ["checked" .= length rows, "awaitingReview" .= flags]))
  when include (BL.putStrLn (encode (M.fromList [(k,v) | (k,v,_) <- rows])))

requireReviewed :: Baseline -> [Located] -> Either String Positions
requireReviewed baseline checked = do
  let places = M.fromList [(key,n) | (Window (Address key) _ (Just (Site n _)),_) <- checked]
      pending = [T.unpack (key <> " " <> why) | hit <- checked,
                  let (key,_,warning) = fingerprint baseline hit, Just why <- [warning]]
  unless (null pending) (Left (unlines pending))
  unless (M.keysSet places == M.keysSet baseline && M.size places == length checked)
    (Left "Duplicate quotation or unmatched reviewed window")
  pure places

-- Proving one source never reads the complete source tree, judgement
-- ledger, position index, another edition or another proof.
prove :: Bool -> FilePath -> IO ()
prove observe input = withSourceEncoding $ do
  SourceInput target qs listed <- decodeFile input
  cfg@(_,_,index,refs) <- manifest
  baseline <- decodeFile index
  (files,documentsByPin) <- case packageOf target of
    Just _ -> do
      file <- packageFile cfg target listed
      pure (M.singleton target file,M.empty)
    Nothing -> do
      rows <- decodeFile refs
      verifyRows target rows
      pure (M.empty,M.singleton target rows)
  let checks = [findAt baseline files documentsByPin (slot,q) | (slot,q,_) <- qs]
      failures = [msg | Left msg <- checks]
      checked = [result | Right result <- checks]
  unless (null failures) (fail (unlines failures))
  if observe then report True (map (fingerprint baseline) checked)
    else BL.putStrLn . encode =<< either fail pure (requireReviewed baseline checked)

printRecord :: IO ()
printRecord = do
  batches <- decodeFile "src/laws/judgements.json" :: IO [Batch (Proposition,CreditF Selection)]
  BL.putStrLn . encode =<< locate "src/laws" batches

-- The transport bridges HTML metadata, HTTP and the PDF library.
-- All pin semantics, including the decision to trust bytes, are here.
fetch :: String -> [Text] -> IO Text
fetch mode args = do
  command <- getEnv "FUNCTORIUM_FETCH"
  T.pack <$> readProcess command (mode:map T.unpack args) ""

verifyDigest :: Text -> BS.ByteString -> IO ()
verifyDigest expected bytes = unless (sha bytes == expected) (fail "Edition digest differs")

paper :: Text -> Text -> IO [(Text,Text)]
paper url digestKey = do
  tmp <- getTemporaryDirectory
  let create = do
        (name,h) <- openBinaryTempFile tmp "paper.pdf"
        hClose h
        pure name
  bracket create removeFile $ \path -> do
    _ <- fetch "binary" [url,T.pack path]
    verifyDigest digestKey =<< BS.readFile path
    body <- fetch "pdf" [T.pack path]
    pure [(url,body)]

-- GitHub issues are collections of independently addressable statements.
issue :: (Text -> IO Text) -> Text -> IO [(Text,Text)]
issue get url = case T.splitOn "/" url of
  ["https:","","github.com",owner,repo,"issues",part] | T.all isDigit number -> do
    let api = "https://api.github.com/repos/" <> owner <> "/" <> repo <> "/issues/"
        body key = do
          raw <- get (api <> key)
          obj <- either fail pure (eitherDecodeStrict' (UTF8.encodeUtf8 raw))
          either fail pure (parseEither (.: "body") obj)
        commentsPage page = do
          raw <- get (api <> number <> "/comments?per_page=100&page=" <> T.pack (show (page::Int)))
          items <- either fail pure (eitherDecodeStrict' (UTF8.encodeUtf8 raw))
          let row x = (,) <$> x .: "html_url" <*> x .: "body"
          rows <- either fail pure (parseEither (traverse row) items)
          if length rows < 100 then pure rows else (rows ++) <$> commentsPage (page+1)
    case T.splitOn "#issuecomment-" part of
      [_] -> do
        t <- body number
        ((url,t):) <$> commentsPage 1
      [_,comment] | T.all isDigit comment -> do
        t <- body ("comments/" <> comment)
        pure [(url,t)]
      _ -> fail "Invalid issue permalink"
    where number = T.takeWhile (/='#') part
  _ -> do t <- get url; pure [(url,t)]

-- A retrieval can pin a subset of an issue by permanent URLs.
-- Only the live monitor selects rows by searching for quotations.
verifyRows :: Pin -> [(Text,Text)] -> IO ()
verifyRows target rows = do
  let urls = map fst rows
  unless (not (null rows) && nub urls == urls) (fail "Missing or repeated edition URL")
  case target of
    Retrieved _ _ _ hash -> verifyDigest hash (UTF8.encodeUtf8 (T.intercalate "\n" (map snd rows)))
    _ -> pure ()

collection :: (Text -> IO Text) -> Pin -> ([(Text,Text)] -> IO [(Text,Text)]) -> IO [(Text,Text)]
collection get target selectRows = do
  let plain url = do txt <- get url; pure [(url,txt)]
  parts <- case target of
    Doi ident hash -> fetch "metadata" ["https://doi.org/" <> ident] >>= (\url -> paper url hash)
    ArXiv ident hash -> paper ("https://arxiv.org/pdf/" <> ident) hash
    GitRevision repo commit path ->
      let prefix = maybe (repo <> "/raw") ("https://raw.githubusercontent.com/" <>)
                     (T.stripPrefix "https://github.com/" repo)
      in plain (prefix <> "/" <> commit <> "/" <> path)
    Retrieved url _ saved _ -> maybe (issue get url) plain saved
    _ -> fail "Expected an external document"
  found <- selectRows parts
  verifyRows target found
  pure found

selectUrls :: [Text] -> [(Text,Text)] -> IO [(Text,Text)]
selectUrls [] rows = pure rows
selectUrls urls rows = forM urls $ \link -> case lookup link rows of
  Just t -> pure (link,t)
  Nothing -> fail ("Missing edition URL " ++ T.unpack link)

collect :: FilePath -> IO ()
collect input = withSourceEncoding $ do
  args <- decodeFile input
  let request o = (,) <$> o .: "pin" <*> o .:? "urls" .!= []
  (target,urls) <- either fail pure (parseEither request args)
  BL.putStrLn . encode =<< collection (fetch "text" . pure) target (selectUrls urls)

-- Bound live work even for large readings. Reconstruct results in source
-- order so scheduling cannot affect the fixed output.
parallel :: (a -> IO b) -> [a] -> IO [b]
parallel _ [] = pure []
parallel f xs = do
  pending <- forM (take 4 xs) $ \x -> do
    v <- newEmptyMVar
    _ <- forkFinally (f x) (putMVar v)
    pure v
  here <- traverse (\v -> takeMVar v >>= either throwIO pure) pending
  (here ++) <$> parallel f (drop 4 xs)

externalDocs :: [Reading Quote] -> [DocumentF Quote]
externalDocs rs = [d | DocumentReading d <- rs, isNothing (packageOf (pin d))]

external :: Bool -> IO ()
external observedNow = withSourceEncoding $ do
  baseline <- lookupEnv "FUNCTORIUM_WINDOWS" >>= decodeFile . fromMaybe "nix/windows.json"
  Source now _ _ _ <- load "src/laws"
  let inspect doc = do
        let key = pin doc
            pairs = [(DocumentSlot key (documentId doc) pos,q) | (pos,qs) <- entries doc, q <- toList qs]
            relevant txt = any (\(Quote q _) -> q `T.isInfixOf` T.replace "\r\n" "\n" txt) doc
        fresh <- tryIOError (collection (fetch "text" . pure) key (pure . filter (relevant . snd)))
        pure [case either (Left . show) (\rows -> findAt baseline M.empty (M.singleton key rows) pair) fresh of
                Right result -> fingerprint baseline result
                Left msg -> let Address k = uncurry contentAddress pair
                            in (k,Nearby "",Just (T.pack (show key ++ ": " ++ msg)))
             | pair <- pairs]
  report observedNow . concat =<< parallel inspect (externalDocs now)

-- The fixtures go through the same Cabal parser and GHC lexer as a
-- real distribution, including a re-export and two plausible source roots.
sourceControls :: FilePath -> IO ()
sourceControls reader = withSourceEncoding $ do
  tmp <- getTemporaryDirectory
  let new = do
        (path,h) <- openBinaryTempFile tmp "sources"
        hClose h
        removeFile path
        createDirectory path
        pure path
      expect label ok = unless ok (fail ("Source control failed: " ++ label))
      refused label action = tryIOError action >>= expect label . isLeft
  bracket new removePathForcibly $ \root -> do
    let owner = root </> "owner"
        exposed = root </> "a"
        file = exposed </> "lib/A.hs"
        cfg = (reader,M.fromList [("a",exposed),("owner",owner)],"","")
        pkg p v dir = "name: " ++ p ++ "\nversion: " ++ v ++ "\nlibrary\n hs-source-dirs: " ++ dir ++ "\n"
        pins = [("pkg",Release "a" "2"),("manual",ReleaseFile "a" "2" "README.md")]
        home = ModuleSource "a" "2" "A"
        viaPin = ModuleSource "owner" "3" "Module"
        slots = ["a","2","A","header"]
        slot = ModuleSlot home slots False
        through = Quote "theorem" (Just viaPin)
        sample = ModuleReading (ExternalPackage "a") "2" (ModuleDocs "A" [(slot,through)] [] [] [] [] [])
        original = "-- | Up to 2 values.\n-- other\n\n\n\ninstance C T where\n  f = id\n"
        source waiting = Source [fmap snd sample] [] waiting M.empty
        open = do
          body <- packageFile cfg home []
          viaFile <- packageFile cfg viaPin []
          pure (M.fromList [(home,body),(viaPin,viaFile)])
    mapM_ createDirectory [owner,exposed,exposed </> "lib",exposed </> "src"]
    writeFile (owner </> "owner.cabal") (pkg "owner" "3" ".")
    writeFile (owner </> "Module.hs") "-- | theorem\n"
    writeFile (exposed </> "a.cabal") (pkg "a" "2" "lib")
    writeFile (exposed </> "README.md") "intro"
    writeFile (exposed </> "src/A.hs") "-- | wrong root\n"
    T.writeFile file original
    files <- open
    let expectedGroups = [SourceInput (Release "a" "2") [] ["README.md"],
                          SourceInput (ReleaseFile "a" "2" "README.md") [] [],
                          SourceInput home [] [], SourceInput viaPin [(slot,through,contentAddress slot through)] []]
    expect "unread package root" (isLeft (groups (source [])))
    expect "through-pin grouping" (groups (source pins) == Right expectedGroups)
    expect "round trip of isolated inputs" (eitherDecode (encode expectedGroups) == Right expectedGroups)
    let bad row = isLeft (eitherDecode (encode row) :: Either String SourceInput)
    expect "wrong proof pin" (bad (SourceInput home [(slot,through,contentAddress slot through)] []))
    expect "wrong proof address" (bad (SourceInput viaPin [(slot,through,Address (sha "edited"))] []))
    refused "missing README root" (packageFile cfg (Release "a" "2") [])
    refused "version mismatch" (packageFile cfg (Release "a" "3") ["README.md"])
    let lookupAt here q = findAt M.empty files M.empty (here,q)
        ordinary txt = lookupAt slot (Quote txt Nothing)
        code = Quote "instance C T where\n  f = id" Nothing
        method = ModuleSlot home ["a","2","A","instances","C T"] True
        expected = address slots (Just viaPin) "theorem"
    (Window actual _ at,_) <- either fail pure (lookupAt slot through)
    expect "re-export key" (actual == expected && at == Just (Site 1 (Just viaPin)))
    expect "ignored re-export" (isLeft (lookupAt slot (Quote "Up to" (Just viaPin))))
    expect "quote change" (case lookupAt slot (Quote "theo" (Just viaPin)) of
        Right (Window k _ _,_) -> k /= actual
        _ -> False)
    expect "wrong source root, comment markup or implementation"
      (all (isLeft . ordinary) ["wrong root","Up to 2 values.\n-- other","-- |","theorem"] && isLeft (lookupAt slot code))
    _ <- either fail pure (ordinary "Up to 2 values.\n other")
    originalRows <- either fail pure (traverse (findAt M.empty files M.empty)
      [(slot,Quote "other" Nothing),(method,code)])
    let first = [fingerprint M.empty result | result <- originalRows]
        baseline = M.fromList [(k,d) | (k,d,_) <- first]
        drift = [T.replace "2" "3" original,"\n" <> original,T.replace "other" "gone" original]
    expect "missing baseline" (length first == 2 && all (\(_,_,x) -> isJust x) first)
    expect "unreviewed window admitted" (isLeft (requireReviewed M.empty originalRows))
    let edited = M.map (const (Nearby (sha "changed"))) baseline
    expect "changed context admitted" (isLeft (requireReviewed edited originalRows))
    places <- either fail pure (requireReviewed baseline originalRows)
    expect "proof positions" (position places slot (Quote "other" Nothing) == Right (fst (head originalRows))
       && isLeft (position M.empty slot (Quote "other" Nothing)))
    expect "matching baseline" (all (\r -> let (_,_,x) = fingerprint baseline r in isNothing x) originalRows)
    forM_ drift $ \changed -> do
      T.writeFile file changed
      now <- open
      let probe = findAt baseline now M.empty
          warns pair = case probe pair of
            Left _ -> True
            Right hit -> let (_,_,warn) = fingerprint baseline hit in isJust warn
      expect "adjacent, moved or deleted quotation" (warns (slot,Quote "other" Nothing))
      when ("3" `T.isInfixOf` changed) (expect "unrelated window flagged" (not (warns (method,code))))
    let duplicate = "other\nfirst\nsecond\nthird\nother"
        q = Quote "other" Nothing
        pick body approved = choose approved slot q [("source",1,body,body)]
        Address accepted = address slots Nothing "other"
        onlyLast = M.singleton accepted (contextDigest Nothing duplicate 5 "other")
        invalid = isLeft . (eitherDecodeStrict' :: BS.ByteString -> Either String Quote)
        invalidMatch text = isLeft (pick text (M.singleton accepted (contextDigest Nothing text 1 "other")))
        doc h = DocumentSlot (Doi "10.1/source" h) "paper" (Section "A")
    expect "ambiguous occurrence" (isLeft (pick duplicate M.empty))
    expect "wrong winning window" (fmap snd (pick duplicate onlyLast) == Right (identify slot q 5))
    expect "indistinguishable occurrences" (invalidMatch "other other" && invalidMatch "other\nother")
    let repeated = "A\nB\nC\nother\nD\nE\nF\nB\nC\nother\nD\nE"
        extended = contextDigest (Just (Wider "" 3 "")) repeated 4 "other"
    expect "shared context" (isLeft (pick repeated (M.singleton accepted (contextDigest Nothing repeated 4 "other"))))
    expect "extended context" (fmap snd (pick repeated (M.singleton accepted extended)) == Right (identify slot q 4))
    expect "line-independent address" (contentAddress slot q == address slots Nothing "other" &&
       let shifted = "\n" <> duplicate
       in fmap snd (pick shifted onlyLast) == Right (identify slot q 6) &&
          contentAddress (doc (sha "before")) q == contentAddress (doc (sha "after")) q)
    expect "lost identity" (contentAddress slot q /= contentAddress method q &&
       contentAddress slot through /= contentAddress slot (Quote "theorem" Nothing))
    expect "aliased targets" (isLeft (aliases (M.fromList [(sha "1",accepted),(sha "2",accepted)])))
    expect "authored coordinates" (all invalid
      ["{\"quotationText\":\"other\",\"address\":\"untrusted\"}",
       "{\"quotationText\":\"other\",\"site\":{\"firstLine\":3}}",
       "{\"quotationText\":\"other\",\"site\":{\"via\":{},\"unknown\":1}}"])
    -- Only the cited comment is relevant even if the issue repeats it.
    let page = "https://github.com/example/name/issues/2"
        ref = Retrieved page "2026-12-31" Nothing (sha "claim\nclaim\nqualification")
        reply n = DocumentSlot ref "issue" (Comment n)
        fetchIssue url | "comments?" `T.isInfixOf` url = pure "[{\"html_url\":\"https://github.com/example/name/issues/2#issuecomment-7\",\"body\":\"claim\\nqualification\"}]"
                       | otherwise = pure "{\"body\":\"claim\"}"
        claim = Quote "claim" Nothing
        urls = [page,page <> "#issuecomment-7"]
    rows <- collection fetchIssue ref (selectUrls urls)
    let select n = findAt M.empty M.empty (M.singleton ref rows) (reply n,claim)
    _ <- either fail pure (select 7)
    expect "wrong comment" (isLeft (select 9))
    refused "unreviewed issue edit" (collection (fmap (T.replace "qualification" "different") . fetchIssue) ref (selectUrls urls))
    refused "missing comment" (collection fetchIssue ref (selectUrls [page <> "#issuecomment-8"]))
    refused "omitted issue" (collection fetchIssue ref (selectUrls (tail urls)))
    refused "paper substitution" (verifyDigest (sha "reviewed") "changed")
