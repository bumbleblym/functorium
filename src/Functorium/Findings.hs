{-# LANGUAGE DeriveGeneric, OverloadedStrings #-}
-- | Project research notes, never upstream quotations. A note can cite
-- an existing proposition, a method, another note or a checked experiment.
module Functorium.Findings (research, audit, certificates, verifies, infer, Claim(..), Rule(..), Proof(..), Choice(..), Note(..), Place(..), Research(..), Publication(..), Experiment(..)) where

import Control.Monad (guard, unless, forM_)
import Data.Aeson
import Functorium.Identifiers (classRoute)
import Data.List (intercalate,nub,sort,stripPrefix,subsequences)
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import GHC.Generics (Generic)
import qualified Functorium.Research as R
import qualified Functorium.Experiments as E

-- Associative words with a distinguished unit e. Assumptions are
-- universally quantified over non-empty words, never strings of prose.
data Rule = LeftSide | Regular | Swap | Contract | RightUnit | LeftCancel | FirstPresent
  deriving (Generic,Eq,Show,Ord)
instance FromJSON Rule
instance ToJSON Rule
data Claim = Claim { variables :: String, hypotheses :: [Rule], left :: String, right :: String }
  deriving (Generic,Eq,Show,Ord)
instance FromJSON Claim where parseJSON = genericParseJSON defaultOptions {rejectUnknownFields = True}
instance ToJSON Claim

data Choice = Position Char | Prefer Choice Choice deriving Show

data Proof = Use Rule [String] | Context String Proof String
           | Reverse Proof | Then Proof Proof | Cancel String Proof | Pointwise Choice Choice
  deriving Show

-- Infer the entire sequent from the tree. A cancellation step must have
-- a proof of equality *before* cancellation, with a common nonempty prefix.
infer :: Proof -> Maybe Claim
infer p = case p of
  -- At an arbitrary key, enumerate support subsets, not values. Returning
  -- the same input variable (or absence) proves agreement under every
  -- labelling, including coinciding payloads. No associativity assumed.
  Pointwise a b -> do
    let term (Position x) = [x]
        term (Prefer l r) = "(" ++ term l ++ "⋄" ++ term r ++ ")"
        vars (Position x) = [x]
        vars (Prefer l r) = vars l ++ vars r
        vs = sort (nub (vars a ++ vars b))
        pick ks (Position x) = if x `elem` ks then Just x else Nothing
        pick ks (Prefer l r) = case pick ks l of Nothing -> pick ks r; x -> x
    guard (all (\ks -> pick ks a == pick ks b) (subsequences vs))
    pure (Claim vs [FirstPresent] (term a) (term b))
  Use r ws | all (not . null) ws -> do
    (a,b) <- case (r,ws) of
      (LeftSide,[x,y]) -> Just (x++y++x,x++y)
      (Regular,[x,y,z]) -> Just (x++y++x++z++x,x++y++z++x)
      (Swap,[x,y]) -> Just (x++y,y++x)
      (Contract,[x]) -> Just (x++x,x)
      (RightUnit,[x]) -> Just (x++"e",x)
      _ -> Nothing
    pure (claim [r] a b)
  Context u q v -> do
    Claim _ rs x y <- infer q
    pure (claim rs (u++x++v) (u++y++v))
  Reverse q -> do
    Claim vs rs x y <- infer q
    pure (Claim vs rs y x)
  Then q r -> do
    Claim _ rs x y <- infer q
    Claim _ ss y' z <- infer r
    guard (y == y')
    pure (claim (rs++ss) x z)
  Cancel u q | not (null u) -> do
    Claim _ rs x y <- infer q
    a <- stripPrefix u x
    b <- stripPrefix u y
    guard (not (null a || null b))
    pure (claim (LeftCancel:rs) a b)
  _ -> Nothing
  where claim rs x y = Claim (sort (nub (filter (/='e') (x++y)))) (sort (nub rs)) x y

certificates :: M.Map Text [Proof]
certificates = M.fromList
  [("position-band",let x = Position 'x'; y = Position 'y'; z = Position 'z' in
    [Pointwise (Prefer x x) x, Pointwise (Prefer (Prefer x y) x) (Prefer x y),
     Pointwise (Prefer (Prefer x y) z) (Prefer x (Prefer y z))])
  ,("left-regular",[Context "" (Use LeftSide ["x","y"]) "zx"])
  ,("fourth-power",[Use Regular ["x","x","x"]])
  ,("commuting",[Then (Context "x" (Use Swap ["y","x"]) "") (Context "" (Use Contract ["x"]) "y"),
                 Then (Use LeftSide ["x","y"]) (Use Swap ["x","y"])])
  ,("opposite",[Cancel "x" (Then (Use Contract ["x"]) (Reverse (Use RightUnit ["x"])))])]

verifies :: [Claim] -> [Proof] -> Bool
-- Reflexivity is a valid intermediate equality, never a finding.
verifies cs ps = not (null cs) && all (\c -> left c /= right c) cs && traverse infer ps == Just cs

display :: Proof -> [Text]
display p = case infer p of
  Nothing -> []
  Just (Claim vs rs x y) ->
    [T.pack ("∀ " ++ vs ++ ". " ++ intercalate ", " (map rule rs) ++ " ⇒ " ++ x ++ " = " ++ y)] ++ steps p
  where
    rule FirstPresent = "⋄ takes the first present label at each key"
    rule LeftSide = "aba = ab"
    rule Regular = "abaca = abca"
    rule Swap = "ab = ba"
    rule Contract = "aa = a"
    rule RightUnit = "ae = a"
    -- A rule is a premise of the outer sequent. Enclose the entire
    -- implication here, while we still know its scope.
    rule LeftCancel = "(ab = ac ⇒ b = c)"
    steps Pointwise{} = ["Every subset of present inputs selects the same variable on both sides."]
    steps (Then q r) = steps q ++ steps r
    steps (Cancel u q) = steps q ++ ["Cancel the common left factor " <> T.pack u]
    steps q = [T.pack (x ++ " = " ++ y) | Just (Claim _ _ x y) <- [infer q]]

data Place = Headline | Child Text | ContextAt Text | Erratum | Excluded Text deriving (Eq,Show)
instance FromJSON Place where
  parseJSON = withObject "placement" $ \o -> do
    k <- o .: "kind"
    at <- case (k::Text) of
      "headline" -> pure Headline
      "child" -> Child <$> o .: "parent"
      "context" -> ContextAt <$> o .: "parent"
      "erratum" -> pure Erratum
      "excluded" -> Excluded <$> o .: "reason"
      _ -> fail "Unplaced note"
    unless (Object o == toJSON at) (fail "Unexpected placement field")
    pure at
instance ToJSON Place where
  toJSON x = case x of
    Headline -> at "headline" []
    Child k -> at "child" ["parent" .= k]
    ContextAt k -> at "context" ["parent" .= k]
    Erratum -> at "erratum" []
    Excluded why -> at "excluded" ["reason" .= why]
    where at k fields = object (("kind" .= (k::Text)):fields)

data Note = Note { slug :: Text, subject :: Text, headline :: Text, argument :: Text,
                   category :: Text, basis :: Text, cites :: [Text], evidence :: [Text],
                   place :: Place, statements :: Maybe [Claim], example :: Maybe Text }
  deriving (Generic,Eq,Show)
instance FromJSON Note where parseJSON = genericParseJSON defaultOptions {rejectUnknownFields = True}
instance ToJSON Note

data Research = Research [Note] R.Review R.Journey

localNote :: Note -> Note
localNote n = n { subject = route (subject n), cites = map citation (cites n) }

-- Only the existing reader uses short route segments. Keep their
-- translation at the input boundary, out of the signed claim keys.
route :: Text -> Text
route key = case T.splitOn "/" key of
  ["class","functorium","Functorium.Hierarchy",name] -> name
  ["class",_,_,_] | key /= classRoute key -> classRoute key
  _ -> error ("Unknown class key " ++ T.unpack key)

citation :: Text -> Text
citation key = case T.splitOn "/" key of
  ["class",_,_,_] -> "class/" <> route key
  ["explains",a,b,c,d] -> "explains/" <> owner a b c d
  "law":a:b:c:d:n -> T.intercalate "/" ("law":owner a b c d:n)
  ["method",a,b,c,d,m] -> "method/" <> owner a b c d <> "." <> m
  ["edge",a,b,c,d,e,f,g,h] -> "edge/" <> owner a b c d <> "/" <> owner e f g h
  _ -> key
  where owner a b c d = route (T.intercalate "/" [a,b,c,d])

derivations :: [Note] -> M.Map Text [Text]
derivations notes = M.fromList [(slug r,concatMap display ps) | r <- notes,
  Just cs <- [statements r], Just ps <- [M.lookup (slug r) certificates], verifies cs ps]

-- Translate identities at typed reference positions only. A remark
-- resembling a class address is still a verbatim piece of prose.
localReview :: R.Review -> R.Review
localReview (R.Review refs rels examples fixes) = R.Review
  (M.mapKeys link (fmap reference refs)) (M.mapKeys link (fmap relation rels))
  (M.mapKeys link examples) (M.mapKeys link fixes)
  where
    reference (R.Reference a b) = R.Reference a (link b)
    reference (R.Symbol a b c) = R.Symbol a (link b) c
    reference (R.InModule a b c d) = R.InModule a (link b) c d
    trial (R.Single a b c) = R.Single a b (link c)
    trial (R.Paired a b c d) = R.Paired a b (link c) (link d)
    refsAt = fmap (map (\(c,n) -> (link c,n)))
    relation r = r
      { R.reproduces = map link <$> R.reproduces r
      , R.related = map link <$> R.related r
      , R.laws = refsAt (R.laws r), R.positions = refsAt (R.positions r)
      , R.trials = map trial <$> R.trials r
      , R.modelsFor = citation <$> R.modelsFor r }
    link t = case T.splitOn "/" t of
      ["class",_,_,_] -> route t
      ["class",p,m,n,member] -> route (T.intercalate "/" ["class",p,m,n]) <> "/" <> member
      ["method",_,_,_,_,_] -> T.drop (T.length "method/") (citation t)
      _ -> t

data Publication = Publication
  { publishedReview :: R.Review, publishedJourney :: R.Journey, publishedHeadComparisons :: M.Map Text Int
  , publishedNotes :: [Note], publishedDerivations :: M.Map Text [Text], publishedExperiments :: M.Map Text Experiment
  } deriving (Generic,Eq,Show)
data Experiment = Experiment
  { experimentDomain :: Text, experimentCases :: Int, experimentCounterexample :: Maybe Text }
  deriving (Generic,Eq,Show)
instance ToJSON Publication where toJSON = genericToJSON (R.options "published")
instance FromJSON Publication where parseJSON = genericParseJSON (R.options "published")
instance ToJSON Experiment where toJSON = genericToJSON (R.options "experiment") { omitNothingFields = False }
instance FromJSON Experiment where parseJSON = genericParseJSON (R.options "experiment")

research :: Research -> M.Map Text Int -> Publication
research (Research items review journey) comparisons =
  Publication (localReview review) journey comparisons (map localNote items) (derivations items)
    (M.fromList [(k,Experiment d n f) | E.Experiment k d n f _ <- E.trials])

audit :: Research -> M.Map Text Int -> S.Set Text -> S.Set Text -> Publication -> Either Text ()
audit inputs@(Research items _ journey) comparisons subjects claims value = do
  let rows = publishedNotes value
      keys = map slug rows
      ids = S.union claims (S.fromList (map ("note/"<>) keys))
      trials = [k | E.Experiment k _ _ _ _ <- E.trials]
      allUses = concatMap evidence rows
  unless (length keys == length (nub keys)) (Left "Duplicate finding")
  unless (E.validate E.trials) (Left "Invalid research experiment")
  forM_ (M.keys certificates) $ \k -> unless (M.member k (derivations items))
    (Left ("Invalid derivation for " <> k))
  let stops = [(R.milestoneId m,R.milestoneRequires m) | m <- R.milestones journey]
      valid _ [] = True
      valid seen ((k,needs):xs) = not (T.null k) && k `notElem` seen &&
        all (`elem` seen) (needs :: [Text]) && needs == nub needs && valid (k:seen) xs
  unless (not (null stops) && valid [] stops) (Left "Invalid milestone dependency")
  forM_ rows $ \r -> do
    let atRoot k = any (\n -> slug n == k && case place n of Headline -> True; _ -> False) rows
        placed = case place r of
          Erratum -> category r == "Correction"
          p -> category r /= "Correction" && case p of
            Child k -> atRoot k
            ContextAt k -> atRoot k
            Headline -> True
            Excluded why -> not (T.null (T.strip why))
        grounds = evidence r
        linked ks = not (null grounds) && all (`elem` ks) grounds
    unless (placed && category r `elem` ["LawClaim","Proposal","Observation","Edge","Implication","Parallel","Correction","Explanation","Separator"] &&
            (category r /= "Correction" || ("explains/" <> subject r) `elem` cites r) && subject r `S.member` subjects && all (not . T.null . T.strip) [slug r,headline r,argument r] &&
            any (\k -> any (`T.isPrefixOf` k) ["law/","edge/"]) (cites r) && all (`S.member` ids) (cites r) &&
            case basis r of
              "Derivation" -> all (`elem` trials) grounds && maybe False (\cs -> maybe False (verifies cs) (M.lookup (slug r) certificates)) (statements r)
              "Experiment" -> linked trials
              b -> null grounds && b `elem` ["Argument","Conjecture","Question","Proposal","Withdrawn","Sketch","Criterion"])
      (Left ("Missing claim or unsupported finding " <> slug r))
  unless (all (`elem` allUses) trials && value == research inputs comparisons)
    (Left "Unpublished or substituted research evidence")
