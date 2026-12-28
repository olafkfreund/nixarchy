// A picture with a real file behind it to fall back to.
      function incomingFailed() {
        return root.incomingBackground !== "" && root.incomingBackground !== root.currentBackground
          && incomingFrame.status === Image.Error
      }

      function maybeStartReveal() {
        if (incomingFailed()) {
          Qt.callLater(function() {
            // A screen that can still show the copy reveals it for all of them.
            for (var other of backgrounds.instances) if (!other.incomingFailed()) return
            root.setBackground(root.currentBackground, true)
          })
          return
        }
