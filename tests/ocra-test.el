;;; ocra.el --- Ocra's contrast, measured  -*- lexical-binding: t; -*-

;; emacs --batch -L lisp -l tests/ocra.el -f ert-run-tests-batch-and-exit
;; Contrast is measured, not judged by eye (WCAG relative luminance).

(require 'ert)
(require 'cl-lib)
(require 'bottega-ocra)

(defun ocra-test--lum (h)
  (let ((ch (lambda (i)
              (let ((x (/ (string-to-number (substring h i (+ i 2)) 16) 255.0)))
                (if (<= x 0.03928) (/ x 12.92) (expt (/ (+ x 0.055) 1.055) 2.4))))))
    (+ (* 0.2126 (funcall ch 1)) (* 0.7152 (funcall ch 3)) (* 0.0722 (funcall ch 5)))))

(defun ocra-test--ratio (a b)
  (let ((a (ocra-test--lum a)) (b (ocra-test--lum b)))
    (/ (+ (max a b) 0.05) (+ (min a b) 0.05))))

(defun ocra-test--reads (text ground what)
  (should (equal (list what (>= (ocra-test--ratio text ground) 4.5)) (list what t))))

(ert-deftest ocra-texts-on-grounds ()
  (dolist (theme '(light dark))
    (dolist (text '(ink ink-muted focus cinabro terraverde syn-keyword syn-value syn-apply syn-type
                    syn-special syn-member syn-comment syn-paren))
      (dolist (ground '(surface surface-raised surface-sunken))
        (ocra-test--reads (bottega-ocra-color text theme) (bottega-ocra-color ground theme)
                          (format "%s on %s (%s)" text ground theme))))))

(ert-deftest ocra-pairs ()
  (dolist (theme '(light dark))
    (let ((c (lambda (n) (bottega-ocra-color n theme))))
      (ocra-test--reads (funcall c 'on-primary) (funcall c 'primary) "on-primary")
      (ocra-test--reads (funcall c 'ink) (funcall c 'selection) "ink on selection")
      (ocra-test--reads (funcall c 'ink) (funcall c 'search) "ink on search")
      (dolist (text '(ink ink-muted syn-apply))
        (ocra-test--reads (funcall c text) (funcall c 'surface-lead) (format "%s on surface-lead" text)))
      (ocra-test--reads (funcall c 'ink) (funcall c 'surface-lead-strong) "ink on surface-lead-strong"))))

(ert-deftest ocra-ansi ()
  ;; ANSI 1..15 on the ground: black is the ground by convention on the dark theme
  (dolist (theme '(light dark))
    (let ((i 0))
      (dolist (h (cdr (bottega-ocra-ansi-of theme)))
        (ocra-test--reads h (bottega-ocra-color 'surface theme) (format "ansi %d (%s)" (cl-incf i) theme))))))

(ert-deftest ocra-claude ()
  ;; the text keys on the ground and on the message backgrounds and diff lines
  (dolist (theme '(light dark))
    (let ((k (lambda (key) (bottega-ocra--pick (assq key bottega-ocra-claude-overrides) theme))))
      (dolist (bg '(clawd_background userMessageBackground diffAdded diffRemoved diffAddedWord
                    diffRemovedWord))
        (ocra-test--reads (funcall k 'text) (funcall k bg) (format "claude text on %s" bg))))))

(ert-deftest ocra-outputs ()
  ;; every output is written, and an unknown one is refused with the list
  (dolist (o bottega-ocra-outputs)
    (should (< 100 (length (bottega-ocra-output (car o))))))
  (should (string-match-p "osc-light" (cadr (should-error (bottega-ocra-output "emacs"))))))

;;; ocra.el ends here
