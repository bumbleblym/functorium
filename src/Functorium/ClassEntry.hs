-- Class pages are assembled once per export. Avoid specialising their text builders.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE OverloadedStrings #-}

module Functorium.ClassEntry (classEntry, module Functorium.Law.Author,
   superclassEdges, Note (..), attachDescriptions) where

import Data.Char (isAlpha)
import Data.List (sortOn)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Contexts (notCompared)
import Functorium.Declarations
import Functorium.Law.Author
import Functorium.Laws (classLaws)
import qualified Functorium.Model as C
import Functorium.Ty

short :: C.ClassId -> Text
short = Text.takeWhileEnd (/= '.') . classLabel

renderSuper :: Super -> Text
renderSuper (Super bs cls args) = prefix <> Text.unwords (short cls : map argument args)
  where
    prefix | null bs = ""
           | otherwise = "forall " <> Text.unwords [nameText n | Binder n _ <- bs] <> ". "
    argument t@(App _ []) = renderTy t
    argument t = "(" <> renderTy t <> ")"

superclassEdges :: [C.Superclass]
superclassEdges =
  [C.Superclass cls (classId d) (renderSuper s) [nameText n | Binder n _ <- bs] (map renderTy args) (plainParent s)
  | d <- declarations, s@(Super bs cls args) <- parents d]

-- Keys are the ordered, alpha-normalised arguments of an instance head.
-- Notes on specialisations share their general instance and its context.
data Note = Note [Text] Text deriving (Eq,Show)

renderInstance :: InstanceDecl -> Text
renderInstance i = renderContext (map requirement (instanceContext i)) <>
  renderConstraint (Class (className (instanceClass i)) (map publicArgument (instanceArguments i)))
  where
    requirement (Assumes t) = renderTy (publicArgument t)
    requirement (Requires [] [] goal) = renderConstraint (publicPredicate goal)
    requirement (Requires bs cs goal) =
      let prefix = if null bs then "" else "forall " <> Text.unwords [nameText n | Binder n _ <- bs] <> ". "
      in "(" <> prefix <> renderContext (map (renderConstraint . publicPredicate) cs) <> renderConstraint (publicPredicate goal) <> ")"

-- A description may annotate an existing instance only. Report missing
-- and ambiguous targets with their class and full argument list.
attachDescriptions :: ClassDecl -> [Note] -> Either Text [C.Instance]
attachDescriptions d notes = do
  links <- traverse target (zip [0::Int ..] notes)
  let descriptions = Map.fromListWith (flip (++)) [(i,[pair]) | (i,pair) <- links]
      annotate (i,key) =
        let row text = C.DeclaredInstance key (renderInstance i) $ Text.unwords
              ([text | not (Text.null text)] ++ ["The comparison skips this instance because its context has a " <> r <> "." | Just r <- [notCompared i]])
        in case Map.lookup i descriptions of
          Just ns@((rank,_):_) -> (rank,row (Text.intercalate " " (map snd ns)))
          _ -> (length notes,row "")
  pure (map snd (sortOn fst (map annotate public)))
  where
    public = [(i,key) | i <- instanceDecls d, Just key <- [headKey i]]
    index = Map.fromListWith (++) [(headLabel i,[i]) | (i,_) <- public]
    target (rank,Note args desc) = case Map.findWithDefault [] args index of
      [i] -> Right (i,(rank,desc))
      [] -> Left ("no instance for " <> key)
      _ -> Left ("ambiguous instance for " <> key)
      where key = Text.unwords (classLabel (classId d) : args)

-- Examples select introductory methods and can include default bodies.
-- The class header and every edge come from the same ordered context.
classEntry :: C.ClassId -> [Note] -> ([C.Law] -> C.Documentation) -> (C.ConceptId,C.Concept)
classEntry key notes make =
  (C.Class key,C.Typeclass (classPackage d) (classModule d)
    doc { C.definition = header <> body, C.instances = rows })
  where
    doc = make (classLaws key)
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
    pretty (Quant Universal _ cs t) = layout (renderTy (Quant Universal [] cs t))
    pretty t = layout (renderTy t)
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
