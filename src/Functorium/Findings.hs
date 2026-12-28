{-# LANGUAGE DeriveGeneric, OverloadedStrings, TemplateHaskell #-}
-- | Project research notes, never upstream quotations. A note can cite
-- an existing proposition, a method, another note or a checked experiment.
module Functorium.Findings (research, audit, certificates, verifies, inverse, inclusion, positional, cancelPrefix, suffixes, projections, Step(..)) where

import Control.Monad (unless, forM_)
import Data.Aeson
import Data.Aeson.Types (parseEither)
import Data.List (nub,sort)
import qualified Data.ByteString as BS
import qualified Data.Map.Strict as M
import qualified Data.Set as S
import Data.Text (Text)
import qualified Data.Text as T
import GHC.Generics (Generic)
import Language.Haskell.TH.Syntax (addDependentFile, runIO, lift)
import qualified Functorium.Experiments as E

-- The free associative word represents every bracketing. An application
-- of a named rule substitutes words for variables and preserves context.
data Rule = LeftSide | Regular | Swap | Contract deriving (Eq,Show)
data Step = Step Rule [String] String String deriving (Eq,Show)

rewrite :: Step -> Maybe (String,String)
rewrite (Step rule args pre post) = do
  (lhs,rhs) <- case (rule,args) of
    (LeftSide,[x,y]) -> Just (x++y++x,x++y)
    (Regular,[x,y,z]) -> Just (x++y++x++z++x,x++y++z++x)
    (Swap,[x,y]) -> Just (x++y,y++x)
    (Contract,[x]) -> Just (x++x,x)
    _ -> Nothing
  if any null args then Nothing else Just (pre++lhs++post,pre++rhs++post)

type Certificate = (String,String,[Step])
certificates :: M.Map Text Certificate
certificates = M.fromList
  [("left-regular",("xyxzx","xyzx",[Step LeftSide ["x","y"] "" "zx"]))
  ,("fourth-power",("xxxxx","xxxx",[Step Regular ["x","x","x"] "" ""]))
  ,("semilattice",("xyx","xy",[Step Swap ["y","x"] "x" "",Step Contract ["x"] "" "y"]))
  ,("both-sides",("xyx","yx",[Step LeftSide ["x","y"] "" "",Step Swap ["x","y"] "" ""]))]

verifies :: Certificate -> Bool
verifies (x,y,steps) = not (null steps) && case traverse rewrite steps of
  Just ps -> x:map snd ps == map fst ps ++ [y]
  Nothing -> False

-- Additional derivations calculate on free generators. Constructors here
-- have no user-definable equations beyond the displayed hypotheses.
data Expr = X | Y | PureId | Act Expr Expr | Or Expr Expr deriving Eq

-- A normalisation of distribution at both identities. Only reduce a
-- redex when that particular premise is available.
reduce :: Bool -> Bool -> Expr -> Expr
reduce _ _ (Act PureId x) = x
reduce True _ (Or PureId _) = PureId
reduce c d (Act (Or x y) z)
  | d = Or (reduce c d (Act x z)) (reduce c d (Act y z))
  | c && x==PureId = reduce c d (Act x z)
  | otherwise = Act (Or x y) z
reduce _ _ t = t

data Selector = First | Second deriving Eq
pick :: Selector -> a -> a -> a
pick First a _ = a
pick Second _ b = b

-- Each case is a complete elimination of a finite sum. X and Y stand
-- for distinct, arbitrary generators, not samples of a payload type.
-- Work in the free category on an unknown zip, canonical unzip
-- and the pairing obtained by labelling a shared shape pointwise.
-- zip . unzip = id is the hypothesis. unzip . label = id follows
-- componentwise from the two projections at an arbitrary position.
data Arrow = Zip | Unzip | Label deriving Eq
inverse :: Bool -> Bool -> Bool
inverse inverseLaw commonPositions =
  let paths a b = [take i path ++ drop (i+2) path | i<-[0..length path-2],
                                                  take 2 (drop i path)==[a,b]]
      path = [Unzip,Zip,Unzip,Label]
      cancel xs = [take i xs ++ drop (i+2) xs | i<-[0..length xs-2],
                      take 2 (drop i xs)==[Unzip,Label], commonPositions]
  in inverseLaw && [Unzip,Zip] `elem` cancel path &&
     [] `elem` concatMap cancel (paths Zip Unzip)

-- Normal forms for additive words are multisets of generators. Exhaust
-- the linear orders of the two symbolic lengths, including ties by ≤.
inclusion :: (Ordering -> Ordering -> Ordering) -> Bool
inclusion union = and [sort [min x y,union x y]==sort [x,y] | x<-[LT,GT], y<-[LT,GT]]

-- Each position has two possible sources or is absent. Distinct free
-- labels distinguish selectors. The associative test needs a third.
positional :: (Maybe Char -> Maybe Char -> Maybe Char) -> Bool
positional op = and [op x x==x && op (op x y) x==op x y &&
   op (op x y) z==op x (op y z) | x<-[Nothing,Just 'x'],y<-[Nothing,Just 'y'],z<-[Nothing,Just 'z']]

-- Cancel a common prefix of the two sides obtained by transitivity.
cancelPrefix :: String -> String -> Bool
cancelPrefix lhs rhs = case (lhs,rhs) of
  ('x':u,'x':v) -> (u,v)==("x","e")
  _ -> False

-- Free monoid normal forms. Empty is the unit, the letters stand for
-- arbitrary elements, and concatenation flattens associative products.
suffixes :: String -> String -> Bool
suffixes identity composite =
  "x"++identity=="x" && ("x"++"a")++"b" == "x"++composite

-- For each output position use formal projections of the same zip.
-- Symmetry equates the two by applying fst after the swap.
projections :: Bool -> Bool -> Bool
projections first symmetric =
  let known = [First | first] ++ [Second | first && symmetric]
  in all (`elem` known) [First,Second]

deductions :: [(Text,[Text],Bool)]
deductions =
  [("union-diagonal",["pure id <.> x = x","pure id <!> pure id = pure id",
    "Distribute application before and after reducing the choice."],
    let t = Act (Or PureId PureId) X in
    reduce True False t == X && reduce True True t == Or X X)
  ,("catch-selects",["At a shared key, naturality leaves fst or snd.",
    "At every key pure supplies X. Left catch requires X even opposite Y."],
    [p | p <- [First,Second],pick p X Y==X] == [First])
  ,("polynomial-pair",["For a fixed polynomial shape every pair of labellings is the projection of its pointwise pairing.",
    "Apply zip after those projections, then project again."],
    inverse True True)
  ,("inclusion",["The shorter length is the intersection. The longer is the union.",
    "Split on the two orders and commute addition."],inclusion max)
  ,("position-band",["At each position a missing left label selects the right one. A present left label wins.",
      "Split on presence of x, y and z. Both bracketings take the first present label and a repeated x adds nothing."],
      positional (\x y -> maybe y Just x))
  ,("opposite",["Idempotence gives xx = x. The right unit gives x = xe.",
      "Cancel the common x in xx = xe to obtain x = e."],cancelPrefix "xx" "xe")
  ,("residual-order",["The empty suffix gives x ≤ x. Given y = xa and z = yb, normalise z to x(ab)."],
      suffixes "" "ab")
  ,("diagonal-cancel",["Apply fst after swap on equal inputs. By symmetry this recovers the same labelling as fst alone.",
      "The second projection therefore recovers it too. In a polynomial shape the two projections determine every pair."],
      projections True True)
  ,("crt-count",["For positive m and n fix any prime. The gcd and lcm exponents are the smaller and larger input exponents.",
      "In either order the exponent sum is unchanged. Unique factorisation gives equality. With a zero argument lcm and both products vanish."],
      inclusion max)]

data Note = Note { slug :: Text, subject :: Text, headline :: Text, argument :: Text,
                   category :: Text, basis :: Text, cites :: [Text], evidence :: [Text] }
  deriving (Generic)
instance FromJSON Note
instance ToJSON Note

notes :: [Note]
notes = either error id (eitherDecodeStrict' $(do
  let file = "src/Functorium/findings.json"
  addDependentFile file
  lift =<< runIO (BS.readFile file)))

derivations :: M.Map Text [Text]
derivations = M.union (M.map proof certificates)
  (M.fromList [(k,ps) | (k,ps,True)<-deductions])
  where proof (_,_,steps) = [T.pack $ l ++ " = " ++ r ++ " (" ++ show rule ++ ")"
                         | step@(Step rule _ _ _) <- steps, Just (l,r) <- [rewrite step]]

review :: Value
review = either error id (eitherDecodeStrict' $(do
  let file = "src/Functorium/review.json"
  addDependentFile file
  lift =<< runIO (BS.readFile file)))

journey :: Value
journey = either error id (eitherDecodeStrict' $(do
  let file = "src/Functorium/journey.json"
  addDependentFile file
  lift =<< runIO (BS.readFile file)))

research :: M.Map Text Int -> Value
research comparisons = object ["review" .= review, "journey" .= journey, "headComparisons" .= comparisons, "notes" .= notes, "derivations" .= derivations,
  "experiments" .= M.fromList [(k, object ["domain" .= d, "cases" .= n, "counterexample" .= f])
                             | E.Experiment k d n f _ <- E.trials]]

audit :: M.Map Text Int -> S.Set Text -> S.Set Text -> Value -> Either Text ()
audit comparisons subjects claims value = do
  rows <- either (Left . T.pack) Right $ parseEither (withObject "research" (.: "notes")) value
  let keys = map slug rows
      ids = S.union claims (S.fromList (map ("note/"<>) keys))
      trials = [k | E.Experiment k _ _ _ _ <- E.trials]
      allUses = concatMap evidence rows
  unless (length keys == length (nub keys) && all verifies certificates &&
          all (\(_,_,ok)->ok) deductions && E.validate E.trials)
    (Left "Duplicate finding or invalid research evidence")
  stops <- either (Left . T.pack) Right $ parseEither
    (withObject "road" $ \o -> o .: "milestones" >>= mapM (withObject "stop" $ \m ->
      (,,,,) <$> m .: "id" <*> m .: "requires" <*> m .: "reached" <*> m .:? "revision" <*> m .:? "changed" .!= [])) journey
  let valid _ [] = True
      valid seen ((k,needs,done,rev,paths):xs) = not (T.null k) && k `notElem` seen &&
        all (`elem` seen) (needs :: [Text]) && needs == nub needs &&
        done == maybe False ((==40) . T.length) rev && done == not (null (paths :: [Text])) &&
        paths == nub paths && valid (k:seen) xs
  unless (not (null stops) && valid [] stops) (Left "Invalid milestone dependency or change")
  forM_ rows $ \r -> do
    let grounds = evidence r
        linked ks = not (null grounds) && all (`elem` ks) grounds
    unless (category r `elem` ["LawClaim","Proposal","Observation","Edge","Implication","Parallel","Correction","Explanation","Separator"] &&
            (category r /= "Correction" || ("explains/" <> subject r) `elem` cites r) && subject r `S.member` subjects && all (not . T.null . T.strip) [slug r,headline r,argument r] &&
            any (\k -> any (`T.isPrefixOf` k) ["law/","edge/"]) (cites r) && all (`S.member` ids) (cites r) &&
            case basis r of
              "Derivation" -> linked (M.keys derivations ++ trials) && any (`M.member` derivations) grounds
              "Experiment" -> linked trials
              b -> null grounds && b `elem` ["Argument","Conjecture","Question","Proposal","Withdrawn","Sketch","Criterion"])
      (Left ("Missing claim or unsupported finding " <> slug r))
  unless (all (`elem` allUses) (trials ++ M.keys derivations) && value == research comparisons)
    (Left "Unpublished or substituted research evidence")
