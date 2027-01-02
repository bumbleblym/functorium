-- Class pages are assembled once per export. Avoid specialising their text builders.
{-# OPTIONS_GHC -O0 -fno-ignore-interface-pragmas #-}
{-# LANGUAGE OverloadedStrings #-}

module Functorium.ClassEntry (classEntry, module Functorium.Law.Author,
   superclassEdges, Note (..), note, var, Layout (..), classEntryWith, attachDescriptions) where

import Data.Char (isAlpha)
import Data.List (sortOn, nub)
import qualified Language.Haskell.TH as TH
import Functorium.Reification (term)
import qualified Data.Map.Strict as Map
import Data.Text (Text)
import qualified Data.Text as Text
import Functorium.Constructors (reifiedConstructor)
import Functorium.Contexts (notCompared)
import Functorium.Declarations
import Functorium.Law.Author
import Functorium.Laws (classLaws)
import qualified Functorium.Model as C
import Functorium.Ty

short :: C.ClassId -> Text
short = Text.pack . TH.nameBase . classNameGHC . declaration

renderSuper :: Super -> Text
renderSuper s@(Super bs cls args) = prefix <> renderContext (map (renderConstraint . publicPredicate) (Functorium.Declarations.premises s)) <> Text.unwords (short cls : map argument args)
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
data Note = Note [Ty] Text deriving (Eq,Show)

var :: Char -> TH.Type
var = TH.VarT . TH.mkName . pure

note :: [TH.Type] -> Text -> Note
note = Note . either error id . term

-- Use the same renaming across all arguments, including a repeated
-- parameter. Constructor identity survives collisions in display text.
canonical :: InstanceDecl -> [Ty]
canonical decl = map rename (instanceArguments decl)
  where
    scope = headVariables decl
    rename (App (Var n) ts) = App (Var (scope Map.! n)) (map rename ts)
    rename (App h ts) = App h (map rename ts)
    rename _ = error "Binder in instance argument"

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
    index = Map.fromListWith (++) [(canonical i,[i]) | (i,_) <- public]
    target (rank,Note args desc) = case Map.findWithDefault [] (canonical (InstanceDecl [] (classId d) args)) index of
      [i] -> Right (i,(rank,desc))
      [] -> Left ("no instance for " <> key)
      _ -> Left ("ambiguous instance for " <> key)
      where key = Text.unwords (classLabel (classId d) : map renderTy args)

-- Examples select introductory methods and can include default bodies.
-- The class header and every edge come from the same ordered context.
classEntry :: C.ClassId -> [Note] -> ([C.Law] -> C.Documentation) -> (C.ConceptId,C.Concept)
classEntry = classEntryWith [] []

data Layout = WrapContext | AlignMethods | WrapMethods | TightCommas | LocalFamilies deriving Eq

classEntryWith :: [Layout] -> [(TH.Name,TH.Exp)] -> C.ClassId -> [Note]
               -> ([C.Law] -> C.Documentation) -> (C.ConceptId,C.Concept)
classEntryWith options defaults key notes make =
  (C.Class key,C.Typeclass (classPackage d) (classModule d) (short key) (classLabel key)
    [nameText n | Binder n _ <- inferredKinds d]
    doc { C.definition = header <> body, C.instances = rows })
  where
    doc = make (classLaws key)
    d = declaration key
    rows = either (error . Text.unpack) id (attachDescriptions d notes)
    header = "class " <> context <> Text.unwords (short key : args) <> deps
    args = [nameText n | Binder n _ <- parameters d]
    context = case parents d of
      [] -> ""
      [s@(Super [] _ _)] | null (Functorium.Declarations.premises s) -> renderSuper s <> " => "
      ss -> "(" <> Text.intercalate ", " (map renderSuper ss) <> ") =>" <> separator
    separator | WrapContext `elem` options = "\n      "
              | otherwise = " "
    deps = case dependencies d of
      [] -> ""
      fds -> " | " <> Text.intercalate ", " [a <> " -> " <> b | (a,b) <- fds]
    -- The declaration supplies the families and method names. Only
    -- defaults are authored, with GHC identities on both sides.
    families = ["  type " <> Text.unwords (occurrence n : [nameText x | Binder x _ <- bs])
               | Associated n bs _ <- associatedTypes d]
    occurrence = Text.pack . TH.nameBase
    selected = [(n,label,t) | op <- C.operations doc
                            , m@(MethodDecl n t) <- methods d
                            , let name = methodLabel m
                            , let label = prefix name, op == name || op == label]
    prefix name | Text.any isAlpha name = name
                | otherwise = "(" <> name <> ")"
    rhs (TH.VarE n) = prefix (occurrence n)
    rhs other = error ("Unsupported default " ++ TH.pprint other)
    linesOf (n,label,t) = ("  " <> pad label <> " :: " <> pretty t) :
                         ["  " <> label <> " = " <> rhs e | Just e <- [lookup n defaults]]
    pad label | AlignMethods `elem` options = Text.justifyLeft width ' ' label
              | otherwise = label
    width = maximum [Text.length label | (_,label,_) <- selected]
    pretty (Quant Universal _ cs t) = prettyBody (Quant Universal [] cs t)
    pretty t = prettyBody t
    prettyBody = wrap . commas . renderTy . localise
    -- Select only this declaration's associated families by GHC identity.
    locals = [(c,occurrence n) | LocalFamilies `elem` options, Associated n _ _ <- associatedTypes d,
                                 Just c <- [reifiedConstructor n]]
    localise (App (Con c) ts) | Just label <- lookup c locals =
      App (Con c { constructorName = label }) (map localise ts)
    localise (App h ts) = App h (map localise ts)
    localise (Quant q bs cs t) = Quant q bs (map (fmap localise) cs) (localise t)
    localise (Fix q n t) = Fix q n (localise t)
    wrap | WrapMethods `elem` options =
             Text.replace " => " " =>\n    "
         | otherwise = id
    commas | TightCommas `elem` options =
               Text.replace ", " ","
           | otherwise = id
    names = map fst defaults
    body | names /= nub names || any (`notElem` [n | (n,_,_) <- selected]) names =
              error "Unknown or duplicate method default"
         | otherwise = case families ++ concatMap linesOf selected of
      [] -> ""
      ls -> " where\n" <> Text.intercalate "\n" ls
