;;; logo.el --- bottega's logo  -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Alvise Vitturi
;; SPDX-License-Identifier: LGPL-3.0-or-later

;; The logo: the first two lessons of a Renaissance workshop. A sphere in chiaroscuro with its
;; cast shadow (disegno), on a tiled floor in one-point perspective (prospettiva); drawn by
;; stippling, black dots on white, denser where it is darker.
;;
;;   emacs --batch -l tools/logo.el > logo.svg
;;
;; Deterministic: the same seed, the same dots. The dots are those the Racket program drew: the
;; generator is Racket's (MRG32k3a), started where Racket's (random-seed 1568) left it.

;;; Code:

;;;; The generator

(defun logo--generator (racket-state)
  "A generator from RACKET-STATE, the vector of `pseudo-random-generator->vector'."
  (let ((v racket-state))
    ;; Racket lists the newest first: x12 x11 x10 x22 x21 x20
    (vector (aref v 2) (aref v 1) (aref v 0) (aref v 5) (aref v 4) (aref v 3))))

(defun logo--random (s)
  "The next number of S in (0, 1), as Racket's (random) gives it."
  (let ((p1 (mod (- (* 1403580 (aref s 1)) (* 810728 (aref s 0))) 4294967087))
        (p2 (mod (- (* 527612 (aref s 5)) (* 1370589 (aref s 3))) 4294944443)))
    (aset s 0 (aref s 1)) (aset s 1 (aref s 2)) (aset s 2 p1)
    (aset s 3 (aref s 4)) (aset s 4 (aref s 5)) (aset s 5 p2)
    (* (float (1+ (if (> p1 p2) (- p1 p2) (+ (- p1 p2) 4294967087)))) (/ 1.0 4294967088))))

;;;; The scene

(defconst logo-size 400)
(defconst logo-cx 200) (defconst logo-cy 175) (defconst logo-r 120)   ; the sphere
(defconst logo-light
  (let* ((v '(-0.55 -0.65 0.52)) (n (sqrt (apply #'+ (mapcar (lambda (x) (* x x)) v)))))
    (mapcar (lambda (x) (/ x n)) v)))

(defun logo--sqr (x) (* x x))

;; The floor: a pavement of square tiles in one-point perspective, Alberti's costruzione
;; legittima. Every line of tiles goes to the vanishing point on the horizon; far away the tiles
;; fade, before they become smaller than the dots.
(defconst logo-horizon 225) (defconst logo-eye 60) (defconst logo-tile 20) (defconst logo-half-width 3)

(defun logo--floor-darkness (x y)
  (if (<= y logo-horizon)
      0
    (let* ((depth (/ (* logo-eye 400) (- y logo-horizon)))    ; the distance of the floor at this row
           (across (/ (* (- x logo-cx) depth) 400))           ; and the position across it
           (dark (= 1 (logand 1 (+ (floor (/ across logo-tile)) (floor (/ depth logo-tile))))))
           (fade (min 1 (/ (- y logo-horizon) 45))))
      (if (< (abs across) (* logo-half-width logo-tile))
          (* fade (if dark 0.8 0.04))
        0))))

(defun logo--darkness (x y)
  "Darkness in [0, 1] at a point of the canvas."
  (let* ((dx (/ (- x logo-cx) logo-r)) (dy (/ (- y logo-cy) logo-r))
         (d2 (+ (logo--sqr dx) (logo--sqr dy))))
    (if (< d2 1)
        ;; on the sphere: Lambert, plus reflected light at the rim
        (let* ((nz (sqrt (- 1 d2)))
               (lit (max 0 (+ (* dx (nth 0 logo-light)) (* dy (nth 1 logo-light)) (* nz (nth 2 logo-light)))))
               (rim (* 0.25 (expt (sqrt d2) 6) (max 0 (+ dx dy)))))
          (max 0 (min 1 (- (* 0.95 (- 1 lit)) rim))))
      ;; the cast shadow, an ellipse on the ground, soft, over the floor
      (let* ((sx (/ (- x (+ logo-cx 45)) (* 1.15 logo-r)))
             (sy (/ (- y (+ logo-cy logo-r -8)) (* 0.28 logo-r)))
             (s (+ (logo--sqr sx) (logo--sqr sy))))
        (max (if (< s 1) (* 0.95 (expt (- 1 s) 0.6)) 0) (logo--floor-darkness x y))))))

;;;; Stippling: candidates in random order, kept with probability darkness, never too close

(defun logo--stipple (n)
  (let* ((random (logo--generator   ; Vasari's Vite, second edition: (random-seed 1568)
                  [1165237772 4086118135 1456635789 4102831144 681837848 2951037656]))
         (cell 11)
         (cells (/ logo-size cell))
         (grid (make-vector (* (1+ cells) (1+ cells)) nil))
         (at (lambda (i j) (and (<= 0 i cells) (<= 0 j cells) (+ (* i (1+ cells)) j))))
         (dots '()))
    (dotimes (_ n)
      (let* ((x (* logo-size (logo--random random))) (y (* logo-size (logo--random random)))
             (d (logo--darkness x y))
             (i (/ (floor x) cell)) (j (/ (floor y) cell)))
        (when (and (< (logo--random random) (expt d 0.8))
                   ;; darker, closer: from 1.8 to 10.8 units apart
                   (let ((spacing (+ 1.8 (* 9 (expt (- 1 d) 1.5)))) (near nil))
                     (dolist (di '(-1 0 1))
                       (dolist (dj '(-1 0 1))
                         (let ((k (funcall at (+ i di) (+ j dj))))
                           (when k
                             (dolist (p (aref grid k))
                               (when (< (+ (logo--sqr (- x (car p))) (logo--sqr (- y (cdr p))))
                                        (logo--sqr spacing))
                                 (setq near t)))))))
                     (not near)))
          (let ((k (funcall at i j)))
            (aset grid k (cons (cons x y) (aref grid k))))
          (push (cons x y) dots))))
    (nreverse dots)))

(defun logo--tenth (x)
  "X to a tenth, printed as Racket prints it."
  (format "%s" (/ (fround (* 10 x)) 10)))

(defun logo-svg ()
  (with-output-to-string
    (princ (format "<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 %d %d\" width=\"%d\" height=\"%d\">\n"
                   logo-size logo-size logo-size logo-size))
    (princ "<rect width=\"100%\" height=\"100%\" fill=\"#fff\"/>\n<g fill=\"#111\">\n")
    (dolist (p (logo--stipple 400000))
      (princ (format "<circle cx=\"%s\" cy=\"%s\" r=\"1.3\"/>\n" (logo--tenth (car p)) (logo--tenth (cdr p)))))
    (princ "</g>\n</svg>\n")))

(when noninteractive
  (mapc #'byte-compile '(logo--random logo--sqr logo--floor-darkness logo--darkness logo--stipple))
  (princ (logo-svg)))

;;; logo.el ends here
