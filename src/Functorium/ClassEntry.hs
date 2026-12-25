{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

module Functorium.ClassEntry (classEntry, resolveLaws, resolveLaw, resolveIdentifier
  , Statement (..), Part (..), superclassEdges, Note (..), attachDescriptions) where

import Data.Char (isAlpha)
import Data.List (nub,sortOn)
import Data.String (IsString (..))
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

-- | Literals are opaque. Only marked occurrences contribute references.
-- References supply both the visible spelling and the catalogue identity.
data Part = Literal Text | Method Text | Qualified C.ClassId Text
          | Alias Text Text | Presented Text | Function Text

instance IsString Part where
  fromString = Literal . Text.pack

data Statement = Law Text [Part] | Inverse Text Part Part

-- | Unqualified methods must have an unambiguous declaration in scope.
-- Coherence laws can name an external method with Qualified.
resolveIdentifier :: C.ClassId -> [C.ClassId] -> Text -> Either Text C.LawIdentifier
resolveIdentifier cls scope n
  | cls `elem` owners = method cls
  | otherwise = case filter (`elem` scope) owners of
      [] -> Left ("Unknown method " <> n <> " in " <> classLabel cls)
      [c] -> method c
      cs -> Left ("Ambiguous " <> n <> " in " <> classLabel cls <> " among " <>
                  Text.intercalate ", " (map classLabel cs))
  where
    method c = Right (C.MethodRef c n)
    owners = Map.findWithDefault [] n methodNames

methodNames :: Map.Map Text [C.ClassId]
methodNames = Map.fromListWith (++)
  [(methodLabel m,[classId d]) | d <- declarations, m <- methods d]

resolveLaw :: C.ClassId -> [Text] -> Statement -> Either Text C.Law
resolveLaw cls presented statement = case statement of
  Law label parts -> do
    chunks <- traverse render parts
    pure (C.Equation label (Text.concat (map fst chunks)) (concatMap snd chunks))
  Inverse label f g -> C.LeftInverse label <$> reference f <*> reference g
  where
    scoped = resolveIdentifier cls (ancestors cls)
    render (Literal s) = Right (s,[])
    render part = do
      ref <- reference part
      pure (C.spelling ref,[ref])
    reference (Method n) = scoped n
    reference (Qualified c n) = resolveIdentifier c [] n
    reference (Alias alias n) = do
      ref <- scoped n
      case ref of
        C.MethodRef c m -> Right (C.MethodAlias alias c m)
        _ -> Left ("Expected a method for " <> alias)
    reference (Presented n)
      | n `elem` presented = Right (C.PresentationRef cls n)
      | otherwise = Left ("Unknown presentation operation " <> n)
    reference (Function n)
      | n `elem` ["id",".","<$>"] = Right (C.Builtin n)
      | otherwise = Left ("Unknown builtin " <> n)
    reference (Literal t) = Left ("Expected a law reference, got " <> t)

resolveLaws :: C.ClassId -> [Text] -> C.DocumentationFor Statement -> C.Documentation
resolveLaws cls presented doc =
  doc { C.laws = either (error . Text.unpack) id (traverse (resolveLaw cls presented) (C.laws doc)) }

-- Examples select introductory methods and can include default bodies.
-- The class header and every edge come from the same ordered context.
classEntry :: C.ClassId -> [Note] -> C.DocumentationFor Statement -> (C.ConceptId,C.Concept)
classEntry key notes doc =
  (C.Class key,C.Typeclass (classPackage d) (classModule d)
    (resolveLaws key [] doc) { C.definition = header <> body, C.instances = rows })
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
