-- | Inline Haddock, folded to the words and symbols the reader sees.
-- This renderer has no knowledge of terms, fixities or the book.
module Functorium.Law.Haddock (renderHaddock) where

import Data.Foldable (toList)
import Data.List (intercalate)
import Data.Maybe (fromMaybe)
import Data.Text (Text)
import qualified Data.Text as T
import Documentation.Haddock.Parser (overIdentifier, parseString)
import Documentation.Haddock.Types

renderHaddock :: Text -> Text
renderHaddock = T.pack . plain . overIdentifier (const Just) . parseString . T.unpack

plain :: DocH String String -> String
plain doc = case doc of
  DocEmpty -> ""
  DocAppend a b -> plain a ++ plain b
  DocString t -> t
  DocParagraph d -> plain d
  DocIdentifier t -> t
  DocIdentifierUnchecked t -> t
  DocModule (ModLink name label) -> maybe name plain label
  DocWarning d -> plain d
  DocEmphasis d -> plain d
  DocMonospaced d -> plain d
  DocBold d -> plain d
  DocUnorderedList ds -> rows ds
  DocOrderedList ds -> rows (map snd ds)
  DocDefList ds -> rows (concatMap (\(a,b) -> [a,b]) ds)
  DocCodeBlock d -> plain d
  DocHyperlink (Hyperlink url label) -> maybe url plain label
  DocPic (Picture uri name) -> fromMaybe uri name
  DocMathInline t -> t
  DocMathDisplay t -> t
  DocAName _ -> ""
  DocProperty t -> t
  DocExamples xs -> unlines [t | Example q rs <- xs, t <- q:rs]
  DocHeader (Header _ d) -> plain d
  DocTable t -> rows (toList t)
  where rows = intercalate "\n" . map plain
