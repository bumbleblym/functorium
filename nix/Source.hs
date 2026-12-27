-- This small tool depends only on the compiler's boot libraries.
import qualified Data.ByteString as BS
import Data.List (nub)
import Distribution.PackageDescription
import Distribution.PackageDescription.Configuration (flattenPackageDescription)
import Distribution.PackageDescription.Parsec (parseGenericPackageDescriptionMaybe)
import Distribution.Utils.Path (getSymbolicPath)
import GHC.Data.FastString (fsLit)
import GHC.Data.StringBuffer (stringToStringBuffer)
import GHC.Hs.DocString (renderHsDocString)
import GHC.Parser.Lexer
import GHC.Types.SrcLoc
import GHC.Utils.Error (emptyDiagOpts)
import System.Environment (getArgs)

main :: IO ()
main = getArgs >>= \args -> case args of
  ["directories"] -> do
    Just pkg <- parseGenericPackageDescriptionMaybe <$> BS.getContents
    let desc = flattenPackageDescription pkg
        dirs = [getSymbolicPath d | lib <- allLibraries desc, d <- hsSourceDirs (libBuildInfo lib)]
    mapM_ putStrLn (if null dirs then ["."] else nub dirs)
  ["comments"] -> do
    raw <- getContents
    -- CPP directives are not Haskell tokens. Preserve physical line numbers.
    let source = unlines [if take 1 t == "#" then "" else t | t <- lines raw]
    let opts = mkParserOpts mempty emptyDiagOpts [] False True True False
        origin = mkRealSrcLoc (fsLit "input") 1 1
    case lexTokenStream opts (stringToStringBuffer source) origin of
      PFailed _ -> fail "GHC could not lex source"
      POk _ ts -> mapM_ putStrLn
        [show (srcSpanStartLine l) ++ "\t" ++ renderHsDocString body ++ "\0"
        | L (RealSrcSpan l _) (ITdocComment body _) <- ts]
  _ -> fail "Expected directories or comments"
