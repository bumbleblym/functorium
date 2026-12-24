-- | Only the normaliser can introduce positional names for class arguments.
module Functorium.Name (Name (..), mkName, singletonName, nameText) where

import Data.Text (Text)
import qualified Data.Text as T

-- | A nonempty name. Its spelling does not determine its arity.
data Name = Name Text | Slot Int deriving (Eq, Ord, Show)

mkName :: Text -> Maybe Name
mkName t
  | T.null t = Nothing
  | otherwise = Just (Name t)

singletonName :: Char -> Name
singletonName = Name . T.singleton

nameText :: Name -> Text
nameText (Name t) = t
nameText (Slot i) = T.pack ('#' : show i)
