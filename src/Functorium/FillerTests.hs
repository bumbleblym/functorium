{-# LANGUAGE TemplateHaskell, DataKinds, TypeOperators, OverloadedStrings #-}
-- | Stage the dictionary applications separately from their evaluation.
module Functorium.FillerTests (evaluateTrials) where
import Functorium.SlotTrials (Trial,compileTrials)

evaluateTrials :: IO [Trial]
evaluateTrials = $(compileTrials)
