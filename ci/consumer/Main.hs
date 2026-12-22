module Main (main) where

import System.Process (callProcess)

main :: IO ()
main = callProcess "ollama-demo" ["list"]
