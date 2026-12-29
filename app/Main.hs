{-# LANGUAGE CPP #-}
{-# LANGUAGE OverloadedStrings #-}

-- | Run integration checks against an Ollama server with the installed
-- @ollama-demo@ command. Start with @ollama-demo list@ to see the workflows
-- and @ollama-demo run --help@ for targets, model inputs and opt-ins.
module Main (main) where

import Control.Exception (AsyncException(UserInterrupt), catch, throwIO, try)
import Control.Monad (unless, when)
import Control.Monad.Except (runExceptT)
import Data.Char (isControl, isSpace)
import Data.Maybe (catMaybes, isJust)
import Data.Text (Text)
import qualified Data.Text as Text
import Data.Text.Encoding (encodeUtf8)
import qualified Data.Text.IO as Text
import Demo.Runner
import Demo.Workflows (workflows)
import qualified Ollama.Native.Client as Client
import Options.Applicative
import System.Environment (lookupEnv)
import System.Exit (ExitCode(..), exitFailure, exitWith)
import System.IO (BufferMode(NoBuffering), hSetBuffering, stderr, stdout)
import Text.Read (readMaybe)
#ifndef mingw32_HOST_OS
import Control.Concurrent (forkIO, myThreadId, threadDelay, throwTo)
import Control.Exception (bracket)
import Data.IORef (atomicModifyIORef', newIORef)
import Data.Word (Word64)
import GHC.Clock (getMonotonicTimeNSec)
import System.Posix.Process (exitImmediately)
import System.Posix.Signals (Handler(Catch), installHandler, keyboardSignal)
#endif

data Command = List (Maybe Target) | Run Selection Connection Settings

data Connection = Connection
  { endpoint :: Maybe Text
  , overallSeconds :: Int
  , headersSeconds :: Int
  , idleSeconds :: Int
  }

-- | Parse a command, then list workflows or run the selected checks.
main :: IO ()
main = do
  -- Never leave a timed-out cleanup line buffered for the runtime to
  -- flush again (without a deadline) on exit.
  hSetBuffering stdout NoBuffering
  commandLine <- execParser options `catch` interrupt
  withLifecycleInterrupts commandLine (execute commandLine `catch` interrupt)
  where
    interrupt UserInterrupt = do
      _ <- cleanupLine stderr "Interrupted by Ctrl-C"
      exitWith (ExitFailure 130)
    interrupt other = throwIO other

execute :: Command -> IO ()
execute (List selected) = mapM_ (Text.putStrLn . describeWorkflow) (workflowsFor selected workflows)
execute (Run selection connection settings) = do
  when (target settings == Cloud && isJust (endpoint connection)) $
    die "FAIL --endpoint applies to the local target; cloud uses https://ollama.com"
  key <- case target settings of
    Local -> pure Nothing
    Cloud -> do
      configuredKey <- lookupEnv "OLLAMA_API_KEY"
      pure (configuredKey >>= \token -> if all isSpace token then Nothing else Just (encodeUtf8 (Text.pack token)))
  config <- either (die . ("FAIL client configuration: " <>) . shown) pure $
    makeConfig connection settings (Client.BearerSource (pure key))
  let configured = settings { hasCloudKey = isJust key }
  result <- try $ Client.withClient config $ \client ->
    runSelection report workflows configured selection $ \workflow -> do
      outcome <- runExceptT (workflowCheck workflow configured client)
      pure (either Fail Pass outcome)
  case result of
    Left Client.ClientSetupFailed -> die "FAIL Client setup"
    Right outcomes -> do
      let counts = "Summary: " <> shown (length [() | Pass _ <- outcomes]) <> " passed, "
            <> shown (length [() | Fail _ <- outcomes]) <> " failed, "
            <> shown (length [() | Skip _ <- outcomes]) <> " skipped"
      Text.putStrLn counts
      unless (outcomeSucceeded outcomes) exitFailure

-- The default POSIX handler can terminate the process on a second Ctrl-C.
-- Keep the handler through Client shutdown and the final diagnostic.
withLifecycleInterrupts :: Command -> IO a -> IO a
#ifdef mingw32_HOST_OS
withLifecycleInterrupts _ runCheck = runCheck
#else
withLifecycleInterrupts (Run selection _ settings) runCheck
  | target settings == Local
  , (selected "scratch-models" Mutation || selected "residency" Residency) = do
      caller <- myThreadId
      sent <- newIORef False
      let notify = do
            started <- getMonotonicTimeNSec
            first <- atomicModifyIORef' sent (\old -> (True, not old))
            when first $ do
              -- throwTo can block while the caller waits uninterruptibly
              -- for a mutation. Arm the process deadline before delivery.
              armShutdownTimer started
              throwTo caller UserInterrupt
          install handler = installHandler keyboardSignal handler Nothing
      bracket (install (Catch notify)) install (const runCheck)
  where
    selected name permission = selection `elem` [All, Named name] && permission `elem` permissions settings
withLifecycleInterrupts _ runCheck = runCheck

-- The timer belongs to the CLI process. A normal exit ends both threads.
-- Keep the warning independent so a blocked handle cannot delay exit.
armShutdownTimer :: Word64 -> IO ()
armShutdownTimer started = do
  let deadline = started + 10 * second
      second = 1000000000
      beforeEnd millis = do
        now <- getMonotonicTimeNSec
        let targetTime = deadline - millis * 1000000
        when (now < targetTime) $
          threadDelay (fromIntegral ((targetTime - now) `div` 1000))
  -- Reserve the last 150 ms for scheduling and process teardown.
  _ <- forkIO $ beforeEnd 150 >> exitImmediately (ExitFailure 130)
  _ <- forkIO $ do
    beforeEnd 750
    _ <- cleanupLine stderr
      "Interrupted by Ctrl-C. Nearing the 10-second limit with cleanup unconfirmed. Check any printed scratch tag and running models."
    pure ()
  pure ()
#endif

die :: Text -> IO a
die problem = Text.hPutStrLn stderr problem >> exitFailure

report :: Text -> Outcome -> IO ()
report name result = Text.putStrLn (prefix <> " " <> safeName <> ": " <> reason)
  where
    safeName
      | Text.any (\c -> isControl c || c == '\x2028' || c == '\x2029') name = shown name
      | otherwise = name
    (prefix, reason) = case result of
      Pass details -> ("PASS", details)
      Fail details -> ("FAIL", details)
      Skip details -> ("SKIP", details)

makeConfig :: Connection -> Settings -> Client.BearerSource -> Either Client.ConfigError Client.ClientConfig
makeConfig connection settings bearer = do
  origin <- Client.mkServerOrigin (maybe "http://127.0.0.1:11434" id (endpoint connection))
  let policy = if ServerAccount `elem` permissions settings then Client.AllowServerAccount else Client.DenyServerAccount
  server <- Client.setServer origin Nothing policy Client.localConfig
  Client.setLimits (Client.defaultLimits
    { Client.overallTimeoutMicros = overallSeconds connection * 1000000
    , Client.headersTimeoutMicros = headersSeconds connection * 1000000
    , Client.readIdleTimeoutMicros = idleSeconds connection * 1000000
    }) (Client.setCloudBearer bearer server)

options :: ParserInfo Command
options = info (commands <**> helper) $
  fullDesc <> progDesc "Verify the pinned Ollama API and Client against a real Ollama installation"
  where
    commands = hsubparser $
      command "list" (info listOptions (progDesc "List workflows, targets, opt-ins and prerequisites"))
      <> command "run" (info (runOptions <**> helper) (progDesc
        ("Run a named workflow or all workflows. Named runs fail on incompatibility or missing opt-ins. "
          <> "Bulk runs skip excluded workflows and continue after failures. "
          <> "Exit successfully when at least one check passes and none fail. See list for prerequisites.")))

listOptions :: Parser Command
listOptions = List <$> optional (targetOption (help "Show only workflows that support this target"))

targetOption :: Mod OptionFields Target -> Parser Target
targetOption modifiers = option (eitherReader readTarget)
  (long "target" <> metavar "local|cloud" <> modifiers)
  where
    readTarget "local" = Right Local
    readTarget "cloud" = Right Cloud
    readTarget _ = Left "expected local or cloud"

runOptions :: Parser Command
runOptions = Run <$> selected <*> connectionOptions <*> settingsOptions
  where
    selected = choose <$> strArgument (metavar "WORKFLOW" <> value "all" <> showDefault)
    choose "all" = All
    choose name = Named name

connectionOptions :: Parser Connection
connectionOptions = Connection
  <$> optional (strOption (long "endpoint" <> metavar "ORIGIN" <> help "Local HTTP loopback or HTTPS origin"))
  <*> seconds "timeout" 120 "Overall timeout per API call in seconds"
  <*> seconds "headers-timeout" 60 "Response headers timeout in seconds"
  <*> seconds "idle-timeout" 60 "Response read-idle timeout in seconds"
  where
    seconds name initial summary =
      option (boundedNumber 1 (maxBound `div` 1000000))
        (long name <> metavar "SECONDS" <> value initial <> showDefault <> help summary)

settingsOptions :: Parser Settings
settingsOptions = makeSettings
  <$> targetOption (value Local <> help "Ollama target (default: local)")
  <*> flags
  <*> modelOption "model" "General Chat/Generate model"
  <*> modelOption "thinking-model" "Model that emits thinking"
  <*> modelOption "tool-model" "Tool-capable model (defaults to --model)"
  <*> modelOption "embed-model" "Local text embedding model"
  <*> modelOption "decision-model" "System One model"
  <*> modelOption "pull-model" "Registry model to install"
  <*> modelOption "push-model" "Installed model to publish in a writable registry namespace"
  <*> modelOption "runner" "Required for embed-runner, optional for native-inference and pull"
  <*> optional (strOption (long "disconnect-key" <> metavar "ENCODED-KEY" <> help "Required path segment. The server ignores its value and signs out its own session (deprecated alias)"))
  <*> strOption (long "search-query" <> metavar "QUERY" <> value "Ollama documentation" <> showDefault <> help "Web search input")
  <*> strOption (long "fetch-url" <> metavar "URL" <> value "https://example.com/" <> showDefault <> help "Public URL to fetch")
  <*> option (boundedNumber 2 20) (long "max-turns" <> metavar "N" <> value 4 <> showDefault
    <> help "Chat request limit for each normal tool loop (2 to 20)")
  where
    modelOption name summary = optional (strOption (long name <> metavar "NAME" <> help summary))
    makeSettings selected allowed model think tools embed decision pull push runner key query url turns =
      Settings selected allowed False model think (tools <|> model) embed decision pull push runner key query url turns
    flags = catMaybes <$> sequenceA
      [ optional (flag' Mutation (long "allow-mutations" <> help "Allow local pulls, scratch models and blob uploads"))
      , optional (flag' Residency (long "allow-residency" <> help "Allow local load and unload when the running inventory is empty"))
      , optional (flag' Push (long "allow-push" <> help "Allow publishing the specified model to its registry"))
      , optional (flag' CloudCost (long "allow-cloud-cost" <> help "Allow direct Cloud inference and allow web requests on either target"))
      , optional (flag' ServerAccount (long "allow-server-account" <> help "Allow use of the local server's signed-in account"))
      , optional (flag' AccountChange (long "allow-account-changes" <> help "Allow a named workflow to change that account's session"))
      ]

boundedNumber :: Int -> Int -> ReadM Int
boundedNumber lower upper = eitherReader $ \rawNumber ->
  case readMaybe rawNumber :: Maybe Integer of
    Just parsed | parsed >= toInteger lower && parsed <= toInteger upper -> Right (fromInteger parsed)
    _ -> Left ("expected a whole number between " <> show lower <> " and " <> show upper)
