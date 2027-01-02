{-# LANGUAGE OverloadedStrings, DeriveGeneric #-}
-- The canonical codec runs at publication and in checks. Avoid specialising the nested Aeson instances.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}

-- | The wire vocabulary. No TH names, quotation lookups, alternative law terms,
-- reverse links, class verdicts or hierarchy entries cross this boundary.
module Functorium.LawExchange (Exchange(..), Language(..), Block(..), Role(..), Selection(..), genericHeads, pairParametersOf, setContext, localLanguage, encodeBook, readBook) where

import Control.Monad (unless,forM_)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Char (toLower)
import qualified Functorium.Law.Facts as F
import qualified Data.IntMap as IntMap
import qualified Data.List.NonEmpty as NE
import Data.Map.Strict (Map)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import Data.Text (Text)
import qualified Data.Text as Text
import qualified Functorium.Laws as Book
import Functorium.Identifiers
import Functorium.Law
import Functorium.Law.Syntax (renderLaw)
import GHC.Generics (Generic)

-- Only law sets need their own class context. A presentation's class
-- comes from the equivalence relation, a class law's from its owner.
data Block = Block { owner :: Owner, definitions :: [LawF Symbol] } deriving (Generic, Eq)
-- One closed inventory of printer roles. Wire keys and uniqueness checks
-- follow it even for builtins absent from the published equations.
data Role = Pair | Minus | Dot | Identity deriving (Bounded,Enum,Eq,Ord,Show)
quotationFor :: Role -> Quotation
quotationFor Pair = QPair
quotationFor Minus = QMinus
quotationFor Dot = QDot
quotationFor Identity = QId

tagFor :: Role -> String
tagFor = map toLower . show

instance ToJSON Role where toJSON = toJSON . tagFor
instance FromJSON Role where
  parseJSON value = do
    tag <- parseJSON value
    case [r | r <- [minBound..maxBound], tagFor r == tag] of
      [r] -> pure r
      _ -> fail ("Unknown printer role " ++ tag)

type Vocabulary = [(LawIdentifier,Maybe (Int,String),Maybe Role)]
type Contexts = [(String,ClassId)]
type PairParameters = [(Text,Text,Text)]
data Language = Language Vocabulary Contexts PairParameters [Book.Report] deriving (Eq,Show)

genericHeads :: Language -> Set.Set (LawRef,[Text])
genericHeads (Language _ _ _ ts) = Set.fromList [(r,h) | Book.Report r h _ n _ _ _ <- ts,n>0]

pairParametersOf :: Language -> PairParameters
pairParametersOf (Language _ _ ps _) = ps

setContext :: Language -> LawSetId -> Maybe ClassId
setContext (Language _ scope _ _) k = lookup (show k) scope
data Selection = Selection Coverage Excerpt (Map Text Text) deriving (Generic,Eq)
instance ToJSON Selection
instance FromJSON Selection

data Exchange = Exchange
  { pinVocabulary :: [Text]
  , symbols :: Vocabulary
  , blocks :: [Block]
  , contexts :: Contexts
  , pairingParameters :: PairParameters
  , facts :: F.Normal
  , shapeTrials :: [Book.Report]
  , trials :: [(LawRef,[([Text],Int,Maybe Text)])]
  , articles :: Map ConceptId Selection
  } deriving (Generic, Eq)

instance ToJSON Block
instance FromJSON Block
instance ToJSON Exchange
instance FromJSON Exchange

type Groups = Map Owner [Law]

localLanguage :: [(Owner,ClassId,[Law])] -> Language
localLanguage book = Language [(r,fixity r,role r) | r <- refs]
    [(show k,c) | (SetOwner k,c,_) <- book] Book.pairParameters Book.shapeCoverage
  where
    roles = [(builtin (quotationFor k),k) | k <- [minBound..maxBound]]
    role r = lookup r roles
    fixity r = case operator r of Just (Operator n a) -> Just (n, show a); _ -> Nothing
    refs = Map.keys (Map.fromList [(r,()) | r <- map fst roles ++ [i | (_,_,ls) <- book, l <- ls, i <- identifiers l]])

encodeBook :: Language -> Map ConceptId LawSource -> LawRecord -> [Observation] -> Map LawRef [([Text],Int,Maybe Text)] -> Groups -> Exchange
encodeBook (Language vocabulary scope params shapes) sources record cases checked groups =
  Exchange pinKinds vocabulary
    [Block who (map (fmap (\r -> Map.findWithDefault (Symbol (-1)) r table)) ls) | (who,ls) <- Map.toAscList groups]
    scope params
    (F.indexRecord record cases) shapes (Map.toAscList checked) (Map.map project sources)
  where
    project src = Selection (coverage src) sel (lawless src)
      where sel = case selection src of Excerpt{} -> Editorial; other -> other
    table = Map.fromList (zip [r | (r,_,_) <- vocabulary] (map Symbol [0..]))

-- All decoding inputs, including the names of special operators,
-- come from the wire. GHC conformance is a separate producer check.
readBook :: Map Package Text -> Value
         -> Parser (Language, Map ConceptId LawSource, LawRecord, [Observation], Map LawRef [([Text],Int,Maybe Text)], Groups, [LawSet])
readBook versions value = do
  index <- parseJSON value
  unless (pinVocabulary index == pinKinds) (fail "Unknown pin vocabulary")
  let entriesById = IntMap.fromList (zip [0..] [r | (r,_,_) <- symbols index])
      ref (Symbol i) = maybe (fail "Missing symbol") pure (IntMap.lookup i entriesById)
      audited = either (fail . Text.unpack) pure
      expand l = do
        result <- traverse ref l
        audited (checkBindings constructorArity result)
        pure result
      group (Block who ls) = do
        xs <- traverse expand ls >>= audited . uniqueLaws
        pure (who,xs)
  let vocabulary = symbols index
      special tag = case [r | (r,_,Just key) <- vocabulary, tag == key] of
        [r@Builtin{}] -> pure r
        _ -> fail ("Missing or ambiguous builtin " ++ tagFor tag)
  roles <- traverse special (Map.fromList [(r,r) | r <- [minBound..maxBound]])
  (record,cases) <- F.project (facts index)
  let ms = [(pkgName p,m) | p <- recordPackages record, m <- pkgModules p]
  unless (all (\p -> Map.lookup (pkgName p) versions == Just (pkgVersion p)) (recordPackages record))
    (fail "Inconsistent reading versions")
  let
      articlesFor (Class c) (Selection origin sel exceptions) = pure (projectArticle record c origin sel exceptions)
      articlesFor _ _ = fail "Article without class"
      lang = Language (symbols index) (contexts index) (pairingParameters index) (shapeTrials index)
      checked = Map.fromList (trials index)
  let tested = [(r,h,n,w) | (r,hs) <- trials index,(h,n,w) <- hs]
      runs = [(r,h,n) | Book.Report r h _ n _ _ _ <- shapeTrials index]
      failed = Set.fromList [(r,h,w) | Book.Report r h _ _ _ _ (Just w) <- shapeTrials index]
      genericFailures = Set.fromList [(r,caseInstance t,caseSupport t) | t <- cases,
                                 LawSubject r <- [caseSubject t],caseScope t == GenericProbe]
  unless (null (coverageGaps tested runs) && failed == genericFailures) (fail "Incomplete generic law coverage")
  sources <- Map.traverseWithKey articlesFor (articles index)
  groups <- Map.fromList <$> traverse group (blocks index)
  let canonical = encodeBook lang sources record cases checked groups
      refs = [r | (r,_,_) <- vocabulary]
      used = Map.fromList [(r,()) | r <- [i | ls <- Map.elems groups, l <- ls, i <- identifiers l] ++
                                      [i | (i,_,Just _) <- vocabulary]]
      op Nothing = pure Nothing
      op (Just (n,a)) | 0 <= n && n <= 9, [dir] <- filter ((==a) . show)
                        [AssociatesLeft,AssociatesRight,NonAssociative] = pure (Just (Operator n dir))
      op _ = fail "Invalid operator"
      classes = [c | (_,m) <- ms, c <- modClasses m]
      known = Map.fromList [(clsName c,map fst (clsMethods c)) | c <- classes]
      valid (PresentationRef c _) = Map.member c known
      valid (MethodRef c n) = n `elem` Map.findWithDefault [] c known
      valid (Specialised c n _) = valid (MethodRef c n)
      valid (Builtin n g) = not (Text.null n || Text.null (publicModule g)) && all (>=0) (constructorArity g)
      valid _ = True
      sets = [LawSet k ls | (SetOwner k,rows) <- Map.toList groups, Just ls <- [NE.nonEmpty rows]]
  unless (index == canonical && value == toJSON canonical) (fail "Noncanonical law index")
  unless (refs == Map.keys used && all valid refs) (fail "Invalid or unused symbol")
  unless (length classes == Map.size known && Map.keys known == [c | ClassOwner c <- Map.keys groups] &&
          map fst (contexts index) == map (show . lawSetId) sets &&
          all ((`Map.member` known) . snd) (contexts index) &&
          and [Map.member (SetOwner k) groups | ls <- Map.elems groups, l <- ls,
               Transformation k _ <- premises l]) (fail "Invalid context inventory")
  forM_ (Map.toList known) $ \(c,labels) -> do
    article <- maybe (fail "Missing class article") pure (Map.lookup (Class c) sources)
    let ls = Map.findWithDefault [] (ClassOwner c) groups
    audited (checkMethodUses c labels (concatMap identifiers ls) (lawless article))
  fixities <- Map.fromList <$> traverse (\(r,v,_) -> (,) r <$> op v) vocabulary
  let render = renderLaw (roles Map.! Pair) (roles Map.! Minus) (\r -> Map.findWithDefault Nothing r fixities)
  audited $ validatePortable record [(LawRef who (name l),render l) | (who,ls) <- Map.toList groups, l <- ls]
  pure (lang,sources,record,cases,checked,groups,sets)
