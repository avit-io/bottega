;; -*- mode: lisp-data; coding: utf-8 -*-
;; Ocra's palette: (NAME LIGHT DARK USAGE), the roles first, then the fixed pigments.
;; The one source of avit-io's colours: bottega-ocra.el makes the themes from it, Scalpello its
;; Emacs themes. The dark theme is Ocra in the dark, not black: grounds of burnt ochre and umber,
;; and the light ground becomes the ink.
(
 (surface        "#efe0b4" "#2a2418" "The page: the plaster.")
 (surface-raised "#f7eed6" "#342c1e" "One level up: cards, dialogs. Elevation is tone, not shadow.")
 (surface-sunken "#e4d094" "#201b11" "One level down: code, the REPL, input fields.")
 (ink            "#15130f" "#efe0b4" "Text on the three surfaces (10:1 and up).")
 (ink-muted      "#594c33" "#b5a57e" "Metadata and captions on the three surfaces (5.4:1 and up).")
 (line           "#15130f2e" "#efe0b42e" "Decorative rules; control borders use ink.")
 (primary        "#15130f" "#d6b866" "Apply: buttons, active links. Highest contrast on the ground.")
 (on-primary     "#efe0b4" "#15130f" "Text on primary.")
 (selection      "#d6b866" "#5a4b2a" "Selected text, under ink: ochre, not black.")
 (focus          "#6e4f12" "#f2d37a" "Focus ring, 2px solid with 2px offset.")
 (cinabro        "#9a3220" "#ee8f78" "Error, always with a word.")
 (terraverde     "#43603a" "#a9c592" "Success, a closed proof, always with a word.")
 ;; Code is coloured by what the evaluator does with it, not by the kind of word (the doc
 ;; "Ocra eval/apply"). Step 1: the roles that come free; where a role is not known, today's colour.
 (syn-keyword    "#15130f" "#f6ebc8" "Code: structure, special forms and macros, bold.")
 (syn-value      "#38641f" "#a9c592" "Code: a value, what evaluates to itself: strings, numbers, booleans, quoted data (terra verde).")
 (syn-apply      "#2b5582" "#9fb4c2" "Code: what is applied, the operator of a call (blu di Prussia). Bold where a procedure is born.")
 (syn-type       "#1b5f58" "#9cc1b4" "Code: types, italic (verdacqua).")
 (syn-special    "#86490a" "#e0bd6a" "Code: escapes, labels, warnings (ocra bruciata).")
 (syn-member     "#6a4a2a" "#bfa887" "Code: fields and properties, a warm umber.")
 (search         "#cbd2bd" "#3b4632" "Search matches: a pale green field, so search and selection never look alike.")
 (surface-lead   "#d5dfe7" "#1d2a35" "What leads, beside the page: a side menu, a bar, a table's head. A light blu di Prussia, the second colour.")
 (surface-lead-strong "#b3c6d6" "#2c4252" "The current place on a lead surface, and the rule under a heading.")
 (syn-comment    "#62553a" "#a6977a" "Code: comments, not evaluated, italic.")
 (syn-paren      "#655535" "#a0957a" "Code: parentheses, dimmed as Lisp likes them, still 4.5:1 on every surface.")
 (ocra           "#d6b866" "#d6b866" "The pigment: fields of colour, never text on the light theme.")
 (ocra-pastello  "#efe0b4" "#efe0b4" "Ochre let down: the light ground and the dark ink.")
 (ocra-terra     "#8c6b27" "#8c6b27" "Burnt ochre: marks of 24px and up.")
 (nero           "#15130f" "#15130f" "Nero di vite: the light ink.")
)
