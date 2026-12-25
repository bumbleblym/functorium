{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

module Functorium.ClassEntry (classEntry, classWithAliases, resolveLaws, resolveIdentifier, superclassEdges, Note (..), attachDescriptions) where

import Data.Char (isAlpha, isAlphaNum)
import Data.List (nub,sortOn)
import Data.Maybe (catMaybes)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Declarations
import qualified Functorium.Model as C
import Functorium.Term

short :: C.ClassId -> Text
short = Text.takeWhileEnd (/= '.') . classLabel

renderSuper :: Super -> Text
renderSuper (Super bs cls args) = prefix <> Text.unwords (short cls : map argument args)
  where
    prefix | null bs = ""
           | otherwise = "forall " <> Text.unwords [nameText n | Binder n _ <- bs] <> ". "
    argument t@(App _ []) = renderTerm t
    argument t = "(" <> renderTerm t <> ")"

superclassEdges :: [C.Superclass]
superclassEdges =
  [C.Superclass cls (classId d) (renderSuper s) [nameText n | Binder n _ <- bs] (map renderTerm args) (plainParent s)
  | d <- declarations, s@(Super bs cls args) <- parents d]

-- Keys are the ordered, alpha-normalised arguments of an instance head.
-- Notes on specialisations share their general instance and its context.
data Note = Note [Text] Text deriving (Eq,Show)

headKey :: InstanceDecl -> [Text]
headKey i = map (renderTerm . rename) args
  where
    args = instanceArguments i
    vars (App h xs) = [x | Var x <- [h]] ++ concatMap vars xs
    vars _ = []
    env = Map.fromList (zip (nub (concatMap vars args)) (map singletonName ['a'..]))
    rename (App (Var x) xs) = App (Var (env Map.! x)) (map rename xs)
    rename (App h xs) = App h (map rename xs)
    rename t = t

renderInstance :: InstanceDecl -> Text
renderInstance i = renderContext (map requirement (instanceContext i)) <>
  renderConstraint (Class (className (instanceClass i)) (instanceArguments i))
  where
    requirement (Assumes t) = renderTerm t
    requirement (Requires [] [] goal) = renderConstraint goal
    requirement (Requires bs cs goal) =
      let prefix = if null bs then "" else "forall " <> Text.unwords [nameText n | Binder n _ <- bs] <> ". "
      in "(" <> prefix <> renderContext (map renderConstraint cs) <> renderConstraint goal <> ")"

-- A description may annotate an existing instance only. Report missing
-- and ambiguous targets with their class and full argument list.
attachDescriptions :: ClassDecl -> [Note] -> Either Text [C.Instance]
attachDescriptions d notes = do
  links <- traverse target (zip [0::Int ..] notes)
  let descriptions = Map.fromListWith (flip (++)) [(i,[pair]) | (i,pair) <- links]
      annotate i = case Map.lookup i descriptions of
        Just ns@((rank,_):_) -> (rank,C.Instance (renderInstance i) (Text.intercalate " " (map snd ns)))
        _ -> (length notes,C.Instance (renderInstance i) "")
  pure (map snd (sortOn fst (map annotate (instanceDecls d))))
  where
    index = Map.fromListWith (++) [(headKey i,[i]) | i <- instanceDecls d]
    target (rank,Note args desc) = case Map.findWithDefault [] args index of
      [i] -> Right (i,(rank,desc))
      [] -> Left ("no instance for " <> key)
      _ -> Left ("ambiguous instance for " <> key)
      where key = Text.unwords (classLabel (classId d) : args)

builtin :: Text -> Bool
builtin n = n `elem` ["id",".","<$>"]

-- A law can also cite another interface (e.g. divide in Divise).
-- Use a unique external declaration only after searching the hierarchy.
-- Shared paths to the same declaration do not introduce ambiguity.
resolveIdentifier :: C.ClassId -> [C.ClassId] -> Text -> Either Text (Maybe C.LawIdentifier)
resolveIdentifier cls scope n
  | cls `elem` owners = method cls
  | otherwise = case filter (`elem` scope) owners of
      [] | builtin n -> Right (Just (C.Builtin n))
         | otherwise -> unique owners
      inherited -> unique inherited
  where
    method c = Right (Just (C.MethodRef c n))
    owners = Map.findWithDefault [] n methodNames
    unique [] = Right Nothing
    unique [c] = method c
    unique cs = Left ("Ambiguous " <> n <> " in " <> classLabel cls <> " among " <>
                      Text.intercalate ", " (map classLabel cs))

methodNames :: Map.Map Text [C.ClassId]
methodNames = Map.fromListWith (++)
  [(methodLabel m,[classId d]) | d <- declarations, m <- methods d]

-- Tokenise whole symbols so <.> never contributes a composition.
resolveLaws :: C.ClassId -> [Text] -> [(Text,Text)] -> [C.Law] -> [C.Law]
resolveLaws cls presented aliases = map resolve
  where
    scope = ancestors cls
    resolve law = law { C.identifiers = either (error . Text.unpack) catMaybes $
      references (C.identifiers law) (tokens (C.equation law)) }
    -- An explicit reference consumes one occurrence, in equation order.
    -- This lets the two identities in arr id = id have different types.
    references [] ns = traverse reference ns
    references _ [] = Left "Unused explicit law reference"
    references hints@(hint:rest) (n:ns) = case hint of
      C.Builtin m | m == n ->
        if builtin n then use else Left ("Unknown builtin " <> n)
      C.MethodRef c m | m == n ->
        if c `elem` Map.findWithDefault [] n methodNames then use
        else Left ("Invalid explicit law reference " <> n)
      _ -> (:) <$> reference n <*> references hints ns
      where use = (Just hint :) <$> references rest ns
    reference n
      | Just m <- lookup n aliases = do
          ref <- resolveIdentifier cls scope m
          case ref of
            Just (C.MethodRef c _) | c `elem` (cls:scope) -> Right (Just (C.MethodAlias n c m))
            _ -> Left ("Invalid local spelling " <> n)
      | n `elem` presented, not (any (`elem` (cls:scope)) (Map.findWithDefault [] n methodNames)) =
          Right (Just (C.PresentationRef cls n))
      | otherwise = resolveIdentifier cls scope n
    tokens t = case Text.uncons t of
      Nothing -> []
      Just (x,xs) | word x -> takeToken word
                  | symbol x -> takeToken symbol
                  | otherwise -> tokens xs
      where takeToken p = let (name,rest) = Text.span p t in name : tokens rest
    word c = isAlphaNum c || c == '_' || c == '\''
    symbol c = c `elem` ("!#$%&*+./<=>?@\\^|~:-" :: String)

-- Examples select introductory methods and can include default bodies.
-- The class header and every edge come from the same ordered context.
classEntry :: C.ClassId -> [Note] -> C.Documentation -> (C.ConceptId,C.Concept)
classEntry = classWithAliases []

-- Local notation such as both = divide diagonal refers to a method
-- of this class or one of its ancestors. Keep the spelling in the law.
classWithAliases :: [(Text,Text)] -> C.ClassId -> [Note] -> C.Documentation -> (C.ConceptId,C.Concept)
classWithAliases aliases key notes doc =
  (C.Class key,C.Typeclass (classPackage d) (classModule d)
    doc { C.definition = header <> body, C.instances = rows
        , C.laws = resolveLaws key [] aliases (C.laws doc) })
  where
    d = declaration key
    rows = either (error . Text.unpack) id (attachDescriptions d notes)
    header = "class " <> context <> Text.unwords (short key : args) <> deps
    args = [nameText n | Binder n _ <- parameters d]
    context = case parents d of
      [] -> ""
      [s@(Super [] _ _)] -> renderSuper s <> " => "
      ss -> "(" <> Text.intercalate ", " (map renderSuper ss) <> ") =>" <> separator
    separator | key `elem` [C.MonadPlus,C.Traversable,C.Traversable1,C.Bifunctor,C.Bitraversable] = "\n      "
              | otherwise = " "
    deps = case dependencies d of
      [] -> ""
      fds -> " | " <> Text.intercalate ", " [a <> " -> " <> b | (a,b) <- fds]
    -- Documentation selects the introductory operations, and can supply
    -- associated types or default equations. Inherited operations appear
    -- in the guide but have no method declaration here.
    extras = Text.lines (C.definition doc)
    selected = [(label,t) | op <- C.operations doc
                           , m@(MethodDecl _ t) <- methods d
                           , let name = methodLabel m
                           , let label = prefix name, op == name || op == label]
    prefix name | Text.any isAlpha name = name
                | otherwise = "(" <> name <> ")"
    linesOf (label,t) = ("  " <> pad label <> " :: " <> pretty t) :
                         [line | line <- extras, ("  " <> label <> " = ") `Text.isPrefixOf` line]
    pad label | key `elem` [C.Applicative,C.Category] = Text.justifyLeft width ' ' label
              | otherwise = label
    width = maximum (map (Text.length . fst) selected)
    pretty (Quant Universal _ cs t) = layout (renderTerm (Quant Universal [] cs t))
    pretty t = layout (renderTerm t)
    layout = wrap . commas . Text.replace "Contra.Rep" "Rep"
    wrap | key `elem` [C.Traversable,C.Traversable1,C.Bifoldable,C.Bitraversable] =
             Text.replace " => " " =>\n    "
         | otherwise = id
    commas | key `elem` [C.MonadZip,C.Arrow,C.ArrowLoop,C.Divise,C.Divisible] =
               Text.replace ", " ","
           | otherwise = id
    body = case filter (Text.isPrefixOf "  type ") extras ++ concatMap linesOf selected of
      [] -> ""
      ls -> " where\n" <> Text.intercalate "\n" ls
