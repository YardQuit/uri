
;;;; ================================================================
;;;; THEMES: colours that this system brings
;;;; ================================================================

;;; M-x load-theme lists them all; put the name of another in place of
;;; atari-st to start with that. They belong to the system, so Tuatara does not
;;; ask before it loads them, as it does for any other package.

(let ((*package-ask-before-loading* nil))
  (load-package "themes"
    :source "/usr/share/tuatara-themes"
    :config
    (load-theme 'atari-st)))
