{-# LANGUAGE DeriveDataTypeable #-}
module Functorium.Name (Name, mkName, singletonName, nameText) where

import Data.Data (Data)
import Data.Text (Text)
import qualified Data.Text as T

-- | A nonempty name. Its spelling does not determine its arity.
newtype Name = Name Text deriving (Data, Eq, Ord, Show)

mkName :: Text -> Maybe Name
mkName t
  | T.null t = Nothing
  | otherwise = Just (Name t)

singletonName :: Char -> Name
singletonName = Name . T.singleton

nameText :: Name -> Text
nameText (Name t) = t
