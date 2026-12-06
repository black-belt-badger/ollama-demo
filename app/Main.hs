module Main (main) where

import Brick
import Demo.Exchange
import qualified Graphics.Vty as V
import Ollama.Client ()

main :: IO ()
main = do
  _ <- defaultMain app Question
  pure ()

app :: App Stage () ()
app = App
  { appDraw = \stage -> [padAll 1 $ vBox $ map str $
      ["Ollama demo | Scripted ticker lookup", ""] ++ transcript stage ++
      ["", "Enter: next step    r: restart    q: quit"]]
  , appChooseCursor = neverShowCursor
  , appHandleEvent = handle
  , appStartEvent = pure ()
  , appAttrMap = const (attrMap V.defAttr [])
  }

handle :: BrickEvent () () -> EventM () Stage ()
handle (VtyEvent (V.EvKey V.KEnter [])) = modify advance
handle (VtyEvent (V.EvKey (V.KChar 'r') [])) = put Question
handle (VtyEvent (V.EvKey (V.KChar 'q') [])) = halt
handle _ = pure ()
