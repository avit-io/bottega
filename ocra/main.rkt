#lang racket/base
;; Ocra: the visual system of bottega (affresco, banco) and of avit-io, as data. Ochre and nero di vite; eval is the
;; field (squared surfaces, what you read), apply is the action (round ends, what you press).
;; The tokens below are the one source: the page of every affresco program and the Tailwind theme
;; of a webapp come from them.
;; ponytail: the design system's tokens.json and the blog's main.css are still copied by hand;
;; generate them from here when they drift.
;;   racket ocra/main.rkt css        the stylesheet: tokens in both themes, then the classes
;;   racket ocra/main.rkt tailwind   a Tailwind v4 @theme block over the same variables
;;   racket ocra/main.rkt nvim       colors/ocra.lua for Neovim, both themes
;;   racket ocra/main.rkt wezterm    a WezTerm scheme, Ocra Scura (wezterm-light: Ocra)
;;   racket ocra/main.rkt ghostty    a Ghostty theme, Ocra Scura (ghostty-light: Ocra)
;;   racket ocra/main.rkt tmux       tmux colours, Ocra Scura (tmux-light: Ocra)
;;   racket ocra/main.rkt osc        escape sequences that recolour the running terminal (osc-light)
;;   racket ocra/main.rkt claude     a Claude Code theme, for ~/.claude/themes/ocra.json (claude-dark: ocra-scura.json)
;;   raco test ocra/main.rkt         every text colour reads 4.5:1 on its grounds, in both themes
;; The rule that round means "applies" is a proof, not a guideline: ocra-shapes in affresco/lib/html.rkt.
;; ponytail: tokens in Racket, contrast as a test; as a bottega library the tokens would be typed data
;; and the contrast a theorem, when bottega has the arithmetic (luminance needs more than Nat).

(require racket/string racket/list)
(provide colors ansi-roles ocra-css ocra-tailwind ocra-nvim ocra-wezterm ocra-ghostty ocra-tmux ocra-osc ocra-claude)

;; (name light dark usage): the roles first, then the fixed pigments. The dark theme is Ocra in the
;; dark, not black: grounds of burnt ochre and umber, and the light ground becomes the ink.
(define colors
  '((surface        "#efe0b4" "#2a2418" "The page: the plaster.")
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
    (nero           "#15130f" "#15130f" "Nero di vite: the light ink.")))

(define fonts
  '((display "\"Alegreya\", \"Iowan Old Style\", Palatino, Georgia, serif")
    (serif   "\"Alegreya\", Charter, \"Iowan Old Style\", Georgia, serif")
    (sans    "\"Alegreya Sans\", \"Gill Sans\", system-ui, sans-serif")
    (mono    "\"IBM Plex Mono\", ui-monospace, Menlo, Consolas, monospace")))
(define font-url "https://fonts.googleapis.com/css2?family=Alegreya:ital,wght@0,400;0,700;0,800;1,400&family=Alegreya+Sans:wght@500;700&family=IBM+Plex+Mono:ital,wght@0,400;0,600;1,400&display=swap")

(define spacing '((space-1 "4px") (space-2 "8px") (space-4 "16px") (space-6 "24px") (space-10 "40px") (space-16 "64px")))
(define radii '((radius-0 "0") (radius-1 "3px") (radius-paren "9999px")))

;; --- css ---

(define (decls pick) (string-join (for/list ([c colors]) (format "--~a:~a" (first c) (pick c))) ";"))

;; The classes are the shapes: .btn is round (apply), .card and .repl are squared (eval).
(define classes #<<CSS
body{margin:0;background:var(--surface);color:var(--ink);font:400 19px/31px var(--font-serif)}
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
.repl .val::before{content:"⇒ ";color:var(--ink-muted)}.err{color:var(--cinabro)}.ok{color:var(--terraverde)}
CSS
  )

(define (ocra-css)
  (string-append
   (format "@import url(\"~a\");\n" font-url)
   ":root{color-scheme:light;" (decls second) ";"
   (string-join (for/list ([f fonts]) (format "--font-~a:~a" (first f) (second f))) ";") ";"
   (string-join (for/list ([s (append spacing radii)]) (format "--~a:~a" (first s) (second s))) ";") "}\n"
   "@media (prefers-color-scheme: dark){:root:not([data-theme=\"light\"]){color-scheme:dark;" (decls third) "}}\n"
   ":root[data-theme=\"dark\"]{color-scheme:dark;" (decls third) "}\n"
   classes "\n"))

;; --- tailwind: the utilities read the variables, so the themes switch by themselves ---

(define (ocra-tailwind)
  (string-append
   "@theme inline {\n"
   (string-append* (for/list ([c colors]) (format "  --color-~a: var(--~a);\n" (first c) (first c))))
   (string-append* (for/list ([f fonts]) (format "  --font-~a: var(--font-~a);\n" (first f) (first f))))
   "  --radius-paren: 9999px;\n}\n"
   "@custom-variant dark (&:where([data-theme=\"dark\"], [data-theme=\"dark\"] *));\n"))

;; --- the editor and the terminal: the same roles, as a colorscheme ---

;; A terminal needs sixteen colours and Ocra has four hues; blue, magenta and cyan are muted earths.
;; Every entry reads at 4.5:1 or more on its ground, except black on the dark ground, which is the
;; ground by convention. On the light ground the brights are darker, not lighter: bright is emphasis.
;; (light dark), in ANSI order: black red green yellow blue magenta cyan white, then the brights.
(define ansi
  '(("#15130f" "#15130f") ("#9a3220" "#ee8f78") ("#43603a" "#a9c592") ("#6e4f12" "#d6b866")
    ("#3d5566" "#9fb4c2") ("#7a3f55" "#d29aad") ("#3f665b" "#9cc1b4") ("#594c33" "#b5a57e")
    ("#594c33" "#b5a57e") ("#7d2716" "#f4a894") ("#33502b" "#bcd6a6") ("#57400e" "#f2d37a")
    ("#2c4252" "#b6c7d3") ("#622f44" "#e0b2c2") ("#2f5048" "#b3d3c7") ("#15130f" "#efe0b4")))

;; The code roles, in a terminal that can only say an ANSI colour (a line editor): the slot of the
;; palette above that carries each one, by its index. Identifiers are ink, the terminal's own text.
(define ansi-roles
  '((syn-value 2) (syn-apply 4) (syn-type 6) (syn-special 3) (syn-paren 7) (syn-comment 7) (cinabro 1)))

;; a theme is the accessor that picks its column: second, cadr, or anything that does the same
(define (light? theme) (eq? (theme '(_ light dark)) 'light))
(define (color name theme) (theme (assq name colors)))      ; theme: second (light) or third (dark)
(define (ansi-of theme) (map (if (light? theme) car cadr) ansi))
(define (lua-list l) (string-join (map (λ (h) (format "~s" h)) l) ", "))

(define (theme-name theme) (if (light? theme) "Ocra" "Ocra Scura"))

;; WezTerm: a TOML scheme for the colors/ directory beside wezterm.lua
(define (ocra-wezterm theme)
  (define (c n) (format "\"~a\"" (color n theme)))
  (define-values (ansi8 bright8) (split-at (map (λ (h) (format "\"~a\"" h)) (ansi-of theme)) 8))
  (string-append
   (format "# Ocra ~a, generated by bottega/ocra\n[metadata]\nname = \"~a\"\n\n[colors]\n"
           (if (light? theme) "(light)" "Scura (dark)") (theme-name theme))
   (format "background = ~a\nforeground = ~a\ncursor_bg = ~a\ncursor_fg = ~a\ncursor_border = ~a\n"
           (c 'surface) (c 'ink) (c 'primary) (c 'on-primary) (c 'primary))
   (format "selection_bg = ~a\nselection_fg = ~a\n" (c 'selection) (c 'ink))
   (format "ansi = [~a]\nbrights = [~a]\n" (string-join ansi8 ", ") (string-join bright8 ", "))))

;; Ghostty: a file for ~/.config/ghostty/themes/, chosen with theme = <its file name>
;; tmux: the palette as user options, read by the status formats (#{@ocra-ink}), and the styles.
;; Pills: ground on accent or on muted, ink on sunken; the current window is ink on selection.
(define (ocra-tmux theme)
  (define (c n) (color n theme))
  (string-append
   (format "# ~a for tmux, generated by bottega/ocra\n" (theme-name theme))
   (string-append* (for/list ([v '((ground surface) (ink ink) (muted ink-muted) (accent focus) (sunken surface-sunken) (sel selection))])
                     (format "set -g @ocra-~a \"~a\"\n" (car v) (c (cadr v)))))
   (format "set -g status-style \"bg=default,fg=~a\"\n" (c 'ink-muted))
   (format "set -g mode-style \"fg=~a,bg=~a\"\n" (c 'ink) (c 'selection))
   (format "set -g message-style \"fg=~a,bg=~a\"\n" (c 'ink) (c 'surface-sunken))))

;; The running terminal, recoloured in place (OSC 4 palette, 10 text, 11 ground, 12 cursor):
;; WezTerm and Ghostty both obey, whatever their config says.
(define (ocra-osc theme)
  (define (osc . xs) (string-append "\e]" (apply string-append xs) "\a"))
  (string-append
   (string-append* (for/list ([h (ansi-of theme)] [i (in-naturals)]) (osc "4;" (number->string i) ";" h)))
   (osc "10;" (color 'ink theme)) (osc "11;" (color 'surface theme)) (osc "12;" (color 'primary theme))))

(define (ocra-ghostty theme)
  (define (c n) (color n theme))
  (string-append
   (format "# ~a, generated by bottega/ocra\n" (theme-name theme))
   (string-append* (for/list ([h (ansi-of theme)] [i (in-naturals)]) (format "palette = ~a=~a\n" i h)))
   (format "background = ~a\nforeground = ~a\ncursor-color = ~a\ncursor-text = ~a\n" (c 'surface) (c 'ink) (c 'primary) (c 'on-primary))
   (format "selection-background = ~a\nselection-foreground = ~a\n" (c 'selection) (c 'ink))))

;; Neovim: one colors/ocra.lua, Nero when background=dark, Ocra when light. Few colours, on purpose:
;; keywords stand out by weight, parentheses step back, as on the page.
(define nvim-groups
  ;; (group fg bg style), colour names from the palette, #f for none
  '((Normal ink surface #f) (NormalFloat ink surface-raised #f) (FloatBorder ink-muted surface-raised #f)
    (Comment syn-comment #f italic) (String syn-value #f #f) (Character syn-value #f #f)
    (Number syn-value #f #f) (Boolean syn-value #f #f) (Constant syn-value #f #f)
    (Identifier ink #f #f) (Call syn-apply #f #f) (Member syn-member #f #f) (Born ink #f bold) (Function syn-apply #f bold) (Statement syn-keyword #f bold) (Keyword syn-keyword #f bold)
    (Conditional syn-keyword #f bold) (Repeat syn-keyword #f bold) (Operator ink #f #f)
    (PreProc syn-special #f #f) (Type syn-type #f italic) (Special syn-special #f #f) (Delimiter syn-paren #f #f)
    (Title syn-keyword #f bold) (Directory ink #f bold) (Todo on-primary primary bold)
    (Error cinabro #f bold) (ErrorMsg cinabro #f bold) (WarningMsg syn-special #f bold)
    (LineNr syn-paren #f #f) (CursorLineNr ink #f bold) (CursorLine #f surface-raised #f) (ColorColumn #f surface-raised #f)
    (SignColumn ink-muted surface #f) (NonText syn-paren #f #f) (Whitespace syn-paren #f #f)
    (Visual ink selection #f) (Search ink search #f) (IncSearch on-primary primary bold) (CurSearch on-primary primary bold)
    (MatchParen ink surface-sunken bold)
    (Pmenu ink surface-raised #f) (PmenuSel on-primary primary bold) (PmenuSbar #f surface-raised #f) (PmenuThumb #f ink-muted #f)
    (StatusLine ink surface-raised #f) (StatusLineNC ink-muted surface #f) (WinSeparator syn-paren #f #f)
    (TabLine ink-muted surface-raised #f) (TabLineSel on-primary primary bold) (TabLineFill #f surface #f)
    (DiagnosticError cinabro #f #f) (DiagnosticWarn syn-special #f #f) (DiagnosticInfo ink-muted #f #f) (DiagnosticHint ink-muted #f #f)
    (DiffAdd terraverde #f #f) (DiffChange syn-special #f #f) (DiffDelete cinabro #f #f) (DiffText syn-special surface-sunken bold)
    (Added terraverde #f #f) (Changed syn-special #f #f) (Removed cinabro #f #f)
    (TelescopeBorder ink-muted #f #f) (TelescopeSelection on-primary primary #f)
    ;; Neovim's own greys, and the messages
    (Conceal ink-muted #f #f) (SpecialKey ink-muted #f #f) (MsgArea ink #f #f) (ModeMsg ink #f bold)
    (MoreMsg terraverde #f bold) (Question terraverde #f bold) (QuickFixLine #f surface-sunken bold)
    (Folded ink-muted surface-raised #f) (FoldColumn ink-muted #f #f) (EndOfBuffer syn-paren #f #f)
    (LspInlayHint ink-muted surface-raised italic) (LspReferenceText #f surface-sunken #f)
    (LspReferenceRead #f surface-sunken #f) (LspReferenceWrite #f surface-sunken bold)
    (DiagnosticOk terraverde #f #f) (DiagnosticUnnecessary ink-muted #f italic)
    ;; plugins that bring colours made for dark grounds
    (GitSignsAdd terraverde #f #f) (GitSignsChange syn-special #f #f) (GitSignsDelete cinabro #f #f)
    (GitSignsStagedAdd terraverde #f #f) (GitSignsStagedChange syn-special #f #f) (GitSignsStagedChangedelete syn-special #f #f)
    (GitSignsStagedDelete cinabro #f #f) (GitSignsStagedTopdelete cinabro #f #f) (GitSignsStagedUntracked terraverde #f #f)
    (NeotestPassed terraverde #f #f) (NeotestFailed cinabro #f bold) (NeotestRunning syn-special #f #f)
    (NeotestSkipped ink-muted #f #f) (NeotestWatching syn-special #f #f) (NeotestMarked syn-keyword #f bold)
    (NeotestTarget cinabro #f #f) (NeotestAdapterName syn-keyword #f bold) (NeotestNamespace ink #f #f)
    (NeotestDir ink #f #f) (NeotestFile ink #f #f) (NeotestIndent syn-paren #f #f) (NeotestExpandMarker syn-paren #f #f)
    (NeotestWinSelect on-primary primary bold)
    (AvanteTitle on-primary primary bold) (AvanteSubtitle on-primary primary #f) (AvanteThirdTitle ink surface-sunken #f)
    (AvanteReversedTitle ink surface-raised bold) (AvanteReversedSubtitle ink-muted surface-raised #f)
    (AvanteReversedThirdTitle ink-muted #f #f) (AvanteSidebarWinSeparator syn-paren surface-raised #f)
    (AvanteSidebarWinHorizontalSeparator syn-paren surface-raised #f)
    (AvanteTaskCompleted terraverde #f #f) (AvanteTaskFailed cinabro #f #f) (AvanteTaskRunning syn-special #f #f)
    (AvanteThinking syn-special #f italic)))

;; treesitter and lsp captures, by link
(define nvim-links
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
(define gitsigns-links
  (for*/list ([k '("Add" "Change" "Changedelete" "Delete" "Topdelete" "Untracked")] [v '("Cul" "Nr" "Ln")])
    (list (string->symbol (string-append "GitSignsStaged" k v)) (string->symbol (string-append "GitSignsStaged" k)))))

(define (ocra-nvim)
  (define (palette theme)
    (string-join (for/list ([c colors])
                   (format "  [~s] = ~s," (symbol->string (car c)) (theme c)))
                 "\n"))
  (define (spec g)
    (define (part k v) (and v (format "~a = p[~s]" k (symbol->string v))))
    (string-join (filter values (list (part "fg" (second g)) (part "bg" (third g))
                                      (and (fourth g) (format "~a = true" (fourth g)))))
                 ", "))
  (string-append
   "-- Ocra for Neovim, generated by bottega/ocra: Nero when background=dark, Ocra when light.\n"
   "local palettes = {\n light = {\n" (palette second) "\n },\n dark = {\n" (palette third) "\n },\n}\n"
   "vim.cmd('hi clear')\nif vim.fn.exists('syntax_on') == 1 then vim.cmd('syntax reset') end\n"
   "vim.g.colors_name = 'ocra'\nlocal p = palettes[vim.o.background] or palettes.dark\n"
   "vim.g.ocra = p  -- for the plugins that take colours, not groups (lualine)\n"
   "local set = function(g, s) vim.api.nvim_set_hl(0, g, s) end\n"
   (string-append* (for/list ([g nvim-groups]) (format "set(~s, { ~a })\n" (symbol->string (car g)) (spec g))))
   (string-append* (for/list ([l (append nvim-links gitsigns-links)]) (format "set(~s, { link = ~s })\n" (symbol->string (car l)) (symbol->string (cadr l)))))
   (format "local ansi = { light = { ~a },\n               dark = { ~a } }\n" (lua-list (ansi-of second)) (lua-list (ansi-of third)))
   "for i, c in ipairs(ansi[vim.o.background] or ansi.dark) do vim.g['terminal_color_' .. (i - 1)] = c end\n"))

;; --- Claude Code: a custom theme, ~/.claude/themes/ocra.json, chosen with "theme": "custom:ocra" ---
;; Light on the light base: muted ochre, nero for text. Dark on the dark base: ochre in the dark, the
;; pastel for text. Diff lines are tints of terraverde and cinabro over the ground (ink reads 7:1 or
;; more on each). Keys the theme leaves out keep the base's colour. (key light dark)
(define claude-overrides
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

(define (ocra-claude theme)
  (string-append
   (format "{\n  \"name\": ~s,\n  \"base\": ~s,\n  \"overrides\": {\n"
           (theme-name theme) (if (light? theme) "light" "dark"))
   (string-join (for/list ([o claude-overrides]) (format "    ~s: ~s" (symbol->string (car o)) (theme o))) ",\n")
   "\n  }\n}\n"))

(module+ main
  (define what (vector-ref (current-command-line-arguments) 0))
  (display (case what
             [("css") (ocra-css)] [("tailwind") (ocra-tailwind)] [("nvim") (ocra-nvim)]
             [("wezterm") (ocra-wezterm third)] [("wezterm-light") (ocra-wezterm second)]
             [("ghostty") (ocra-ghostty third)] [("ghostty-light") (ocra-ghostty second)]
             [("tmux") (ocra-tmux third)] [("tmux-light") (ocra-tmux second)]
             [("osc") (ocra-osc third)] [("osc-light") (ocra-osc second)]
             [("claude") (ocra-claude second)] [("claude-dark") (ocra-claude third)]
             [else (error 'ocra "css, tailwind, nvim, wezterm[-light], ghostty[-light], tmux[-light], osc[-light] or claude[-dark], not ~a" what)])))

;; Contrast is measured, not judged by eye (WCAG relative luminance).
(module+ test
  (require rackunit)
  (define (lum h)
    (define (ch i) (let ([x (/ (string->number (substring h i (+ i 2)) 16) 255.)])
                     (if (<= x 0.03928) (/ x 12.92) (expt (/ (+ x 0.055) 1.055) 2.4))))
    (+ (* 0.2126 (ch 1)) (* 0.7152 (ch 3)) (* 0.0722 (ch 5))))
  (define (ratio a b) (let ([a (lum a)] [b (lum b)]) (/ (+ (max a b) 0.05) (+ (min a b) 0.05))))
  (define grounds '(surface surface-raised surface-sunken))
  (define texts '(ink ink-muted focus cinabro terraverde syn-keyword syn-value syn-apply syn-type
                  syn-special syn-member syn-comment syn-paren))
  (for* ([theme (list second third)] [t texts] [g grounds])
    (check-true (>= (ratio (color t theme) (color g theme)) 4.5) (format "~a on ~a" t g)))
  (for ([theme (list second third)])
    (check-true (>= (ratio (color 'on-primary theme) (color 'primary theme)) 4.5) "on-primary")
    (check-true (>= (ratio (color 'ink theme) (color 'selection theme)) 4.5) "ink on selection")
    (check-true (>= (ratio (color 'ink theme) (color 'search theme)) 4.5) "ink on search")
    (for ([t '(ink ink-muted syn-apply)]) (check-true (>= (ratio (color t theme) (color 'surface-lead theme)) 4.5) (format "~a on surface-lead" t)))
    (check-true (>= (ratio (color 'ink theme) (color 'surface-lead-strong theme)) 4.5) "ink on surface-lead-strong")
    ;; ANSI 1..15 on the ground: black is the ground by convention on the dark theme
    (for ([h (cdr (ansi-of theme))] [i (in-naturals 1)])
      (check-true (>= (ratio h (color 'surface theme)) 4.5) (format "ansi ~a" i))))
  ;; Claude: the text keys on the ground and on the message backgrounds and diff lines
  (for* ([theme (list second third)]
         [bg '(clawd_background userMessageBackground diffAdded diffRemoved diffAddedWord diffRemovedWord)])
    (define (k key) (theme (assq key claude-overrides)))
    (check-true (>= (ratio (k 'text) (k bg)) 4.5) (format "claude text on ~a" bg))))
