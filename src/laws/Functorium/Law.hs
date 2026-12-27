-- The law JSON bridge runs once per export. Keep the generated codecs small.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE DeriveGeneric, FlexibleContexts, FlexibleInstances, OverloadedStrings, GeneralizedNewtypeDeriving #-}

-- | Catalogue specialisation and JSON bridge for the dependency-free syntax.
module Functorium.Law
  ( module Functorium.Law.Syntax, Law, LawIdentifier, Symbol (..), Global (..)
  , Quotation (..), rendering, renderingWith, equation, equationIn, identifiers, validateLaw, uniqueLaws, builtin, operator
  , projectArticle, validateImports, validateArticles, Excerpt (..), LawSource (..), Coverage (..), module Functorium.Law.Reading, methodCoverage, checkMethodUses, renderExpr, inversePair, LawSet (..), validateLawSets
  ) where

import Functorium.Universe (localIds)
import Control.Monad (guard, unless)
import Data.Aeson
import Data.Aeson.Types (Parser)
import Data.Char (isAlphaNum, isAscii, isSymbol, toLower)
import Data.Foldable (toList)
import qualified Data.Set as Set
import Data.List.NonEmpty (NonEmpty)
import Data.Maybe (mapMaybe)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import Data.String (IsString (..))
import GHC.Generics (Generic)
import qualified Data.Text as Text
import Functorium.Declarations (classLabel, declaration, methods, methodLabel)
import Functorium.Identifiers (ClassId)
import Functorium.Law.Reading
import Functorium.Law.Syntax hiding (inversePair, renderExpr, renderLaw)
import qualified Functorium.Law.Syntax as Syntax
import Functorium.LawNames (Quotation (..), quotation, methodOperator, globalInfo, uniqueNames)

data Global = Global { publicModule :: Text, constructorArity :: Maybe Int }
  deriving (Eq, Ord, Show)

type LawIdentifier = ReferenceTo ClassId Global
type Law = LawF LawIdentifier

identifiers :: Law -> [LawIdentifier]
identifiers = toList

-- A concrete receiver in the book is never a module abbreviation.
validateImports :: LawRecord -> [LawIdentifier] -> Either Text ()
validateImports record refs =
  let receivers = Set.fromList [t | Specialised _ _ (Specialisation t) <- refs]
      concrete = Set.fromList [(t,n) | Specialised _ n (Specialisation t) <- refs]
      globals = Set.fromList [publicModule g <> "." <> n | Builtin n g <- refs]
      valid path = case reverse (Text.splitOn "." path) of
        n:parts -> all (\p -> Set.notMember (p,n) concrete &&
                   (Set.notMember p receivers || Set.member path globals)) parts
        _ -> False
  in unless (all valid (sourceImports record)) (Left "Source import shadows an instance qualifier")

-- A glyph changes the presentation of an existing reference. Application,
-- argument order and grouping still come from the checked expression tree.
rendering :: Law -> Rendering
rendering = renderingWith (builtin QPair) (builtin QMinus) operator

renderingWith :: LawIdentifier -> LawIdentifier -> (LawIdentifier -> Maybe Operator) -> Law -> Rendering
renderingWith pair minus fixity law = Rendering printed typeset alternatives
  where
    printed mode = foldMap fst (Syntax.lawPartsWith mode pair minus fixity law)
    byName = Map.fromListWith Set.union [(spelling r,Set.singleton r) | r <- identifiers law]
    eligible = Map.mapMaybe unique byName
    unique rs = case Set.toList rs of
      [r@Builtin{}] -> Just r
      [r@PresentationRef{}] -> Just r
      _ -> Nothing
    symbolic c = not (isAscii c) && isSymbol c
    backtick n = "`" <> n <> "`"
    valid n g = (Text.length g == 1 && Text.all symbolic g) || (Text.all isAlphaNum n && g == backtick n)

    -- An undisclosed glyph must occur in the quotation. Backticks fix
    -- their reference directly. Try distinct eligible identities for the
    -- remaining glyphs, using the very same typesetter as declared notation.
    alternatives q
      | null glyphs || length glyphs > Map.size eligible = []
      | otherwise = mapMaybe typeset (assign (Map.keys eligible) glyphs)
      where
        glyphs = [backtick n | n <- Map.keys eligible, backtick n `Text.isInfixOf` q] ++
          [g | c <- Set.toList (Set.fromList (Text.unpack (Text.filter symbolic q))),
               let g = Text.singleton c, Text.count g q > Text.count g (printed DisplayGroups)]
        assign _ [] = [[]]
        assign ns (g:gs) = [(n,g):rest | n <- ns, valid n g, rest <- assign (filter (/=n) ns) gs]

    typeset names = do
      let resolve (n,glyph) = do
            guard (valid n glyph)
            r <- Map.lookup n eligible
            pure (r,glyph)
      symbols <- Map.fromList <$> traverse resolve names
      guard (Map.size symbols == length names && Set.size (Set.fromList (map snd names)) == length names)
      let sourceOp r | Map.member r symbols = Just (Operator 0 NonAssociative)
                     | otherwise = fixity r
          emit (t,Just r) = Map.findWithDefault t r symbols
          emit (t,_) = t
      pure (\mode -> foldMap emit (Syntax.lawPartsWith mode pair minus sourceOp law))

equation :: Law -> Text
equation = Syntax.renderLaw (builtin QPair) (builtin QMinus) operator

-- The expression retains its reference identity. A function arrow
-- under arr uses ordinary Haskell notation. Concrete class instances
-- use the explicit List/NonEmpty names emitted by the syntax printer.
equationIn :: ClassId -> Law -> Text
equationIn _ = equation

renderExpr :: (LawIdentifier -> Maybe Operator) -> Expr LawIdentifier -> Text
renderExpr = Syntax.renderExpr (builtin QPair) (builtin QMinus)

inversePair :: Law -> Maybe (LawIdentifier,LawIdentifier)
inversePair = Syntax.inversePair (builtin QDot) (builtin QId)

builtin :: Quotation -> LawIdentifier
builtin q = let (n,m,k) = quotation q in Builtin n (Global m k)

known :: Text -> Global -> Bool
known n (Global m k) = fmap fst (globalInfo m n) == Just k

operator :: LawIdentifier -> Maybe Operator
operator (Builtin n (Global m k)) = do
  (arity,op) <- globalInfo m n
  if arity == k then op else Nothing
operator (Specialised c n _) = methodOperator c n
operator (MethodRef c n) = methodOperator c n
operator _ = Nothing

uniqueLaws :: [Law] -> Either Text [Law]
uniqueLaws xs = case uniqueNames [(name l,()) | l <- xs] of
  Left _ -> Left "Duplicate law name within a declaration"
  Right _ -> Right xs

-- | All conditions quantify t, the transformation supplied by the premise.
data LawSet = LawSet { lawSetId :: LawSetId, conditions :: NonEmpty Law }
  deriving (Eq,Show)

validateLawSets :: [LawSet] -> Either Text [LawSet]
validateLawSets sets = do
  table <- either (Left . Text.pack) Right (uniqueNames [(lawSetId s,conditions s) | s <- sets])
  unless (Map.keys table == localIds) (Left "Missing transformation law set")
  mapM_ validate table
  pure sets
  where
    validate ls = do
      _ <- uniqueLaws (toList ls)
      mapM_ check ls
    check l = do
      _ <- validateLaw l
      unless (any bindsT (premises l) && not (any referencesSet (premises l)))
        (Left "Expected unconditional transformation parameter t")
    bindsT (ForAll ns) = "t" `elem` ns
    bindsT _ = False
    referencesSet Transformation{} = True
    referencesSet _ = False

validateLaw :: Law -> Either Text Law
validateLaw law = do
  checkBindings constructorArity law
  mapM_ check (identifiers law)
  pure law
  where
    check (Specialised c n _) = check (MethodRef c n)
    check (MethodRef c n) = unless (any ((== n) . methodLabel) (methods (declaration c)))
      (Left ("Unknown method " <> classLabel c <> "." <> n))
    check (Builtin n g) = unless (known n g) (Left ("Invalid global " <> n))
    check _ = pure ()

instance ToJSON LawIdentifier where
  toJSON (Specialised cls n (Specialisation ty)) = object ["kind" .= String "method","class" .= cls,"name" .= n,
    "instance" .= String ty]
  toJSON (MethodRef cls n) = object ["kind" .= String "method","class" .= cls,"name" .= n]
  toJSON (PresentationRef cls n) = object ["kind" .= String "presentation","class" .= cls,"name" .= n]
  toJSON (Local n) = object ["kind" .= String "local","name" .= n]
  toJSON (Builtin n g) = object ["kind" .= String "builtin","name" .= n,
                               "module" .= publicModule g,
                               "arity" .= constructorArity g]

instance FromJSON LawIdentifier where
  parseJSON = withObject "law identifier" $ \o -> do
    k <- o .: "kind" :: Parser Text
    n <- o .: "name"
    case k of
      "method" -> do
        c <- o .: "class"
        ty <- o .:? "instance" :: Parser (Maybe Text)
        case ty of
          Nothing -> pure (MethodRef c n)
          Just t | not (Text.null (Text.strip t)) -> pure (Specialised c n (Specialisation t))
          _ -> fail "Unknown instance qualifier"
      "presentation" -> PresentationRef <$> o .: "class" <*> pure n
      "local" -> pure (Local n)
      "builtin" -> do
        g <- Global <$> o .: "module" <*> o .: "arity"
        unless (not (Text.null n) && publicAddress (publicModule g <> "." <> n)) (fail "Invalid quoted name")
        pure (Builtin n g)
      _ -> fail "Unknown law identifier kind"

options :: Options
options = defaultOptions { constructorTagModifier = tag, sumEncoding = TaggedObject "kind" "contents" }
  where
    tag ":@" = "apply"
    tag (h:t) = toLower h : t
    tag [] = []

-- Compact references are local to one exchange dictionary.
newtype Symbol = Symbol Int deriving (Eq, Ord, ToJSON, FromJSON)

instance ToJSON (Pattern LawIdentifier) where toJSON = genericToJSON options
instance FromJSON (Pattern LawIdentifier) where parseJSON = genericParseJSON options
instance ToJSON (Pattern Symbol) where toJSON = genericToJSON options
instance FromJSON (Pattern Symbol) where parseJSON = genericParseJSON options
instance ToJSON (Expr LawIdentifier) where toJSON = genericToJSON options
instance FromJSON (Expr LawIdentifier) where parseJSON = genericParseJSON options
instance ToJSON (Expr Symbol) where toJSON = genericToJSON options
instance FromJSON (Expr Symbol) where parseJSON = genericParseJSON options

instance ToJSON (Premise LawIdentifier) where toJSON = encodePremise
instance ToJSON (Premise Symbol) where toJSON = encodePremise
instance FromJSON (Premise LawIdentifier) where parseJSON = parsePremise
instance FromJSON (Premise Symbol) where parseJSON = parsePremise

encodePremise :: ToJSON (Expr ref) => Premise ref -> Value
encodePremise p = object ["kind" .= String k,"contents" .= v]
    where (k,v) = case p of
            ForAll ns -> ("forAll",toJSON ns)
            Define n x -> ("define",toJSON (n,x))
            Assuming x y -> ("assuming",toJSON (x,y))
            Strict x -> ("strict",toJSON x)
            Transformation key x -> ("transformation",toJSON (show key,x))

parsePremise :: FromJSON (Expr ref) => Value -> Parser (Premise ref)
parsePremise = withObject "premise" $ \o -> do
    k <- o .: "kind" :: Parser Text
    case k of
      "forAll" -> ForAll <$> o .: "contents"
      "define" -> uncurry Define <$> o .: "contents"
      "assuming" -> uncurry Assuming <$> o .: "contents"
      "strict" -> Strict <$> o .: "contents"
      "transformation" -> do
        (key,x) <- o .: "contents"
        Transformation <$> parseSetId key <*> pure x
      _ -> fail "Unknown premise"

instance ToJSON LawSet where
  toJSON (LawSet key ls) = object ["id" .= show key,"conditions" .= ls]
instance FromJSON LawSet where
  parseJSON = withObject "law set" $ \o ->
    LawSet <$> (o .: "id" >>= parseSetId) <*> o .: "conditions"

-- The exchange transports syntax only. Renderings and inverse pairs
-- are consumers of this syntax. Reject attempts to inject either.
instance ToJSON Law where toJSON = encodeFormula
instance ToJSON (LawF Symbol) where toJSON = encodeFormula
encodeFormula :: (ToJSON (Expr r), ToJSON (Premise r)) => LawF r -> Value
encodeFormula law = object
    ["name" .= name law, "premises" .= premises law, "expressions" .= toList (expressions law)]

parseFormula :: (FromJSON (Expr ref), FromJSON (Premise ref)) => Value -> Parser (LawF ref)
parseFormula = withObject "law" $ \o -> do
    unless (length o == 3) (fail "Unexpected derived law metadata")
    conclusion <- o .: "expressions" >>= \xs -> case xs of
      x:y:rest -> pure (Conclusion x y rest)
      _ -> fail "A law needs at least two expressions"
    Law <$> o .: "name" <*> o .: "premises" <*> pure conclusion

instance FromJSON (LawF Symbol) where parseJSON = parseFormula
instance FromJSON Law where
  parseJSON v = parseFormula v >>= either (fail . Text.unpack) pure . validateLaw

-- | What the cited Haddock supplies and where each equation comes from.
data Coverage = Documented | Descriptive | Unspecified deriving (Eq, Show, Generic)
instance ToJSON Coverage
instance FromJSON Coverage

-- | A selection is a reference when it quotes a recorded assertion.
data Excerpt = FullPassage | ForLaw Text | Editorial | Excerpt Text deriving (Eq, Show, Generic)
instance IsString Excerpt where fromString = Excerpt . fromString
instance ToJSON Excerpt where toJSON = genericToJSON options
instance FromJSON Excerpt where parseJSON = genericParseJSON options

-- | Editorial metadata. No source text, obligation or owner is copied from the book.
data LawSource = LawSource
  { coverage :: Coverage
  , selection :: Excerpt
  , notes :: [Text]
  , lawless :: Map.Map Text Text
  } deriving (Eq, Show, Generic)

instance ToJSON LawSource
instance FromJSON LawSource

projectArticle :: LawRecord -> ClassId -> Coverage -> Excerpt -> Map.Map Text Text -> LawSource
projectArticle record c origin sel = LawSource origin chosen comments
  where
    essays = [(docDisposition d,docPassage d) | d <- flatten (ourStatements record)]
    comments = [t | (Explains k,t) <- essays, c == k]
    chosen = case sel of
      Editorial -> case [t | (Summary k,t) <- essays, c == k] of
        [t] -> Excerpt t
        _ -> Editorial
      _ -> sel

-- Select recorded sentences by identity. Reprints at different locations
-- must agree, or the reader would see an order-dependent excerpt.
validateArticles :: LawRecord -> [(ClassId,LawSource)] -> Either Text ()
validateArticles record = mapM_ check
  where
    haddocks = [(l,e) | LawReading (Haddock _ _ l) es <- lawReadings record, e <- es]
    quotes = Map.fromListWith Set.union
      [(r,Set.singleton (docPassage e)) | (_,e) <- haddocks, Written r _ <- [docDisposition e]]
    repaired = Set.fromList $
      [c | Original (LawRef (ClassOwner c) _) Corrected _ <- editorialClaims record] ++
      [c | (_,e) <- haddocks, Just Erratum{} <- [docCorrection e],
           Written (LawRef (ClassOwner c) _) _ <- [docDisposition e]]
    here c (ClassDoc k) = c == k
    here c (MethodDoc k _) = c == k
    here _ _ = False
    present = not . Text.null . Text.strip
    check (c,s) = do
      let requiresNote = coverage s == Unspecified || Set.member c repaired
          valid = case selection s of
            Editorial -> False
            Excerpt t -> present t
            FullPassage -> any (here c . fst) haddocks
            ForLaw n -> maybe False ((==1) . Set.size) (Map.lookup (LawRef (ClassOwner c) n) quotes)
      unless (valid && all present (notes s) && (not requiresNote || not (null (notes s))))
        (Left ("Missing or ambiguous article material for " <> classLabel c))

-- Each declaration needs a law of its own class or an explicit reason.
-- A matching spelling in another class or the builtin namespace cannot count.
methodCoverage :: ClassId -> [LawIdentifier] -> Map.Map Text Text -> Either Text ()
methodCoverage c = checkMethodUses c (map methodLabel (methods (declaration c)))

checkMethodUses :: ClassId -> [Text] -> [LawIdentifier] -> Map.Map Text Text -> Either Text ()
checkMethodUses c labels refs exceptions = do
  let expected = Set.fromList labels
      used = Set.fromList [n | MethodRef k n <- refs, k == c]
      missing = expected `Set.difference` used
  unless (Map.keysSet exceptions == missing && all (not . Text.null . Text.strip) exceptions)
    (Left (classLabel c <> " needs exactly these lawless declarations: " <>
           Text.intercalate ", " (Set.toList missing)))
