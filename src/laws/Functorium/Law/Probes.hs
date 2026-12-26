-- The audit runs once. Avoid specialising the generated probe at every carrier dictionary.
{-# OPTIONS_GHC -O0 #-}
{-# LANGUAGE AllowAmbiguousTypes, KindSignatures, FlexibleContexts, NoMonoLocalBinds, RankNTypes #-}
{-# LANGUAGE ScopedTypeVariables, TemplateHaskell, TypeApplications, OverloadedStrings #-}
module Functorium.Law.Probes (runSearch) where

import Functorium.Law.Search (compileSearch)

$(compileSearch)
