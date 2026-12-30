
;;;; ================================================================
;;;; THEMES: colours that this system brings
;;;; ================================================================

;;; The themes of the MGEM desktop in green. Tuatara's window has the light or the
;;; dark one, as the desktop is. M-x load-theme lists all themes; (load-theme 'NAME)
;;; here keeps to one of them. There are mgem-clay, mgem-mono and mgem-night as well.
;;; They belong to the system, so Tuatara does not ask before it loads them, as it
;;; does for any other package.

(let ((*package-ask-before-loading* nil))
  (load-package "themes"
    :source "/usr/share/tuatara-themes"
    :config
    (setf *light-theme* 'mgem-green-light
          *dark-theme* 'mgem-green-dark)))

;;; A terminal does not say whether the desktop is light or dark, so Tuatara starts
;;; with the dark one there. M-x toggle-light-dark-theme changes to the other.
(tuatara.display:apply-theme *dark-theme*)
