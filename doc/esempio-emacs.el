;;; stagioni.el --- compiled by bottega from esempio-emacs.bottega  -*- lexical-binding: t; coding: utf-8 -*-

;;; Commentary:
;; Generated: do not edit. Edit esempio-emacs.bottega and compile it again with
;;   emacs --batch -l bottega -f bottega-batch-compile esempio-emacs.bottega stagioni
;; Every definition was checked by bottega's kernel before being compiled; types are erased.
;;
;; Theorems proved in the module, left out of the code:
;;   un-anno : (Π ((s Stagione)) (≡ (dopo (dopo (dopo (dopo s)))) s))

;;; Code:

(defun stagioni-dopo (a_1)
  (cond
    ((and (consp a_1) (eq (car a_1) 'primavera)) (list 'estate))
    ((and (consp a_1) (eq (car a_1) 'estate)) (list 'autunno))
    ((and (consp a_1) (eq (car a_1) 'autunno)) (list 'inverno))
    ((and (consp a_1) (eq (car a_1) 'inverno)) (list 'primavera))
    (t (error "bottega: dopo has no case for these arguments"))))

(defun stagioni-nome (a_2)
  (cond
    ((and (consp a_2) (eq (car a_2) 'primavera)) "primavera")
    ((and (consp a_2) (eq (car a_2) 'estate)) "estate")
    ((and (consp a_2) (eq (car a_2) 'autunno)) "autunno")
    ((and (consp a_2) (eq (car a_2) 'inverno)) "inverno")
    (t (error "bottega: nome has no case for these arguments"))))

(defun stagioni-Stagione.name (a_3)
  (cond
    ((and (consp a_3) (eq (car a_3) 'primavera)) "primavera")
    ((and (consp a_3) (eq (car a_3) 'estate)) "estate")
    ((and (consp a_3) (eq (car a_3) 'autunno)) "autunno")
    ((and (consp a_3) (eq (car a_3) 'inverno)) "inverno")
    (t (error "bottega: Stagione.name has no case for these arguments"))))

(provide 'stagioni)
;;; stagioni.el ends here
