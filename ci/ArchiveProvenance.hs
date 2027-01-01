{-# LANGUAGE OverloadedStrings #-}

module Main (main) where

import Control.Exception (bracket)
import Control.Monad (forM_, unless, void, when)
import Data.Aeson (FromJSON(..), Value(Object), toJSON, eitherDecodeFileStrict', encode, object, withObject, (.:), (.=))
import Data.Aeson.Types (Pair)
import qualified Data.ByteString as Bytes
import qualified Data.ByteString.Char8 as Char8
import qualified Data.ByteString.Lazy as Lazy
import Data.List (dropWhileEnd, intercalate, isInfixOf, isPrefixOf, isSuffixOf, stripPrefix)
import qualified Data.Map.Strict as Map
import qualified Data.Set as Set
import System.Directory
  ( canonicalizePath, copyFileWithMetadata, createDirectory, createDirectoryIfMissing
  , doesDirectoryExist, getTemporaryDirectory, listDirectory, removePathForcibly
  )
import System.Environment (getArgs, setEnv, unsetEnv)
import System.Exit (ExitCode(..), die)
import System.FilePath ((</>), takeDirectory, takeFileName)
import System.IO (IOMode(WriteMode), hSetBinaryMode, hSetBuffering, BufferMode(LineBuffering), stdout, withFile)
import System.IO.Error (ioeGetErrorString, ioeGetFileName, tryIOError)
import System.Posix.Temp (mkdtemp)
import System.Process
  ( CreateProcess(..), StdStream(CreatePipe, UseHandle), callProcess, proc, readProcess
  , waitForProcess, withCreateProcess
  )
import Text.Read (readMaybe)
import Verification.Archive.Inventory (validPath)
import Verification.Cabal.Origin (Expected(..), Receipt(receiptPath), verifyBinary, verifyFile, verifyOrigin, verifyReceipt)
import Verification.Cabal.Plan
  ( Origin(..), Plan, SHA256, Unit, compilerAbi, compilerId, decodePlan
  , depends, exeDepends, origin, packageVersion, parseSHA256, readPlan, select
  , sha256, unitId
  )

main :: IO ()
main = do
  hSetBuffering stdout LineBuffering
  mapM_ unsetEnv ["TAR_OPTIONS", "GZIP"]
  args <- getArgs
  result <- tryIOError $ case args of
    [_, "--help"] -> putStrLn usage
    [ci, "--self-test"] -> loadPins ci >>= selfTest
    [ci, "--inspect", project, store, cache, source] -> do
      inputs <- loadPins ci
      (libraries, cli, spec) <- inspectPlan inputs project store cache source
      verifySources (expectedSources inputs project Nothing) libraries
      Lazy.putStr (encode (object ["observed" .= Map.map observedJSON libraries, "cli" .= cli, "spec" .= spec]) <> "\n")
    ci:options -> either fail (replay ci) (parseOptions options)
    _ -> fail usage
  case result of
    Left err -> do
      let location = maybe "" (++ ": ") (ioeGetFileName err)
      die ("Cannot verify archive provenance: " ++ location ++ ioeGetErrorString err)
    Right () -> pure ()

usage :: String
usage = unlines
  [ "Usage: bash ci/check-archive-provenance.sh --repos DIR --cache DIR [--jobs N]"
  , "       bash ci/check-archive-provenance.sh --inspect PROJECT STORE CACHE DEMO_SOURCE"
  , "       bash ci/check-archive-provenance.sh --self-test"
  ]

data Options = Options FilePath FilePath Int

parseOptions :: [String] -> Either String Options
parseOptions = go Nothing Nothing Nothing
  where
    go (Just repos) (Just cache) jobs [] = Right (Options repos cache (maybe 4 id jobs))
    go Nothing cache jobs ("--repos":repos:rest) = go (Just repos) cache jobs rest
    go repos Nothing jobs ("--cache":cache:rest) = go repos (Just cache) jobs rest
    go repos cache Nothing ("--jobs":value:rest)
      | Just jobs <- readMaybe value, jobs > 0 = go repos cache (Just jobs) rest
    go _ _ _ _ = Left usage

data Digests = Digests { archiveHash :: SHA256, descriptorHash :: SHA256 }
  deriving (Eq, Show)

instance FromJSON Digests where
  parseJSON = withObject "archive digests" $ \o -> do
    let digest field = o .: field >>= maybe (fail "Expected a SHA-256 digest") pure . parseSHA256
    Digests <$> digest "sha256" <*> digest "cabal_sha256"

data LibraryPin = LibraryPin
  { version :: String, releaseRevision :: Int, released :: Digests
  , candidateCommit :: String, candidate :: Digests }

instance FromJSON LibraryPin where
  parseJSON = withObject "library pin" $ \o -> do
    release <- o .: "release"
    replacement <- o .: "candidate"
    LibraryPin <$> o .: "version" <*> release .: "revision" <*> parseJSON (Object release)
      <*> replacement .: "commit" <*> parseJSON (Object replacement)

data Inputs = Inputs { indexState :: String, pins :: Map.Map String LibraryPin }

instance FromJSON Inputs where
  parseJSON = withObject "archive inputs" $ \o -> Inputs <$> o .: "index_state" <*> o .: "libraries"

loadPins :: FilePath -> IO Inputs
loadPins ci = do
  inputs <- either fail pure =<< eitherDecodeFileStrict' (ci </> "archive-inputs.json")
  require "Expected Ollama API and Client archive pins" (Map.keys (pins inputs) == ["ollama-api", "ollama-client"])
  require "Expected revision-zero release descriptor pins" (all ((== 0) . releaseRevision) (pins inputs))
  pure inputs

archiveName :: String -> LibraryPin -> FilePath
archiveName name pin = name ++ "-" ++ version pin ++ ".tar.gz"

data Source = Indexed String | Archive FilePath deriving (Eq, Show)

signedUri :: String
signedUri = "https://hackage.haskell.org/"

sourceJSON :: Source -> Value
sourceJSON (Indexed uri) = object ["type" .= ("repo-tar" :: String), "repo" .= object
  ["type" .= ("secure-repo" :: String), "uri" .= uri]]
sourceJSON (Archive path) = object ["type" .= ("local-tar" :: String), "path" .= path]

data SourceRecord = SourceRecord
  { selectedVersion :: String, selectedSource :: Source, selectedDigests :: Digests }
  deriving (Eq, Show)

sourceFields :: SourceRecord -> [Pair]
sourceFields record =
  [ "version" .= selectedVersion record, "source" .= sourceJSON (selectedSource record)
  , "sha256" .= show (archiveHash (selectedDigests record))
  , "cabal_sha256" .= show (descriptorHash (selectedDigests record))
  ]

data Claim = Claim SourceRecord (Either Int String)

claimJSON :: Claim -> Value
claimJSON (Claim record pin) = object (either (\rev -> "revision" .= rev) (\rev -> "commit" .= rev) pin : sourceFields record)

expectedSources :: Inputs -> FilePath -> Maybe String -> Map.Map String Claim
expectedSources inputs work replacement = Map.mapWithKey expected (pins inputs)
  where
    expected name pin
      | Just name == replacement =
          Claim (SourceRecord (version pin) (Archive (work </> "archives" </> archiveName name pin)) (candidate pin))
            (Right (candidateCommit pin))
      | otherwise =
          Claim (SourceRecord (version pin) (Indexed signedUri) (released pin)) (Left (releaseRevision pin))

data Observed = Observed
  { observedUnit :: Unit, observedRecord :: SourceRecord, observedArchive :: FilePath
  , observedReceipt :: FilePath }

observedJSON :: Observed -> Value
observedJSON seen = object
  (["unit" .= unitId (observedUnit seen), "archive" .= observedArchive seen,
    "receipt" .= observedReceipt seen] ++ sourceFields (observedRecord seen))

type Mismatches = Map.Map String (Map.Map String Value)

compareSources :: Map.Map String Claim -> Map.Map String SourceRecord -> Mismatches
compareSources expected observed = Map.mapMaybeWithKey different expected
  where
    different name (Claim want _) =
      let got = observed Map.! name
          fields = Map.fromList
            [ (label, object ["expected" .= a, "observed" .= b])
            | (label, a, b) <-
                [ ("version", toJSON (selectedVersion want), toJSON (selectedVersion got))
                , ("source", sourceJSON (selectedSource want), sourceJSON (selectedSource got))
                , ("sha256", toJSON (show (archiveHash (selectedDigests want))), toJSON (show (archiveHash (selectedDigests got))))
                , ("cabal_sha256", toJSON (show (descriptorHash (selectedDigests want))), toJSON (show (descriptorHash (selectedDigests got))))
                ], a /= b
            ]
      in if Map.null fields then Nothing else Just fields

verifySources :: Map.Map String Claim -> Map.Map String Observed -> IO ()
verifySources expected observed = forM_ (Map.toList expected) $ \(name, Claim record _) -> do
  let seen = observed Map.! name
      digest = archiveHash (selectedDigests record)
      descriptor = descriptorHash (selectedDigests record)
      wanted = case selectedSource record of
        Indexed uri -> FromHackage uri digest descriptor
        Archive path -> FromArchive path digest
  void (verifyOrigin (observedUnit seen) (selectedVersion record) wanted)
  void (verifyFile (observedArchive seen) digest)
  require (name ++ ": archive descriptor digest mismatch")
    (descriptorHash (selectedDigests (observedRecord seen)) == descriptor)

inspectPlan :: Inputs -> FilePath -> FilePath -> FilePath -> FilePath
            -> IO (Map.Map String Observed, FilePath, FilePath)
inspectPlan inputs project store cache demoSource = do
  plan <- readPlan (project </> "dist-newstyle/cache/plan.json")
  require "Unexpected plan compiler" (compilerId plan == "ghc-9.10.3")
  let target name component = either fail pure (select plan name component)
  (cli, exe) <- target "ollama-demo" "exe:ollama-demo"
  (spec, tests) <- target "ollama-demo" "test:spec"
  (workflows, flow) <- target "ollama-demo" "lib:demo-workflows"
  (api, _) <- target "ollama-api" "lib"
  (client, public) <- target "ollama-client" "lib"
  forM_ [(exe,[workflows,client]), (tests,[workflows,api,client]), (flow,[api,client]), (public,[api])] $
    \(caller, dependencies) -> forM_ dependencies $ \dependency ->
      require ("Missing selected dependency " ++ unitId dependency) (Set.member (unitId dependency) (depends caller))
  require "spec plan lacks the selected CLI build tool" (Set.member (unitId cli) (exeDepends tests))
  forM_ [cli, spec, workflows] $ \u -> void (verifyOrigin u (packageVersion cli) (FromCheckout demoSource))
  libraries <- Map.fromList <$> mapM (observe inputs plan cache store) [("ollama-api", api), ("ollama-client", client)]
  let bin = verifyBinary (project </> "dist-newstyle")
  (,,) libraries <$> bin exe <*> bin tests

observe :: Inputs -> Plan -> FilePath -> FilePath -> (String, Unit) -> IO (String, Observed)
observe inputs plan cache store (name, unit) = do
  let pin = pins inputs Map.! name
  require (name ++ ": unexpected version") (packageVersion unit == version pin)
  (source, archive, digest, indexedDescriptor) <- case origin unit of
    Hackage uri tarHash cabalHash ->
      pure (Indexed uri, cache </> "hackage.haskell.org" </> name </> version pin </> archiveName name pin,
            tarHash, Just cabalHash)
    LocalTar path tarHash -> do
      canonical <- canonicalizePath path
      pure (Archive canonical, canonical, tarHash, Nothing)
    _ -> fail (name ++ ": unsupported plan source")
  void (verifyFile archive digest)
  bundled <- bundledDescriptor name pin archive
  forM_ indexedDescriptor $ \hackage ->
    require (name ++ ": selected Hackage descriptor differs from the bundled revision") (bundled == hackage)
  receipt <- verifyReceipt (store </> compilerId plan ++ "-" ++ compilerAbi plan) plan (unitId unit)
  pure (name, Observed unit (SourceRecord (packageVersion unit) source (Digests digest bundled)) archive (receiptPath receipt))

bundledDescriptor :: String -> LibraryPin -> FilePath -> IO SHA256
bundledDescriptor name pin archive = do
  let member = name ++ "-" ++ version pin </> name ++ ".cabal"
  let command = (proc "tar" ["--extract", "--to-stdout", "--file", archive, "--", member]) {std_out = CreatePipe}
  withCreateProcess command $ \_ output _ child -> case output of
    Just handle -> do
      hSetBinaryMode handle True
      bytes <- Bytes.hGetContents handle
      status <- waitForProcess child
      require ("Could not read " ++ member ++ " from " ++ archive) (status == ExitSuccess)
      pure (sha256 bytes)
    _ -> fail "Expected a tar descriptor output pipe"

unpack :: FilePath -> FilePath -> IO ()
unpack archive output = do
  let listing = ["--quoting-style=escape", "--file", archive, "--list"]
  names <- lines <$> readProcess "tar" listing ""
  types <- lines <$> readProcess "tar" ("--verbose" : listing) ""
  require ("Unsafe archive " ++ archive)
    (not (null names) && length names == length types
      && Set.size (Set.fromList (map nameOnly names)) == length names
      && all (validPath . nameOnly) names
      && and (zipWith portable names types))
  callProcess "tar" ["--extract", "--file", archive, "--directory", output, "--no-same-owner", "--no-same-permissions"]
  where
    nameOnly path = maybe path id (stripSuffix "/" path)
    portable path entry = case take 1 entry of
      "d" -> "/" `isSuffixOf` path
      "-" -> not ("/" `isSuffixOf` path)
      _ -> False

replay :: FilePath -> Options -> IO ()
replay ci (Options repoDir cacheDir jobs) = do
  inputs <- loadPins ci
  repos <- absoluteDirectory repoDir
  cache <- absoluteDirectory cacheDir
  tmp <- getTemporaryDirectory >>= canonicalizePath
  work <- mkdtemp (tmp </> "ollama-demo-archives.")
  putStrLn ("Archive provenance evidence at " ++ work)
  mapM_ unsetEnv ["GHC_PACKAGE_PATH", "CABAL_CONFIG", "OLLAMA_API_KEY"]
  setEnv "GHC_ENVIRONMENT" "-"
  setEnv "CABAL_DIR" (work </> "cabal")
  forM_ [("ghc", "9.10.3"), ("cabal", "3.16.1.0")] $ \(command, wanted) -> do
    actual <- dropWhileEnd (== '\n') <$> readProcess command ["--numeric-version"] ""
    require ("Expected " ++ command ++ " " ++ wanted) (actual == wanted)
  let config = work </> "cabal.config"
      cabal = ["--config-file=" ++ config]
      archives = work </> "archives"
      sdist source = runLogged source (work </> "sdist.log") "cabal"
        (cabal ++ ["sdist", "--ignore-project", "--builddir=" ++ work </> "sdist-dist", "--output-directory=" ++ archives])
  writeFile config (unlines
    ["repository hackage.haskell.org", "  url: " ++ signedUri, "  secure: True",
     "remote-repo-cache: " ++ cache, "store-dir: " ++ work </> "store"])
  createDirectory archives
  forM_ (Map.toList (pins inputs)) $ \(name, pin) -> do
    let source = work </> "exports" </> name
        export = source ++ ".tar"
        commit = candidateCommit pin
        archive = archives </> archiveName name pin
    createDirectoryIfMissing True source
    callProcess "git" ["--no-replace-objects", "-C", repos </> name, "archive",
                       "--format=tar", "--output=" ++ export, commit]
    unpack export source
    sdist source
    void (verifyFile archive (archiveHash (candidate pin)))
    bundledDescriptor name pin archive >>= require (name ++ ": candidate descriptor digest mismatch")
      . (== descriptorHash (candidate pin))
  sdist (takeDirectory ci)
  files <- filter (\name -> "ollama-demo-" `isPrefixOf` name && ".tar.gz" `isSuffixOf` name) <$> listDirectory archives
  demo <- case files of
    [file] -> pure (archives </> file)
    _ -> fail "Expected one Demo source distribution"
  let check = runCase ci inputs work cabal cache demo jobs
      api = "ollama-api"
      client = "ollama-client"
  baseline <- check "released" Nothing False
  withApi <- check "candidate-ollama-api" (Just api) False
  withClient <- check "candidate-ollama-client" (Just client) False
  require "API substitution must rebuild both API and Client"
    (all (\name -> withApi Map.! name /= baseline Map.! name) [api, client])
  require "Client substitution must change only the Client unit"
    (withClient Map.! client /= baseline Map.! client && withClient Map.! api == baseline Map.! api)
  stale <- check "stale" Nothing True
  require "Stale control must select the baseline units" (stale == baseline)
  forM_ [(api, withApi), (client, withClient)] $ \(name, units) -> do
    restored <- check ("restored-" ++ name) (Just name) False
    require (name ++ ": restored build did not recover candidate units") (restored == units)
  putStrLn "Release, separate candidates, stale controls and restorations passed."

absoluteDirectory :: FilePath -> IO FilePath
absoluteDirectory path = do
  absolute <- canonicalizePath path
  doesDirectoryExist absolute >>= require ("Expected a directory: " ++ path)
  pure absolute

runLogged :: FilePath -> FilePath -> String -> [String] -> IO ()
runLogged dir logFile command args = do
  status <- withFile logFile WriteMode $ \logHandle ->
    withCreateProcess (proc command args) {cwd = Just dir, std_out = UseHandle logHandle, std_err = UseHandle logHandle}
      (\_ _ _ child -> waitForProcess child)
  unless (status == ExitSuccess) $ do
    logText <- readFile logFile
    putStrLn (drop (length logText - 6000) logText)
    fail (command ++ " failed with " ++ show status ++ "; see " ++ logFile)

runCase :: FilePath -> Inputs -> FilePath -> [String] -> FilePath -> FilePath -> Int
        -> String -> Maybe String -> Bool -> IO (Map.Map String String)
runCase ci inputs work cabal cache demo jobs label replacement stale = do
  demoName <- maybe (fail "Expected a Demo source archive") pure (stripSuffix ".tar.gz" (takeFileName demo))
  let project = work </> label
      source = project </> demoName
      expected = expectedSources inputs work replacement
      candidates = [show path | Claim record _ <- Map.elems expected, Archive path <- [selectedSource record]]
      constraints = intercalate ", " [name ++ " == " ++ version pin | (name, pin) <- Map.toList (pins inputs)]
      staged = project </> "bin/ollama-demo"
  createDirectory project
  unpack demo project
  writeFile (project </> "cabal.project") (unlines
    [ "packages: " ++ unwords ((demoName ++ "/") : candidates)
    , "index-state: " ++ indexState inputs, "active-repositories: hackage.haskell.org:override"
    , "constraints: " ++ constraints, "optimization: False", "write-ghc-environment-files: never"
    ])
  putStrLn ("Building " ++ label)
  runLogged project (project </> "build.log") "cabal"
    (cabal ++ ["build", "-j" ++ show jobs, "--enable-tests", "exe:ollama-demo", "test:spec"])
  (observed, cli, spec) <- inspectPlan inputs project (work </> "store") cache source
  createDirectory (takeDirectory staged)
  copyFileWithMetadata cli staged
  runLogged project (project </> "consumer.log") "bash" [ci </> "check-consumer.sh", "--installed", spec, staged]
  demoHash <- sha256 <$> Bytes.readFile demo
  cliHash <- sha256 <$> Bytes.readFile staged
  let evidence path claims diff = Lazy.writeFile (project </> path) (encode (object
        [ "index_state" .= indexState inputs, "demo_archive_sha256" .= show demoHash, "installed_cli_sha256" .= show cliHash
        , "expected" .= Map.map claimJSON claims, "observed" .= Map.map observedJSON observed, "mismatches" .= diff
        , "offline_cli_checks" .= ("passed" :: String) ]) <> "\n")
      compareTo claims = compareSources claims (Map.map observedRecord observed)
  evidence "evidence.json" expected (compareTo expected)
  verifySources expected observed
  putStrLn (label ++ ": offline CLI and archive provenance passed")
  when stale $ forM_ (Map.keys (pins inputs)) $ \name -> do
    let claim = expectedSources inputs work (Just name)
        rejected = compareTo claim
    reject "unexpected source type" (verifySources claim observed)
    require (label ++ ": expected only the stale " ++ name ++ " source mismatch")
      (Map.map Map.keys rejected == Map.singleton name ["cabal_sha256", "sha256", "source"])
    evidence ("rejected-" ++ name ++ ".json") claim rejected
    putStrLn (label ++ ": rejected the stale " ++ name ++ " archive after CLI checks passed")
  pure (Map.map (unitId . observedUnit) observed)

stripSuffix :: String -> String -> Maybe String
stripSuffix suffix text = reverse <$> stripPrefix (reverse suffix) (reverse text)

require :: String -> Bool -> IO ()
require message ok = unless ok (fail message)

reject :: String -> IO () -> IO ()
reject reason action = do
  result <- tryIOError action
  case result of
    Left err | reason `isInfixOf` ioeGetErrorString err -> pure ()
    Left err -> fail ("Expected " ++ reason ++ ", got " ++ ioeGetErrorString err)
    Right () -> fail ("Accepted a substitution for " ++ reason)

selfTest :: Inputs -> IO ()
selfTest inputs = do
  let name = "ollama-api"
      releasedClaim = expectedSources inputs "/evidence" Nothing
      candidateClaim = expectedSources inputs "/evidence" (Just name)
      records = Map.map (\(Claim record _) -> record)
      original = records releasedClaim
      replacement = records candidateClaim
      edit f = Map.adjust f name
      revise f record = record {selectedDigests = f (selectedDigests record)}
      releaseDigests = selectedDigests (original Map.! name)
      candidateDigests = selectedDigests (replacement Map.! name)
      compareFields label expected observed fields = do
        let actual = Map.map Map.keys (compareSources expected observed)
        require (label ++ ": unexpected mismatch fields " ++ show actual)
          (actual == if null fields then Map.empty else Map.singleton name fields)
        putStrLn ("PASS " ++ label)
  compareFields "exact release" releasedClaim original []
  compareFields "exact candidate" candidateClaim replacement []
  compareFields "same-version stale release" candidateClaim original ["cabal_sha256", "sha256", "source"]
  compareFields "changed archive digest" candidateClaim
    (edit (revise (\d -> d {archiveHash = archiveHash releaseDigests})) replacement) ["sha256"]
  compareFields "right bytes at a different path" candidateClaim
    (edit (\r -> r {selectedSource = Archive "/other/ollama-api-0.1.3.0.tar.gz"}) replacement) ["source"]
  compareFields "revised Hackage descriptor" releasedClaim
    (edit (revise (\d -> d {descriptorHash = descriptorHash candidateDigests})) original) ["cabal_sha256"]
  tmp <- getTemporaryDirectory
  bracket (mkdtemp (tmp </> "archive-receipt-")) removePathForcibly (receiptTest inputs)

receiptTest :: Inputs -> FilePath -> IO ()
receiptTest inputs root = do
  let name = "ollama-client"
      pin = pins inputs Map.! name
      digest = archiveHash (released pin)
      store = root </> "ghc-9.10.3-test"
      receipt deps = unlines
        [ "pkgid: " ++ name ++ "-" ++ version pin, "component: ComponentLib", "compilerid: ghc-9.10.3"
        , "compilerabi: test", "platform: x86_64-linux", "src: " ++ show digest, "deps: " ++ deps
        ]
      exact = receipt "base-unit, candidate-api-unit"
      ident = name ++ "-" ++ version pin ++ "-" ++ show (sha256 (Char8.pack exact))
      directory = store </> ident
      file = directory </> "cabal-hash.txt"
      dependencies = ["base-unit", "candidate-api-unit"] :: [String]
      existing key = object
        ["type" .= ("pre-existing" :: String), "id" .= key, "pkg-name" .= key,
         "pkg-version" .= ("1.0" :: String), "depends" .= ([] :: [String])]
      unit = object
        [ "type" .= ("configured" :: String), "style" .= ("global" :: String)
        , "id" .= ident, "pkg-name" .= name, "pkg-version" .= version pin, "component-name" .= ("lib" :: String)
        , "pkg-src" .= sourceJSON (Indexed signedUri), "pkg-src-sha256" .= show digest
        , "pkg-cabal-sha256" .= show (descriptorHash (released pin))
        , "depends" .= dependencies, "exe-depends" .= ([] :: [String])
        ]
      planBytes = Lazy.toStrict (encode (object
        [ "cabal-version" .= ("3.16.1.0" :: String), "compiler-id" .= ("ghc-9.10.3" :: String)
        , "compiler-abi" .= ("test" :: String), "arch" .= ("x86_64" :: String), "os" .= ("linux" :: String)
        , "install-plan" .= (unit : map existing dependencies)
        ]))
  plan <- either fail pure (decodePlan planBytes)
  createDirectoryIfMissing True directory
  writeFile file exact
  void (verifyReceipt store plan ident)
  putStrLn "PASS installed receipt matches source and dependency IDs"
  writeFile file (receipt "base-unit, released-api-unit")
  reject "receipt dependencies" (void (verifyReceipt store plan ident))
  putStrLn "PASS receipt bound to stale dependencies"
