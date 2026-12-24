{-# LANGUAGE OverloadedStrings #-}

-- | Projections of the typed class table used by the catalogue and evidence.
module Functorium.Declarations
  ( module Functorium.Declarations.Table
  , declarations, declaration, classKinds, checkDeclaration, superclassEdges, classEntry
  , classLabel, parameterKind ) where

import Data.Char (isAlpha)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Declarations.Table
import qualified Functorium.Model as C
import Functorium.Term
import qualified Functorium.Variance as V

-- The published package versions are independent of the build machine.
declarations :: [ClassDecl]
declarations = declarationsFor (Versions True True)

declaration :: C.ClassId -> ClassDecl
declaration = (byId Map.!)
  where byId = Map.fromList [(classId d,d) | d <- declarations]

classLabel :: C.ClassId -> Text
classLabel = C.conceptName . C.Class

short :: C.ClassId -> Text
short = Text.takeWhileEnd (/= '.') . classLabel

className :: C.ClassId -> Name
className = named . classLabel

named :: Text -> Name
named text = maybe (error "empty predicate name") id (mkName text)

classKinds :: Map.Map Name [Kind]
classKinds = Map.fromList $
  [(className (classId d),[kind | Binder _ kind <- parameters d]) | d <- declarations] ++
  [(named label,[Type]) | label <- ["Eq","Ord","Num","Integral"]] ++ [(named "Coercible",[Type,Type])]

-- Class variables and method variables are distinct scopes. Check each
-- superclass at the full applied type, including any quantified arguments.
checkDeclaration :: ClassDecl -> Either (KindRule,KindError) ()
checkDeclaration decl = do
  let check = inferKindWith (Just classKinds) (parameters decl)
  _ <- check (unit Product)
  mapM_ (\(Super bs cls xs) -> check (Quant Universal bs [Class (className cls) xs] (unit Product))) (parents decl)
  mapM_ (\(MethodDecl _ t) -> check t) (methods decl)

-- A class constraint licenses an action only for the parameter to
-- which it applies. Follow that parameter through direct superclasses.
parameterKind :: ClassDecl -> Binder -> Kind
parameterKind owner (Binder x (Arrow _ Type Type)) = Arrow actions Type Type
  where
    actions = V.tabulate (\p -> supplies p owner x)
    supplies p d y = classId d == base p || or
      [ supplies p parent z
      | Super [] cls args <- parents d
      , let parent = declaration cls
      , (Binder z _, App (Var arg) []) <- zip (parameters parent) args, y == arg ]
    base V.Positive = C.Functor
    base V.Negative = C.Contravariant
parameterKind _ (Binder _ kind) = kind

renderSuper :: Super -> Text
renderSuper (Super bs cls args) = prefix <> Text.unwords (short cls : map argument args)
  where
    prefix | null bs = ""
           | otherwise = "forall " <> Text.unwords [nameText n | Binder n _ <- bs] <> ". "
    argument t@(App _ []) = renderTerm t
    argument t = "(" <> renderTerm t <> ")"

superclassEdges :: [C.Relationship]
superclassEdges =
  [C.Superclass cls (classId d) (renderSuper s) | d <- declarations, s@(Super _ cls _) <- parents d]

-- Examples select introductory methods and can include default bodies.
-- The class header and every edge come from the same ordered context.
classEntry :: C.ClassId -> C.Documentation -> (C.ConceptId,C.Concept)
classEntry key doc = (C.Class key,C.Typeclass (classPackage d) (classModule d)
                       doc { C.definition = header <> body })
  where
    d = declaration key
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
                           , MethodDecl name t <- methods d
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
