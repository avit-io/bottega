;;; bottega-ocra.el --- Ocra: the visual system of bottega and of avit-io, as data  -*- lexical-binding: t; -*-

;;; Commentary:
;; Ochre and nero di vite; eval is the field (squared surfaces, what you
;; read), apply is the action (round ends, what you press).  The palette
;; in bottega-ocra.eld is the one source: a page's stylesheet, the
;; Tailwind theme of a webapp, the editors and the terminals come from it.
;;
;;   emacs --batch -L lisp -l bottega-ocra -f bottega-ocra-batch css
;;
;;   css        the stylesheet: tokens in both themes, then the classes
;;   tailwind   a Tailwind v4 @theme block over the same variables
;;   nvim       colors/ocra.lua for Neovim, both themes
;;   wezterm    a WezTerm scheme, Ocra Scura (wezterm-light: Ocra)
;;   ghostty    a Ghostty theme, Ocra Scura (ghostty-light: Ocra)
;;   tmux       tmux colours, Ocra Scura (tmux-light: Ocra)
;;   osc        escape sequences that recolour the running terminal (osc-light)
;;   claude     a Claude Code theme, for ~/.claude/themes/ocra.json
;;              (claude-dark: ocra-scura.json)
;;
;; tests/ocra.el measures the contrast: every text colour reads 4.5:1 on
;; its grounds, in both themes.
;; ponytail: the design system's tokens.json and the blog's main.css are
;; still copied by hand; generate them from here when they drift.
;; ponytail: as a bottega library the tokens would be typed data and the
;; contrast a theorem, when bottega has the arithmetic (luminance needs
;; more than Nat).

;;; Code:

(require 'subr-x)

(defconst bottega-ocra--directory
  (file-name-directory (or load-file-name buffer-file-name))
  "Where Ocra's palette lives: beside this file.")

(defun bottega-ocra-read (&optional file)
  "Ocra's palette, read from FILE (bottega-ocra.eld beside this file).
A list of (NAME LIGHT DARK USAGE)."
  (with-temp-buffer
    (insert-file-contents (or file (expand-file-name "bottega-ocra.eld" bottega-ocra--directory)))
    (read (current-buffer))))

(defconst bottega-ocra-colors (bottega-ocra-read)
  "Ocra's palette: (NAME LIGHT DARK USAGE), the roles first, then the pigments.")

(defconst bottega-ocra-fonts
  '((display "\"Alegreya\", \"Iowan Old Style\", Palatino, Georgia, serif")
    (serif   "\"Alegreya\", Charter, \"Iowan Old Style\", Georgia, serif")
    (sans    "\"Alegreya Sans\", \"Gill Sans\", system-ui, sans-serif")
    (mono    "\"IBM Plex Mono\", ui-monospace, Menlo, Consolas, monospace")))

(defconst bottega-ocra-font-url "https://fonts.googleapis.com/css2?family=Alegreya:ital,wght@0,400;0,700;0,800;1,400&family=Alegreya+Sans:wght@500;700&family=IBM+Plex+Mono:ital,wght@0,400;0,600;1,400&display=swap")

(defconst bottega-ocra-spacing '((space-1 "4px") (space-2 "8px") (space-4 "16px") (space-6 "24px") (space-10 "40px") (space-16 "64px")))
(defconst bottega-ocra-radii '((radius-0 "0") (radius-1 "3px") (radius-paren "9999px")))

;;;; A theme is `light' or `dark'

(defun bottega-ocra--pick (row theme)
  "ROW is (NAME LIGHT DARK ...): the column of THEME."
  (nth (if (eq theme 'light) 1 2) row))

(defun bottega-ocra-color (name theme)
  "The colour NAME of Ocra in THEME, `light' or `dark'."
  (bottega-ocra--pick (assq name bottega-ocra-colors) theme))

(defun bottega-ocra--name (theme)
  (if (eq theme 'light) "Ocra" "Ocra Scura"))

(defun bottega-ocra--each (f list)
  "The texts of F on each element of LIST, one after another."
  (mapconcat f list ""))

;;;; css

(defun bottega-ocra--decls (theme)
  (mapconcat (lambda (c) (format "--%s:%s" (car c) (bottega-ocra--pick c theme)))
             bottega-ocra-colors ";"))

;; The classes are the shapes: .btn is round (apply), .card and .repl are squared (eval).
(defconst bottega-ocra-classes
  "body{margin:0;background:var(--surface);color:var(--ink);font:400 19px/31px var(--font-serif)}
#affresco{padding:var(--space-10) max(var(--space-4),env(safe-area-inset-left,0px))}
h1,h2{font-family:var(--font-display);font-weight:700;line-height:1.2;margin:0}
.card{display:flex;flex-direction:column;gap:var(--space-4);max-width:28em;background:var(--surface-raised);padding:var(--space-6);border-radius:var(--radius-0)}
.row{display:flex;gap:var(--space-2);align-items:center;flex-wrap:wrap}
.digits{min-width:2em;text-align:center;font:600 20px/1 var(--font-mono)}
.btn{font:500 16px/24px var(--font-sans);padding:var(--space-2) var(--space-4);border-radius:var(--radius-paren);border:2px solid var(--primary);background:var(--primary);color:var(--on-primary);cursor:pointer}
.btn--quiet{background:transparent;color:var(--ink);border-color:var(--ink)}
.btn:focus-visible,input:focus-visible{outline:2px solid var(--focus);outline-offset:2px}
input{font:500 16px/24px var(--font-sans);color:var(--ink);background:var(--surface-sunken);border:1px solid var(--ink);border-radius:var(--radius-1);padding:var(--space-1) var(--space-2)}
.repl{background:var(--surface-sunken);font:400 15px/24px var(--font-mono);padding:var(--space-6);overflow-x:auto;border-radius:var(--radius-0)}
.repl .kw{color:var(--syn-keyword);font-weight:600}.repl .str{color:var(--syn-value)}.repl .com{color:var(--syn-comment);font-style:italic}.repl .par{color:var(--syn-paren)}
.repl .val::before{content:\"⇒ \";color:var(--ink-muted)}.err{color:var(--cinabro)}.ok{color:var(--terraverde)}")

(defun bottega-ocra-css ()
  (concat
   (format "@import url(\"%s\");\n" bottega-ocra-font-url)
   ":root{color-scheme:light;" (bottega-ocra--decls 'light) ";"
   (mapconcat (lambda (f) (format "--font-%s:%s" (car f) (cadr f))) bottega-ocra-fonts ";") ";"
   (mapconcat (lambda (s) (format "--%s:%s" (car s) (cadr s)))
              (append bottega-ocra-spacing bottega-ocra-radii) ";")
   "}\n"
   "@media (prefers-color-scheme: dark){:root:not([data-theme=\"light\"]){color-scheme:dark;"
   (bottega-ocra--decls 'dark) "}}\n"
   ":root[data-theme=\"dark\"]{color-scheme:dark;" (bottega-ocra--decls 'dark) "}\n"
   bottega-ocra-classes "\n"))

;;;; tailwind: the utilities read the variables, so the themes switch by themselves

(defun bottega-ocra-tailwind ()
  (concat
   "@theme inline {\n"
   (bottega-ocra--each (lambda (c) (format "  --color-%s: var(--%s);\n" (car c) (car c))) bottega-ocra-colors)
   (bottega-ocra--each (lambda (f) (format "  --font-%s: var(--font-%s);\n" (car f) (car f))) bottega-ocra-fonts)
   "  --radius-paren: 9999px;\n}\n"
   "@custom-variant dark (&:where([data-theme=\"dark\"], [data-theme=\"dark\"] *));\n"))

;;;; The editor and the terminal: the same roles, as a colorscheme

;; A terminal needs sixteen colours and Ocra has four hues; blue, magenta and cyan are muted
;; earths. Every entry reads at 4.5:1 or more on its ground, except black on the dark ground,
;; which is the ground by convention. On the light ground the brights are darker, not lighter:
;; bright is emphasis. (light dark), in ANSI order: black red green yellow blue magenta cyan
;; white, then the brights.
(defconst bottega-ocra-ansi
  '(("#15130f" "#15130f") ("#9a3220" "#ee8f78") ("#43603a" "#a9c592") ("#6e4f12" "#d6b866")
    ("#3d5566" "#9fb4c2") ("#7a3f55" "#d29aad") ("#3f665b" "#9cc1b4") ("#594c33" "#b5a57e")
    ("#594c33" "#b5a57e") ("#7d2716" "#f4a894") ("#33502b" "#bcd6a6") ("#57400e" "#f2d37a")
    ("#2c4252" "#b6c7d3") ("#622f44" "#e0b2c2") ("#2f5048" "#b3d3c7") ("#15130f" "#efe0b4")))

;; The code roles, in a terminal that can only say an ANSI colour (a line editor): the slot of
;; the palette above that carries each one, by its index. Identifiers are ink, the terminal's
;; own text.
(defconst bottega-ocra-ansi-roles
  '((syn-value 2) (syn-apply 4) (syn-type 6) (syn-special 3) (syn-paren 7) (syn-comment 7) (cinabro 1)))

(defun bottega-ocra-ansi-of (theme)
  "The sixteen terminal colours of THEME."
  (mapcar (lambda (pair) (if (eq theme 'light) (car pair) (cadr pair))) bottega-ocra-ansi))

(defun bottega-ocra--lua-list (l)
  (mapconcat (lambda (h) (format "%S" h)) l ", "))

;; WezTerm: a TOML scheme for the colors/ directory beside wezterm.lua
(defun bottega-ocra-wezterm (theme)
  (let* ((c (lambda (n) (format "\"%s\"" (bottega-ocra-color n theme))))
         (all (mapcar (lambda (h) (format "\"%s\"" h)) (bottega-ocra-ansi-of theme)))
         (ansi8 (seq-take all 8))
         (bright8 (seq-drop all 8)))
    (concat
     (format "# Ocra %s, generated by bottega/ocra\n[metadata]\nname = \"%s\"\n\n[colors]\n"
             (if (eq theme 'light) "(light)" "Scura (dark)") (bottega-ocra--name theme))
     (format "background = %s\nforeground = %s\ncursor_bg = %s\ncursor_fg = %s\ncursor_border = %s\n"
             (funcall c 'surface) (funcall c 'ink) (funcall c 'primary) (funcall c 'on-primary)
             (funcall c 'primary))
     (format "selection_bg = %s\nselection_fg = %s\n" (funcall c 'selection) (funcall c 'ink))
     (format "ansi = [%s]\nbrights = [%s]\n" (string-join ansi8 ", ") (string-join bright8 ", ")))))

;; tmux: the palette as user options, read by the status formats (#{@ocra-ink}), and the styles.
;; Pills: ground on accent or on muted, ink on sunken; the current window is ink on selection.
(defun bottega-ocra-tmux (theme)
  (let ((c (lambda (n) (bottega-ocra-color n theme))))
    (concat
     (format "# %s for tmux, generated by bottega/ocra\n" (bottega-ocra--name theme))
     (bottega-ocra--each
      (lambda (v) (format "set -g @ocra-%s \"%s\"\n" (car v) (funcall c (cadr v))))
      '((ground surface) (ink ink) (muted ink-muted) (accent focus) (sunken surface-sunken)
        (sel selection)))
     (format "set -g status-style \"bg=default,fg=%s\"\n" (funcall c 'ink-muted))
     (format "set -g mode-style \"fg=%s,bg=%s\"\n" (funcall c 'ink) (funcall c 'selection))
     (format "set -g message-style \"fg=%s,bg=%s\"\n" (funcall c 'ink) (funcall c 'surface-sunken)))))

;; The running terminal, recoloured in place (OSC 4 palette, 10 text, 11 ground, 12 cursor):
;; WezTerm and Ghostty both obey, whatever their config says.
(defun bottega-ocra-osc (theme)
  (let ((osc (lambda (&rest xs) (concat "\e]" (apply #'concat xs) "\a")))
        (i -1))
    (concat
     (bottega-ocra--each (lambda (h) (funcall osc "4;" (number-to-string (setq i (1+ i))) ";" h))
                         (bottega-ocra-ansi-of theme))
     (funcall osc "10;" (bottega-ocra-color 'ink theme))
     (funcall osc "11;" (bottega-ocra-color 'surface theme))
     (funcall osc "12;" (bottega-ocra-color 'primary theme)))))

;; Ghostty: a file for ~/.config/ghostty/themes/, chosen with theme = <its file name>
(defun bottega-ocra-ghostty (theme)
  (let ((c (lambda (n) (bottega-ocra-color n theme)))
        (i -1))
    (concat
     (format "# %s, generated by bottega/ocra\n" (bottega-ocra--name theme))
     (bottega-ocra--each (lambda (h) (format "palette = %d=%s\n" (setq i (1+ i)) h))
                         (bottega-ocra-ansi-of theme))
     (format "background = %s\nforeground = %s\ncursor-color = %s\ncursor-text = %s\n"
             (funcall c 'surface) (funcall c 'ink) (funcall c 'primary) (funcall c 'on-primary))
     (format "selection-background = %s\nselection-foreground = %s\n"
             (funcall c 'selection) (funcall c 'ink)))))

;;;; Neovim: one colors/ocra.lua, Nero when background=dark, Ocra when light

;; Few colours, on purpose: keywords stand out by weight, parentheses step back, as on the page.
;; (group fg bg style), colour names from the palette, nil for none
(defconst bottega-ocra-nvim-groups
  '((Normal ink surface nil) (NormalFloat ink surface-raised nil) (FloatBorder ink-muted surface-raised nil)
    (Comment syn-comment nil italic) (String syn-value nil nil) (Character syn-value nil nil)
    (Number syn-value nil nil) (Boolean syn-value nil nil) (Constant syn-value nil nil)
    (Identifier ink nil nil) (Call syn-apply nil nil) (Member syn-member nil nil) (Born ink nil bold) (Function syn-apply nil bold) (Statement syn-keyword nil bold) (Keyword syn-keyword nil bold)
    (Conditional syn-keyword nil bold) (Repeat syn-keyword nil bold) (Operator ink nil nil)
    (PreProc syn-special nil nil) (Type syn-type nil italic) (Special syn-special nil nil) (Delimiter syn-paren nil nil)
    (Title syn-keyword nil bold) (Directory ink nil bold) (Todo on-primary primary bold)
    (Error cinabro nil bold) (ErrorMsg cinabro nil bold) (WarningMsg syn-special nil bold)
    (LineNr syn-paren nil nil) (CursorLineNr ink nil bold) (CursorLine nil surface-raised nil) (ColorColumn nil surface-raised nil)
    (SignColumn ink-muted surface nil) (NonText syn-paren nil nil) (Whitespace syn-paren nil nil)
    (Visual ink selection nil) (Search ink search nil) (IncSearch on-primary primary bold) (CurSearch on-primary primary bold)
    (MatchParen ink surface-sunken bold)
    (Pmenu ink surface-raised nil) (PmenuSel on-primary primary bold) (PmenuSbar nil surface-raised nil) (PmenuThumb nil ink-muted nil)
    (StatusLine ink surface-raised nil) (StatusLineNC ink-muted surface nil) (WinSeparator syn-paren nil nil)
    (TabLine ink-muted surface-raised nil) (TabLineSel on-primary primary bold) (TabLineFill nil surface nil)
    (DiagnosticError cinabro nil nil) (DiagnosticWarn syn-special nil nil) (DiagnosticInfo ink-muted nil nil) (DiagnosticHint ink-muted nil nil)
    (DiffAdd terraverde nil nil) (DiffChange syn-special nil nil) (DiffDelete cinabro nil nil) (DiffText syn-special surface-sunken bold)
    (Added terraverde nil nil) (Changed syn-special nil nil) (Removed cinabro nil nil)
    (TelescopeBorder ink-muted nil nil) (TelescopeSelection on-primary primary nil)
    ;; Neovim's own greys, and the messages
    (Conceal ink-muted nil nil) (SpecialKey ink-muted nil nil) (MsgArea ink nil nil) (ModeMsg ink nil bold)
    (MoreMsg terraverde nil bold) (Question terraverde nil bold) (QuickFixLine nil surface-sunken bold)
    (Folded ink-muted surface-raised nil) (FoldColumn ink-muted nil nil) (EndOfBuffer syn-paren nil nil)
    (LspInlayHint ink-muted surface-raised italic) (LspReferenceText nil surface-sunken nil)
    (LspReferenceRead nil surface-sunken nil) (LspReferenceWrite nil surface-sunken bold)
    (DiagnosticOk terraverde nil nil) (DiagnosticUnnecessary ink-muted nil italic)
    ;; plugins that bring colours made for dark grounds
    (GitSignsAdd terraverde nil nil) (GitSignsChange syn-special nil nil) (GitSignsDelete cinabro nil nil)
    (GitSignsStagedAdd terraverde nil nil) (GitSignsStagedChange syn-special nil nil) (GitSignsStagedChangedelete syn-special nil nil)
    (GitSignsStagedDelete cinabro nil nil) (GitSignsStagedTopdelete cinabro nil nil) (GitSignsStagedUntracked terraverde nil nil)
    (NeotestPassed terraverde nil nil) (NeotestFailed cinabro nil bold) (NeotestRunning syn-special nil nil)
    (NeotestSkipped ink-muted nil nil) (NeotestWatching syn-special nil nil) (NeotestMarked syn-keyword nil bold)
    (NeotestTarget cinabro nil nil) (NeotestAdapterName syn-keyword nil bold) (NeotestNamespace ink nil nil)
    (NeotestDir ink nil nil) (NeotestFile ink nil nil) (NeotestIndent syn-paren nil nil) (NeotestExpandMarker syn-paren nil nil)
    (NeotestWinSelect on-primary primary bold)
    (AvanteTitle on-primary primary bold) (AvanteSubtitle on-primary primary nil) (AvanteThirdTitle ink surface-sunken nil)
    (AvanteReversedTitle ink surface-raised bold) (AvanteReversedSubtitle ink-muted surface-raised nil)
    (AvanteReversedThirdTitle ink-muted nil nil) (AvanteSidebarWinSeparator syn-paren surface-raised nil)
    (AvanteSidebarWinHorizontalSeparator syn-paren surface-raised nil)
    (AvanteTaskCompleted terraverde nil nil) (AvanteTaskFailed cinabro nil nil) (AvanteTaskRunning syn-special nil nil)
    (AvanteThinking syn-special nil italic)))

;; treesitter and lsp captures, by link
(defconst bottega-ocra-nvim-links
  '((@keyword Keyword) (@keyword.function Keyword) (@keyword.return Keyword) (@conditional Conditional)
    (@string String) (@number Number) (@boolean Boolean) (@constant Constant) (@constant.builtin Constant)
    (@comment Comment) (@function Function) (@function.call Call) (@function.builtin Function)
    (@variable Identifier) (@variable.builtin Identifier) (@type Type) (@type.builtin Type) (@operator Operator)
    (@punctuation.bracket Delimiter) (@punctuation.delimiter Delimiter) (@punctuation.special Delimiter)
    (@tag Keyword) (@function.macro Keyword) (@keyword.import PreProc) (@string.special String) (@string.special.symbol String) (@variable.parameter Born) (@markup.heading Title) (@markup.raw String)
    (@variable.member Member) (@property Member)
    (@function.method Function) (@function.method.call Call) (@constructor Type)
    (@keyword.operator Keyword) (@string.escape Special) (@module Type) (@label Special)
    ;; the language server's semantic tokens, over treesitter: the role when the server knows it.
    ;; A call is applied, not born, so it is not bold: in Racket every list head stops shouting.
    (@lsp.type.function Call) (@lsp.type.method Call) (@lsp.type.macro Keyword) (@lsp.type.keyword Keyword)
    (@lsp.typemod.function.definition Function) (@lsp.typemod.function.declaration Function)
    (@lsp.typemod.method.definition Function) (@lsp.typemod.method.declaration Function)
    (@lsp.type.parameter Identifier) (@lsp.type.variable Identifier)
    (@lsp.typemod.parameter.definition Born) (@lsp.typemod.parameter.declaration Born)
    (@lsp.typemod.variable.definition Born) (@lsp.typemod.variable.declaration Born)
    (@lsp.type.string String) (@lsp.type.number String) (@lsp.type.comment Comment) (@lsp.type.property Member)
    (@lsp.type.type Type) (@lsp.type.class Type) (@lsp.type.struct Type) (@lsp.type.interface Type) (@lsp.type.namespace Type)))

;; gitsigns derives these from colours made for dark grounds: they follow the plain ones instead
(defconst bottega-ocra-gitsigns-links
  (mapcan (lambda (k)
            (mapcar (lambda (v)
                      (list (intern (concat "GitSignsStaged" k v)) (intern (concat "GitSignsStaged" k))))
                    '("Cul" "Nr" "Ln")))
          (list "Add" "Change" "Changedelete" "Delete" "Topdelete" "Untracked")))

(defun bottega-ocra-nvim ()
  (let ((palette
         (lambda (theme)
           (mapconcat (lambda (c) (format "  [%S] = %S," (symbol-name (car c)) (bottega-ocra--pick c theme)))
                      bottega-ocra-colors "\n")))
        (spec
         (lambda (g)
           (let ((part (lambda (k v) (and v (format "%s = p[%S]" k (symbol-name v))))))
             (string-join (delq nil (list (funcall part "fg" (nth 1 g)) (funcall part "bg" (nth 2 g))
                                          (and (nth 3 g) (format "%s = true" (nth 3 g)))))
                          ", ")))))
    (concat
     "-- Ocra for Neovim, generated by bottega/ocra: Nero when background=dark, Ocra when light.\n"
     "local palettes = {\n light = {\n" (funcall palette 'light) "\n },\n dark = {\n"
     (funcall palette 'dark) "\n },\n}\n"
     "vim.cmd('hi clear')\nif vim.fn.exists('syntax_on') == 1 then vim.cmd('syntax reset') end\n"
     "vim.g.colors_name = 'ocra'\nlocal p = palettes[vim.o.background] or palettes.dark\n"
     "vim.g.ocra = p  -- for the plugins that take colours, not groups (lualine)\n"
     "local set = function(g, s) vim.api.nvim_set_hl(0, g, s) end\n"
     (bottega-ocra--each (lambda (g) (format "set(%S, { %s })\n" (symbol-name (car g)) (funcall spec g)))
                         bottega-ocra-nvim-groups)
     (bottega-ocra--each (lambda (l) (format "set(%S, { link = %S })\n"
                                             (symbol-name (car l)) (symbol-name (cadr l))))
                         (append bottega-ocra-nvim-links bottega-ocra-gitsigns-links))
     (format "local ansi = { light = { %s },\n               dark = { %s } }\n"
             (bottega-ocra--lua-list (bottega-ocra-ansi-of 'light))
             (bottega-ocra--lua-list (bottega-ocra-ansi-of 'dark)))
     "for i, c in ipairs(ansi[vim.o.background] or ansi.dark) do vim.g['terminal_color_' .. (i - 1)] = c end\n")))

;;;; Claude Code: a custom theme, ~/.claude/themes/ocra.json, chosen with "theme": "custom:ocra"

;; Light on the light base: muted ochre, nero for text. Dark on the dark base: ochre in the dark,
;; the pastel for text. Diff lines are tints of terraverde and cinabro over the ground (ink reads
;; 7:1 or more on each). Keys the theme leaves out keep the base's colour. (key light dark)
(defconst bottega-ocra-claude-overrides
  '((text "#15130f" "#efe0b4") (inverseText "#efe0b4" "#2a2418") (inactive "#594c33" "#b5a57e")
    (inactiveShimmer "#7d6c48" "#cbbb92") (subtle "#655535" "#a0957a")
    (claude "#6e4f12" "#d6b866") (claudeShimmer "#8c6b27" "#f2d37a") (clawd_body "#8c6b27" "#d6b866")
    (clawd_background "#efe0b4" "#2a2418")
    (claudeBlue_FOR_SYSTEM_SPINNER "#3d5566" "#9fb4c2") (claudeBlueShimmer_FOR_SYSTEM_SPINNER "#5a7080" "#b6c7d3")
    (permission "#3d5566" "#9fb4c2") (permissionShimmer "#5a7080" "#b6c7d3") (suggestion "#3d5566" "#9fb4c2")
    (remember "#3d5566" "#9fb4c2") (planMode "#3f665b" "#9cc1b4") (ide "#3d5566" "#9fb4c2") (background "#3f665b" "#9cc1b4")
    (promptBorder "#7d6c48" "#8a7b58") (promptBorderShimmer "#a08e66" "#a6977a")
    (autoAccept "#7a3f55" "#d29aad") (autoAcceptShimmer "#9c6178" "#e0b2c2") (skill "#7a3f55" "#d29aad")
    (bashBorder "#7a3f55" "#d29aad") (merged "#7a3f55" "#d29aad")
    (success "#43603a" "#a9c592") (error "#9a3220" "#ee8f78") (warning "#6e4f12" "#e0bd6a") (warningShimmer "#8c6b27" "#f2d37a")
    (diffAdded "#bfbc92" "#3d4a2f") (diffRemoved "#dcba93" "#553222") (diffAddedDimmed "#dad1a5" "#343a26")
    (diffRemovedDimmed "#e7cfa5" "#42291d") (diffAddedWord "#a2a67d" "#50633c") (diffRemovedWord "#cf9e7c" "#74402b")
    (red_FOR_SUBAGENTS_ONLY "#9a3220" "#ee8f78") (blue_FOR_SUBAGENTS_ONLY "#3d5566" "#9fb4c2")
    (green_FOR_SUBAGENTS_ONLY "#43603a" "#a9c592") (yellow_FOR_SUBAGENTS_ONLY "#6e4f12" "#d6b866")
    (purple_FOR_SUBAGENTS_ONLY "#7a3f55" "#d29aad") (orange_FOR_SUBAGENTS_ONLY "#8c5a2b" "#e0a070")
    (pink_FOR_SUBAGENTS_ONLY "#8a4a5e" "#e0b2c2") (cyan_FOR_SUBAGENTS_ONLY "#3f665b" "#9cc1b4")
    (professionalBlue "#3d5566" "#9fb4c2") (chromeYellow "#8c6b27" "#d6b866")
    (userMessageBackground "#e2d4aa" "#3a3122") (userMessageBackgroundHover "#dccc9c" "#43392a")
    (composerSidebarBackground "#e8d9ad" "#312a1d") (selectionBg "#d6b866" "#5a4b2a")
    (bashMessageBackgroundColor "#e2d4aa" "#3a3122") (memoryBackgroundColor "#e2d4aa" "#3a3122")
    (rate_limit_fill "#6e4f12" "#d6b866") (rate_limit_empty "#d4c391" "#4a4030") (fastMode "#8c5a2b" "#e0a070")
    (fastModeShimmer "#a87a46" "#f0b98c") (effortUltra "#7a3f55" "#d29aad") (briefLabelYou "#3d5566" "#9fb4c2")
    (briefLabelClaude "#6e4f12" "#d6b866")))

(defun bottega-ocra-claude (theme)
  (concat
   (format "{\n  \"name\": %S,\n  \"base\": %S,\n  \"overrides\": {\n"
           (bottega-ocra--name theme) (if (eq theme 'light) "light" "dark"))
   (mapconcat (lambda (o) (format "    %S: %S" (symbol-name (car o)) (bottega-ocra--pick o theme)))
              bottega-ocra-claude-overrides ",\n")
   "\n  }\n}\n"))

;;;; From the command line

(defconst bottega-ocra-outputs
  '(("css" bottega-ocra-css) ("tailwind" bottega-ocra-tailwind) ("nvim" bottega-ocra-nvim)
    ("wezterm" bottega-ocra-wezterm dark) ("wezterm-light" bottega-ocra-wezterm light)
    ("ghostty" bottega-ocra-ghostty dark) ("ghostty-light" bottega-ocra-ghostty light)
    ("tmux" bottega-ocra-tmux dark) ("tmux-light" bottega-ocra-tmux light)
    ("osc" bottega-ocra-osc dark) ("osc-light" bottega-ocra-osc light)
    ("claude" bottega-ocra-claude light) ("claude-dark" bottega-ocra-claude dark))
  "What Ocra can write: (NAME FUNCTION ARGUMENTS...).")

(defun bottega-ocra-output (what)
  "The text of the output WHAT, a name in `bottega-ocra-outputs'."
  (let ((entry (assoc what bottega-ocra-outputs)))
    (unless entry
      (error "Ocra writes %s, not %s"
             (mapconcat #'car bottega-ocra-outputs ", ") what))
    (apply (cadr entry) (cddr entry))))

(defun bottega-ocra-batch ()
  "Write the output named on the command line, on standard output.
emacs --batch -l bottega-ocra -f bottega-ocra-batch WHAT"
  (let ((what (pop command-line-args-left)))
    (condition-case err
        (let ((coding-system-for-write 'utf-8-unix) (locale-coding-system 'utf-8-unix))
          (princ (bottega-ocra-output what)))
      (error (message "%s" (error-message-string err)) (kill-emacs 1)))))

(provide 'bottega-ocra)

;;; bottega-ocra.el ends here
