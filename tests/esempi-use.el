;;; esempi-use.el --- esempi.bot, used from Emacs Lisp  -*- lexical-binding: t -*-

;;; Commentary:
;; What tests/bottega-test.el checks on the generated esempi.el, here on the expansion of
;; bottega-require: the same applications, the same answers. No file is generated.

;;; Code:

(require 'bottega)

(bottega-require "esempi" esempi)

(provide 'esempi-use)
;;; esempi-use.el ends here
