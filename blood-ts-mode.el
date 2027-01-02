;;; blood-ts-mode.el --- Tree-sitter support for Blood -*- lexical-binding: t; -*-

;; Copyright (C) 2026 Kaung Htet

;; Author: Kaung Htet <kayhzaw@gmail.com>
;; Maintainer: Kaung Htet <kayhzaw@gmail.com>
;; Version: 0.1.0
;; Package-Requires: ((emacs "29.1"))
;; Keywords: languages, blood, tree-sitter
;; URL: https://github.com/khzaw/blood-ts-mode

;; This file is not part of GNU Emacs.

;; This program is free software: you can redistribute it and/or modify
;; it under the terms of the GNU General Public License as published by
;; the Free Software Foundation, either version 3 of the License, or
;; (at your option) any later version.

;; This program is distributed in the hope that it will be useful,
;; but WITHOUT ANY WARRANTY; without even the implied warranty of
;; MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
;; GNU General Public License for more details.

;; You should have received a copy of the GNU General Public License
;; along with this program.  If not, see <https://www.gnu.org/licenses/>.

;;; Commentary:

;; Major mode for the Blood programming language
;; (https://github.com/anomalyco/blood), powered by Emacs's built-in
;; Tree-sitter support (`treesit') and the official Blood grammar
;; (https://github.com/anomalyco/tree-sitter-blood).
;;
;; Features:
;; - 4-level Tree-sitter syntax highlighting including nested string
;;   interpolation (`$name', `${expr}'), escapes, raw and block strings,
;;   attributes (`@derive'), pins (`@#hash'), raw identifiers (`r#...'),
;;   and effect/contract clauses (`needs', `fails', `requires', `ensures').
;; - Tree-sitter indentation, Imenu, defun navigation, outline folding,
;;   and Emacs 30+ `treesit-thing-settings'.
;; - One-step grammar installation via `M-x blood-ts-mode-install-grammar'.
;; - Interactive Blood CLI commands (`check', `test', `lint', `build',
;;   `run', `show', `guide') with `compilation-mode' error navigation.
;; - Automatic `eglot' registration for `blood lsp' and `project.el'
;;   root detection for `workspace.blood' and `package.blood'.
;;
;; Requirements:
;; - Emacs 29.1+ built with Tree-sitter support (ABI 15+ for the
;;   official `tree-sitter-blood' grammar).
;; - A C compiler for `M-x blood-ts-mode-install-grammar'.
;; - Optional: `blood' CLI on `PATH' for LSP and interactive commands.

;;; Code:

(require 'compile)
(require 'prog-mode)
(require 'subr-x)
(require 'treesit)

(eval-when-compile
  (require 'rx))

(declare-function treesit-available-p "treesit.c")
(declare-function treesit-library-abi-version "treesit.c")
(declare-function treesit-parser-create "treesit.c")
(declare-function treesit-node-at "treesit")
(declare-function treesit-node-type "treesit.c")
(declare-function treesit-node-text "treesit")
(declare-function treesit-node-start "treesit.c")
(declare-function treesit-node-end "treesit.c")
(declare-function treesit-node-children "treesit")
(declare-function treesit-node-child "treesit.c")
(declare-function treesit-node-child-count "treesit.c")
(declare-function treesit-node-child-by-field-name "treesit.c")
(declare-function treesit-node-field-name-for-child "treesit.c")
(declare-function treesit-node-on "treesit")
(declare-function treesit-node-parent "treesit.c")
(declare-function treesit-node-prev-sibling "treesit.c")
(declare-function treesit-node-first-child-for-pos "treesit.c")
(declare-function treesit-parent-until "treesit")
(declare-function treesit-fontify-with-override "treesit")

(declare-function project-try-vc "project")

(defvar eglot-server-programs)
(defvar project-vc-extra-root-markers)

;;;; Customization

(defgroup blood-ts nil
  "Tree-sitter support for the Blood programming language."
  :group 'languages
  :prefix "blood-ts-mode-")

(defcustom blood-ts-mode-indent-offset 4
  "Number of spaces for each indentation step in `blood-ts-mode'."
  :type 'integer
  :safe #'integerp
  :group 'blood-ts)

(defcustom blood-ts-mode-executable "blood"
  "Path or name of the `blood' CLI executable."
  :type 'string
  :group 'blood-ts)

(defcustom blood-ts-mode-lsp-command nil
  "Command and arguments used to start the Blood language server.
If nil, run `blood-ts-mode-executable' with the argument \"lsp\"."
  :type '(choice (const :tag "Use `blood-ts-mode-executable'" nil)
                 (repeat :tag "Command and arguments" string))
  :group 'blood-ts)

(defcustom blood-ts-mode-grammar-repository
  "https://github.com/anomalyco/tree-sitter-blood"
  "Git repository URL for the official Blood Tree-sitter grammar."
  :type 'string
  :group 'blood-ts)

(defcustom blood-ts-mode-prettify-symbols-alist
  '(("->" . ?→)
    ("=>" . ?⇒)
    ("<=" . ?≤)
    (">=" . ?≥)
    ("!=" . ?≠)
    ("&&" . ?∧)
    ("||" . ?∨))
  "Default value for `prettify-symbols-alist' in `blood-ts-mode'."
  :type '(alist :key-type string :value-type character)
  :group 'blood-ts)

;;;; Grammar source registration

(defvar blood-ts-mode--grammar-source nil
  "The `treesit-language-source-alist' entry that this package registered.")

(defun blood-ts-mode--register-grammar-source ()
  "Register `blood-ts-mode-grammar-repository' as the source of the grammar.
Leave an entry that the user added, such as a fork or a pinned revision."
  (let ((entry (assq 'blood treesit-language-source-alist)))
    (when (or (null entry) (eq entry blood-ts-mode--grammar-source))
      (setq blood-ts-mode--grammar-source
            (list 'blood blood-ts-mode-grammar-repository))
      (setq treesit-language-source-alist
            (append (remq entry treesit-language-source-alist)
                    (list blood-ts-mode--grammar-source))))))

(blood-ts-mode--register-grammar-source)

;;;; Syntax table & propertization

(defvar blood-ts-mode-syntax-table
  (let ((table (make-syntax-table)))
    ;; Blood only supports `//' line comments and `///' doc comments (`/* */' is invalid).
    (modify-syntax-entry ?/   ". 12" table)
    (modify-syntax-entry ?\n  ">"    table)
    (modify-syntax-entry ?\^m ">"    table)
    ;; Operators and punctuation.
    (modify-syntax-entry ?+   "."    table)
    (modify-syntax-entry ?-   "."    table)
    (modify-syntax-entry ?=   "."    table)
    (modify-syntax-entry ?*   "."    table)
    (modify-syntax-entry ?%   "."    table)
    (modify-syntax-entry ?&   "."    table)
    (modify-syntax-entry ?|   "."    table)
    (modify-syntax-entry ?^   "."    table)
    (modify-syntax-entry ?!   "."    table)
    (modify-syntax-entry ?@   "."    table)
    (modify-syntax-entry ?~   "."    table)
    (modify-syntax-entry ?<   "."    table)
    (modify-syntax-entry ?>   "."    table)
    ;; Identifiers and string/char delimiters.
    (modify-syntax-entry ?_   "_"    table)
    (modify-syntax-entry ?\"  "\""   table)
    (modify-syntax-entry ?\'  "\""   table)
    (modify-syntax-entry ?\\  "\\"   table)
    table)
  "Syntax table for `blood-ts-mode'.")

(defconst blood-ts-mode--token-regexp
  (rx (or "//"
          (seq symbol-start "r" (group (* "#")) "\"")
          (group "\"\"\"")
          (group "\"")
          (seq "'" (+ (or (not (any "'\\\n")) (seq "\\" nonl))) "'")))
  "Regexp matching a comment opener, string opener, or character literal.
Group 1 is the hashes of a raw string, group 2 the opener of a block
string, and group 3 the opener of an ordinary string.")

(defun blood-ts-mode--put-syntax (start end syntax)
  "Give the text from START to END the syntax described by string SYNTAX."
  (put-text-property start end 'syntax-table (string-to-syntax syntax)))

(defun blood-ts-mode--neutralize (start end)
  "Make quotes and backslashes from START to END plain punctuation."
  (save-excursion
    (goto-char start)
    (while (re-search-forward "[\"'\\\\]" end t)
      (blood-ts-mode--put-syntax (1- (point)) (point) "."))))

(defun blood-ts-mode--propertize-verbatim (open close end)
  "Propertize a string whose first quote is at OPEN and that ends with CLOSE.
Point is after the opener.  Stop at END if the string goes on past it."
  (let* ((closed (search-forward close end t))
         (after (if closed (match-end 0) end))
         ;; The closing fence is the last quote of a block string's closer,
         ;; and the only quote of a raw string's.
         (fence (and closed
                     (if (equal close "\"\"\"")
                         (1- (match-end 0))
                       (match-beginning 0)))))
    (blood-ts-mode--put-syntax open (1+ open) "|")
    (blood-ts-mode--neutralize (1+ open) (or fence end))
    (when fence
      (blood-ts-mode--put-syntax fence (1+ fence) "|"))
    (goto-char after)))

(defun blood-ts-mode--skip-string (end)
  "Move over the rest of an ordinary string, or to END if it is unclosed.
Quotes nested in `${...}' are made punctuation so that the whole literal
is a single string to `syntax-ppss'."
  (let ((open t))
    (while (and open
                (re-search-forward "[\"\\\\]\\|\\$\\$\\|\\${" end 'move))
      (pcase (char-before)
        (?\" (setq open nil))
        (?\\ (goto-char (min end (1+ (point)))))
        (?\{ (let ((start (point)))
               (blood-ts-mode--skip-interpolation end)
               (blood-ts-mode--neutralize start (point))))))))

(defun blood-ts-mode--skip-interpolation (end)
  "Move past the brace closing a `${' interpolation, or to END."
  (let ((depth 1))
    (while (and (> depth 0)
                (re-search-forward
                 (concat "[{}]\\|" blood-ts-mode--token-regexp) end 'move))
      (pcase (char-after (match-beginning 0))
        (?\{ (setq depth (1+ depth)))
        (?\} (setq depth (1- depth)))
        (_ (blood-ts-mode--skip-token end))))))

(defun blood-ts-mode--skip-token (end)
  "Move over the token that `blood-ts-mode--token-regexp' just matched.
Propertize it if it is a string.  Do not move past END."
  (cond
   ((match-beginning 1)
    (blood-ts-mode--propertize-verbatim
     (1- (match-end 0)) (concat "\"" (match-string 1)) end))
   ((match-beginning 2)
    (blood-ts-mode--propertize-verbatim (match-beginning 2) "\"\"\"" end))
   ((match-beginning 3)
    (blood-ts-mode--skip-string end))
   ((eq (char-after (match-beginning 0)) ?/)
    (goto-char (min end (line-end-position))))))

(defun blood-ts-mode--syntax-propertize (start end)
  "Apply syntax properties to Blood strings between START and END."
  (goto-char start)
  ;; When START is inside a string, scan that string again from its opener.
  (let ((state (syntax-ppss start)))
    (when (nth 3 state)
      (goto-char (nth 8 state))
      (skip-chars-backward "#")
      (when (eq (char-before) ?r)
        (backward-char))))
  (while (re-search-forward blood-ts-mode--token-regexp end t)
    (blood-ts-mode--skip-token end)))

;;;; Tree-sitter font-lock

(defconst blood-ts-mode--keywords
  '("namespace" "struct" "enum" "const" "test" "prop" "trait" "impl"
    "type" "service" "shareable" "extern" "default" "layer" "bundle"
    "linear" "dyn" "requires" "ensures" "needs" "fails" "where"
    "let" "mut" "move" "view" "is" "as" "in" "from" "catch"
    "provide" "defer" "errdefer" "fn"
    "if" "else" "match" "loop" "while" "for" "continue" "return"
    "break" "try" "assert" "fail" "scope" "fork" "all" "race"
    "race_ok" "with_timeout")
  "Blood keyword tokens for `blood-ts-mode'.")

(defconst blood-ts-mode--operators
  '("+" "-" "*" "/" "%" "&" "|" "^" "!" "~"
    ".." "..=" "..." "->" "=>"
    "==" "!=" "<=" ">=" "<<" ">>" "&&" "||" "??"
    "+=" "-=" "*=" "/=" "%=" "&=" "|=" "^=" "<<=" ">>="
    "=" "<" ">" "?")
  "Blood operator tokens for `blood-ts-mode'.")

(defun blood-ts-mode--fontify-interpolation (node override start end &rest _)
  "Fontify the `${' and `}' delimiters of an `interpolation_expression' NODE.
Respects OVERRIDE, START, and END."
  (let ((nstart (treesit-node-start node))
        (nend (treesit-node-end node)))
    (when (<= (+ nstart 2) nend)
      (treesit-fontify-with-override
       nstart (+ nstart 2) 'font-lock-misc-punctuation-face override start end))
    (when (< nstart nend)
      (treesit-fontify-with-override
       (1- nend) nend 'font-lock-misc-punctuation-face override start end))))

(defun blood-ts-mode--font-lock-settings ()
  "Build `treesit-font-lock-rules' for `blood-ts-mode'."
  (treesit-font-lock-rules
   :language 'blood
   :feature 'comment
   '((doc_comment) @font-lock-doc-face
     (line_comment) @font-lock-comment-face
     (shebang) @font-lock-comment-face)

   :language 'blood
   :feature 'definition
   '(;; `field('name', $._bare_path)' repeats `name' on every dotted segment,
     ;; and a `name:' query only matches the first.  Anchor on the trailing
     ;; header node so `fn Type.method' highlights `method' as function-name
     ;; first, then the following rule colors prefix segments (`Type') as type.
     (fn_item
      [(identifier) (raw_identifier)] @font-lock-function-name-face
      :anchor
      [(type_parameters) (parameters)]))

   :language 'blood
   :feature 'definition
   '((fn_item [(identifier) (raw_identifier)] @font-lock-type-face)
     (struct_item [(identifier) (raw_identifier)] @font-lock-type-face)
     (enum_item [(identifier) (raw_identifier)] @font-lock-type-face)
     (trait_item [(identifier) (raw_identifier)] @font-lock-type-face)
     (type_item [(identifier) (raw_identifier)] @font-lock-type-face)
     (service_item [(identifier) (raw_identifier)] @font-lock-type-face)
     (layer_item [(identifier) (raw_identifier)] @font-lock-type-face)
     (bundle_item [(identifier) (raw_identifier)] @font-lock-type-face)
     (const_item [(identifier) (raw_identifier)] @font-lock-constant-face)
     (namespace_item [(identifier) (raw_identifier)] @font-lock-type-face))

   :language 'blood
   :feature 'keyword
   `((visibility) @font-lock-keyword-face
     (quote_open) @font-lock-keyword-face
     [,@blood-ts-mode--keywords] @font-lock-keyword-face)

   :language 'blood
   :feature 'string
   '(;; Fontify quotes and literal chunks individually so expressions
     ;; inside `${...}' retain full syntax highlighting.
     (string "\"" @font-lock-string-face)
     [(string_content)
      (string_dollar_raw)
      (raw_string)
      (block_string)
      (bytes_string)
      (c_string)
      (char)]
     @font-lock-string-face)

   :language 'blood
   :feature 'type
   '((scalar_type) @font-lock-type-face
     (self_type) @font-lock-type-face
     ((type_segment (identifier) @font-lock-builtin-face)
      (:match "\\`\\(?:simd\\|buf\\)\\'" @font-lock-builtin-face))
     (type_segment [(identifier) (raw_identifier)] @font-lock-type-face)
     (type_parameter name: [(identifier) (raw_identifier)] @font-lock-type-face)
     (manifest_item ["Package" "Workspace"] @font-lock-type-face)
     (construct_expr (path (path_segment name: [(identifier) (raw_identifier)] @font-lock-type-face)))
     (construct_expr (member_expr property: [(identifier) (raw_identifier)] @font-lock-type-face)))

   :language 'blood
   :feature 'escape-sequence
   '((escape_sequence) @font-lock-escape-face
     (string_dollar) @font-lock-escape-face)

   :language 'blood
   :feature 'attribute
   '((attribute "@" @font-lock-preprocessor-face)
     (attribute [(identifier) (raw_identifier)] @font-lock-preprocessor-face)
     (pin) @font-lock-preprocessor-face)

   :language 'blood
   :feature 'constant
   '((boolean) @font-lock-constant-face
     (variant name: [(identifier) (raw_identifier)] @font-lock-constant-face)
     (implicit_variant) @font-lock-constant-face)

   :language 'blood
   :feature 'number
   '((number) @font-lock-number-face)

   :language 'blood
   :feature 'function
   '((call_expr
      function: (primary (path (path_segment name: [(identifier) (raw_identifier)] @font-lock-function-call-face))))
     (call_expr
      function: (member_expr property: [(identifier) (raw_identifier)] @font-lock-function-call-face))
     (generic_call_expr
      function: (primary (path (path_segment name: [(identifier) (raw_identifier)] @font-lock-function-call-face))))
     (generic_call_expr
      function: (member_expr property: [(identifier) (raw_identifier)] @font-lock-function-call-face)))

   :language 'blood
   :feature 'property
   '((field name: [(identifier) (raw_identifier)] @font-lock-property-name-face)
     (field_initializer name: [(identifier) (raw_identifier)] @font-lock-property-use-face)
     (member_expr property: [(identifier) (raw_identifier)] @font-lock-property-use-face))

   :language 'blood
   :feature 'variable
   '((self) @font-lock-builtin-face
     (interpolation_name) @font-lock-variable-use-face
     (dollar_hole) @font-lock-variable-use-face
     (parameter name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (closure_parameter name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (block_params name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (loop_state name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (let_member name: [(identifier) (raw_identifier)] @font-lock-variable-name-face)
     (let_statement
      pattern: (primary (path (path_segment name: [(identifier) (raw_identifier)] @font-lock-variable-name-face))))
     (raw_identifier) @font-lock-variable-use-face)

   :language 'blood
   :feature 'operator
   `([,@blood-ts-mode--operators] @font-lock-operator-face)

   :language 'blood
   :feature 'bracket
   '(["(" ")" "[" "]" "{" "}"] @font-lock-bracket-face)

   :language 'blood
   :feature 'delimiter
   '(["," ";" ":" "::" "."] @font-lock-delimiter-face)

   :language 'blood
   :feature 'misc-punctuation
   '((interpolation_expression) @blood-ts-mode--fontify-interpolation)))

;;;; Tree-sitter indentation

(defun blood-ts-mode--inside-string-p (_node _parent bol)
  "Return non-nil if BOL is inside the text of a string literal.
Code inside a `${...}' interpolation does not count as string text."
  (let ((node (treesit-node-on bol bol)))
    (while (and node
                (not (and (member (treesit-node-type node)
                                  '("string" "raw_string" "block_string"
                                    "interpolation_expression"))
                          (< (treesit-node-start node) bol (treesit-node-end node)))))
      (setq node (treesit-node-parent node)))
    (and node
         (not (equal (treesit-node-type node) "interpolation_expression")))))

(defun blood-ts-mode--after-attribute-p (node parent bol)
  "Return non-nil if only attributes precede NODE within PARENT.
NODE is nil on an empty line, in which case BOL locates the line.
Attributes and pins are children of the declaration they annotate, so
the rest of its header would otherwise be indented like its body."
  (when parent
    (let ((prev (treesit-node-prev-sibling
                 (or node (treesit-node-first-child-for-pos parent bol))))
          (seen nil))
      (while (and prev
                  (pcase (treesit-node-type prev)
                    ((or "attribute" "pin") (setq seen t))
                    ((or "line_comment" "doc_comment") t)))
        (setq prev (treesit-node-prev-sibling prev)))
      (and seen (null prev)))))

(defconst blood-ts-mode--block-owner-regexp
  (rx bos
      (or "fn_item" "test_item" "if_expr" "while_expr" "for_expr" "loop_expr"
          "try_expr" "provide_expr" "scope_expr" "fork_expr" "with_timeout_expr")
      eos)
  "Regexp matching node types whose body is a `block' child.")

(defun blood-ts-mode--block-anchor (_node parent _bol)
  "Return the indentation of the first line of the owner of block PARENT.
The header of a construct can span lines, as in a multi-line `if'
condition, so the line holding the opening brace is not a safe anchor."
  (let ((owner (treesit-node-parent parent)))
    (save-excursion
      (goto-char (treesit-node-start
                  (if (and owner
                           (string-match-p blood-ts-mode--block-owner-regexp
                                           (treesit-node-type owner)))
                      owner
                    parent)))
      (back-to-indentation)
      (point))))

(defvar blood-ts-mode--indent-rules
  `((blood
     ((parent-is "\\`source_file\\'") column-0 0)
     ;; Never re-indent inside multiline strings.
     (blood-ts-mode--inside-string-p no-indent 0)
     ((node-is ,(rx bos (or "string_content" "block_string" "raw_string") eos)) no-indent 0)
     ;; A declaration aligns with the attributes above it.
     (blood-ts-mode--after-attribute-p parent 0)
     ;; An opening brace on its own line aligns with the construct it opens.
     ((node-is "\\`{\\'") parent-bol 0)
     ((and (node-is "\\`block\\'")
           (parent-is ,blood-ts-mode--block-owner-regexp))
      parent-bol 0)
     ;; Blocks are indented relative to the construct they belong to.
     ((and (parent-is "\\`block\\'") (node-is "\\`}\\'"))
      blood-ts-mode--block-anchor 0)
     ((parent-is "\\`block\\'")
      blood-ts-mode--block-anchor blood-ts-mode-indent-offset)
     ;; Closing brackets align with the line that opened their parent.
     ((node-is "\\`}\\'") parent-bol 0)
     ((node-is "\\`)\\'") parent-bol 0)
     ((node-is "\\`]\\'") parent-bol 0)
     ((and (node-is "\\`>\\'")
           (parent-is ,(rx bos (or "type_parameters" "type_arguments") eos)))
      parent-bol 0)
     ;; Map entries align with the first one, where their parent starts.
     ((parent-is "\\`map_literal\\'") parent 0)
     ;; `else' and `catch' align with the opening `if'/`for'/`let'/`try'.
     ((node-is "\\`else\\'") parent-bol 0)
     ((node-is "\\`catch\\'") parent-bol 0)
     ;; Function/effect/contract clauses.
     ((node-is ,(rx bos (or "needs_clause" "fails_clause" "where_clause"
                            "requires_clause" "ensures_clause" "from_clause")
                    eos))
      parent-bol blood-ts-mode-indent-offset)
     ;; Method chains starting with `.'.
     ((and (parent-is "\\`member_expr\\'") (node-is "\\`\\.\\'"))
      parent-bol blood-ts-mode-indent-offset)
     ;; Standard brace, bracket, and parenthesis containers.
     ((parent-is ,(rx bos
                      (or "struct_item"
                          "enum_item"
                          "trait_item"
                          "impl_item"
                          "service_item"
                          "layer_item"
                          "manifest_item"
                          "match_expr"
                          "catch_expr"
                          "try_expr"
                          "construct_expr"
                          "brace_list"
                          "list_expr"
                          "tuple_expr"
                          "parameters"
                          "type_parameters"
                          "type_arguments"
                          "call_expr"
                          "generic_call_expr"
                          "all_expr"
                          "race_expr"
                          "loop_expr"
                          "provide_expr"
                          "attribute"
                          "variant")
                      eos))
      parent-bol blood-ts-mode-indent-offset)
     ;; Match / catch arm bodies spanning multiple lines.
     ((parent-is ,(rx bos (or "match_arm" "catch_arm") eos))
      parent-bol blood-ts-mode-indent-offset)
     ;; Multiline statements and assignments.
     ((parent-is ,(rx bos (or "let_statement" "const_item" "assignment_expr" "binary_expr") eos))
      parent-bol blood-ts-mode-indent-offset)
     ;; Empty lines inside containers.
     (no-node parent-bol blood-ts-mode-indent-offset)))
  "Tree-sitter indentation rules for `blood-ts-mode'.")

;;;; Defun navigation & Imenu

(defconst blood-ts-mode--defun-type-regexp
  (rx bos
      (or "fn_item"
          "struct_item"
          "enum_item"
          "trait_item"
          "impl_item"
          "type_item"
          "const_item"
          "service_item"
          "layer_item"
          "bundle_item"
          "test_item"
          "namespace_item")
      eos)
  "Regexp matching Tree-sitter node types treated as defuns in Blood.")

(defun blood-ts-mode--dotted-field-name (node field)
  "Extract the full text spanning all children of NODE with FIELD name.
This preserves dotted Blood item names such as `Point.new'."
  (let ((count (treesit-node-child-count node))
        (first nil)
        (last nil))
    (dotimes (i count)
      (when (equal (treesit-node-field-name-for-child node i) field)
        (let ((child (treesit-node-child node i)))
          (unless first (setq first child))
          (setq last child))))
    (when (and first last)
      (buffer-substring-no-properties (treesit-node-start first)
                                      (treesit-node-end last)))))

(defun blood-ts-mode--defun-name (node)
  "Return a human-readable defun name for Tree-sitter NODE."
  (pcase (treesit-node-type node)
    ((or "fn_item" "struct_item" "enum_item" "trait_item" "type_item"
         "const_item" "service_item" "layer_item" "bundle_item")
     (blood-ts-mode--dotted-field-name node "name"))
    ("impl_item"
     (let ((trait (treesit-node-child-by-field-name node "trait"))
           (type (treesit-node-child-by-field-name node "type")))
       (cond
        ((and trait type)
         (format "%s for %s"
                 (treesit-node-text trait t)
                 (treesit-node-text type t)))
        (trait (treesit-node-text trait t))
        (type (treesit-node-text type t)))))
    ("test_item"
     (when-let* ((name-node (treesit-node-child-by-field-name node "name")))
       (string-trim (treesit-node-text name-node t) "\"" "\"")))
    ("namespace_item"
     (let ((children (treesit-node-children node t)))
       (when children
         (buffer-substring-no-properties
          (treesit-node-start (car children))
          (treesit-node-end (car (last children)))))))))

(defvar blood-ts-mode--imenu-settings
  '(("Function" "\\`fn_item\\'" nil nil)
    ("Struct" "\\`struct_item\\'" nil nil)
    ("Enum" "\\`enum_item\\'" nil nil)
    ("Trait" "\\`trait_item\\'" nil nil)
    ("Impl" "\\`impl_item\\'" nil nil)
    ("Service" "\\`service_item\\'" nil nil)
    ("Layer" "\\`layer_item\\'" nil nil)
    ("Bundle" "\\`bundle_item\\'" nil nil)
    ("Type" "\\`type_item\\'" nil nil)
    ("Const" "\\`const_item\\'" nil nil)
    ("Test" "\\`test_item\\'" nil nil)
    ("Namespace" "\\`namespace_item\\'" nil nil))
  "Imenu configuration for `blood-ts-mode'.")

;;;; Project root & Compilation integration

(defun blood-ts-mode--manifest-root (dir)
  "Return the Blood workspace, or else the package, enclosing DIR.
Return nil if DIR is in neither."
  (or (locate-dominating-file dir "workspace.blood")
      (locate-dominating-file dir "package.blood")))

(defun blood-ts-mode-project-root (&optional dir)
  "Find the enclosing Blood project root starting from DIR.
Checks `workspace.blood' before `package.blood', then `.git',
matching `blood lsp' root resolution."
  (let ((base (or dir default-directory)))
    (or (blood-ts-mode--manifest-root base)
        (locate-dominating-file base ".git")
        base)))

(defun blood-ts-mode-project-find (dir)
  "Return the `project.el' project for the Blood workspace or package of DIR.
Listing both manifests in `project-vc-extra-root-markers' instead would
make each package of a workspace its own project, with its own language
server, because `project.el' stops at the nearest marker."
  (when-let* ((root (blood-ts-mode--manifest-root dir)))
    (let ((project-vc-extra-root-markers '("workspace.blood" "package.blood")))
      (project-try-vc (expand-file-name root)))))

(defvar blood-ts-mode--compilation-error-regexp-alist
  '(;; "[check] rejected ... at FILE:LINE:COL (expr 0)", "blood trap: ... at
    ;; FILE:LINE: ..." and "assert failed in ... (FILE:LINE)".  A line that
    ;; starts with " at" is a note about the preceding error.
    (blood-at
     "\\(?:^\\( at \\)\\| at \\|(\\)\\([^:\n ()]+\\.blood\\):\\([0-9]+\\)\\(?::\\([0-9]+\\)\\)?"
     2 3 4 (nil . 1))
    ;; The source excerpt repeats the location above it, so it is only
    ;; informational; otherwise `next-error' would stop at each error twice.
    (blood-compact
     "^[ \t]*-->[ \t]+\\([^:\n]+\\):\\([0-9]+\\):\\([0-9]+\\)"
     1 2 3 0)
    (blood-pretty
     "^[ \t]*╭╴\\([^:\n]+\\):\\([0-9]+\\):\\([0-9]+\\)"
     1 2 3))
  "Compilation error regexps for Blood compiler diagnostics.")

(with-eval-after-load 'compile
  (dolist (entry blood-ts-mode--compilation-error-regexp-alist)
    (add-to-list 'compilation-error-regexp-alist-alist entry)
    (add-to-list 'compilation-error-regexp-alist (car entry))))

(with-eval-after-load 'project
  (add-hook 'project-find-functions #'blood-ts-mode-project-find))

;;;; Interactive Blood CLI commands

(defun blood-ts-mode--compile (args)
  "Run `blood' with ARGS in the Blood project root using `compile'."
  (let* ((default-directory (blood-ts-mode-project-root))
         (cmd (mapconcat #'shell-quote-argument
                         (cons blood-ts-mode-executable args)
                         " ")))
    (compile cmd)))

(defun blood-ts-mode-check ()
  "Run `blood check' in the current Blood project."
  (interactive)
  (blood-ts-mode--compile '("check")))

(defun blood-ts-mode-test (&optional extra-args)
  "Run `blood test' in the current Blood project.
With a prefix argument, prompt for EXTRA-ARGS."
  (interactive
   (when current-prefix-arg
     (list (split-string-and-unquote (read-string "blood test args: ")))))
  (blood-ts-mode--compile (cons "test" extra-args)))

(defun blood-ts-mode-test-file ()
  "Run `blood test' targeting the current buffer's file."
  (interactive)
  (unless buffer-file-name
    (user-error "Current buffer is not visiting a file"))
  (let* ((root (blood-ts-mode-project-root))
         (rel (file-relative-name buffer-file-name root)))
    (blood-ts-mode--compile (list "test" rel))))

(defun blood-ts-mode--unescape-1 (escape)
  "Return the text that ESCAPE, one Blood escape sequence or `$$', stands for."
  (save-match-data
    (if (string-match "\\`\\\\[xu]{?\\+?\\([[:xdigit:]]+\\)" escape)
        (string (string-to-number (match-string 1 escape) 16))
      (pcase (aref escape 1)
        (?n "\n")
        (?t "\t")
        (?r "\r")
        (?0 "\0")
        (char (string char))))))

(defun blood-ts-mode--unescape (text)
  "Return TEXT, the source of a Blood string, with its escapes decoded."
  (replace-regexp-in-string
   (rx (or "$$"
           (seq "\\" (or (seq "x" (= 2 xdigit))
                         (seq "u{" (? "+") (+ xdigit) "}")
                         anychar))))
   #'blood-ts-mode--unescape-1 text t t))

(defun blood-ts-mode--enclosing-test-name ()
  "Return the name of the enclosing Blood `test'/`prop' or `fn' at point.
Escapes in a test name are decoded, as `blood test' expects."
  (when-let* ((node (treesit-node-at (point)))
              (item (treesit-parent-until
                     node
                     (lambda (n)
                       (member (treesit-node-type n) '("test_item" "fn_item")))
                     t))
              (name (blood-ts-mode--defun-name item)))
    (if (equal (treesit-node-type item) "test_item")
        (blood-ts-mode--unescape name)
      name)))

(defun blood-ts-mode-test-at-point ()
  "Run the test at point, or each test reaching the function at point."
  (interactive)
  (let ((name (blood-ts-mode--enclosing-test-name)))
    (unless name
      (user-error "No enclosing Blood test or function found at point"))
    ;; `-k' only matches test names; a target can also be a function.
    (blood-ts-mode--compile (list "test" "--" name))))

(defun blood-ts-mode-lint ()
  "Run `blood lint' in the current Blood project."
  (interactive)
  (blood-ts-mode--compile '("lint")))

(defun blood-ts-mode-build ()
  "Run `blood build' in the current Blood project."
  (interactive)
  (blood-ts-mode--compile '("build")))

(defun blood-ts-mode-run ()
  "Run `blood run' in the current Blood project."
  (interactive)
  (blood-ts-mode--compile '("run")))

(defun blood-ts-mode--display-output (name directory mode &rest args)
  "Run `blood' with ARGS in DIRECTORY and display the output in NAME using MODE."
  (let ((program blood-ts-mode-executable)
        (directory (file-name-as-directory (expand-file-name directory)))
        (buf (get-buffer-create name)))
    (with-current-buffer buf
      ;; `default-directory' is local to each buffer, so binding it in the
      ;; calling buffer would have no effect here.
      (setq default-directory directory)
      (let ((inhibit-read-only t))
        (erase-buffer)
        (apply #'call-process program nil t nil args)
        (goto-char (point-min))
        (set-buffer-modified-p nil)
        (funcall mode)))
    (display-buffer buf)))

(defun blood-ts-mode--path-at-point ()
  "Return the dotted path at point, up to the segment that point is on.
In `std.text.join', this is `std.text' with point on `text'."
  (save-excursion
    (let* ((case-fold-search t)
           (segment "\\(?:r#\\)?[a-z_][a-z0-9_]*")
           (path (concat "\\_<" segment "\\(?:\\." segment "\\)*"))
           (origin (point))
           (eol (line-end-position))
           (found nil))
      (beginning-of-line)
      (while (and (not found)
                  (re-search-forward path eol t)
                  (<= (match-beginning 0) origin))
        (when (<= origin (match-end 0))
          (let ((beg (match-beginning 0))
                (end (match-end 0)))
            (goto-char origin)
            (setq found (buffer-substring-no-properties
                         beg (if (search-forward "." end t) (1- (point)) end))))))
      found)))

(defun blood-ts-mode-show-at-point (symbol)
  "Display `blood show --sig --docs' for SYMBOL (defaults to path at point)."
  (interactive
   (let ((default (blood-ts-mode--path-at-point)))
     (list (read-string
            (if default
                (format "blood show (default %s): " default)
              "blood show: ")
            nil nil default))))
  (when (string-empty-p symbol)
    (user-error "No symbol specified"))
  (blood-ts-mode--display-output "*blood-show*" (blood-ts-mode-project-root)
                                 #'special-mode "show" "--sig" "--docs" symbol))

(defconst blood-ts-mode--guide-topics
  '("overview" "std" "language" "ownership" "effects" "bytes"
    "packages" "concurrency" "resilience" "http" "telemetry"
    "testing" "ui" "perf" "ffi" "style" "naming" "traps" "upgrading")
  "Fallback list of `blood guide' topics.")

(defun blood-ts-mode--list-guide-topics ()
  "Return available `blood guide' topics, querying the CLI when possible."
  (or (ignore-errors
        (with-temp-buffer
          (when (zerop (call-process blood-ts-mode-executable nil t nil
                                     "guide" "list" "--json"))
            (goto-char (point-min))
            (let* ((data (json-parse-buffer :object-type 'alist :array-type 'list))
                   (topics (alist-get 'topics data)))
              (delq nil (mapcar (lambda (item) (alist-get 'id item)) topics))))))
      blood-ts-mode--guide-topics))

(defun blood-ts-mode-guide (topic)
  "Display `blood guide TOPIC' using `markdown-view-mode' when available.
Fall back to `special-mode' without the optional `markdown-mode' package."
  (interactive
   (list (completing-read "Blood guide topic: "
                          (blood-ts-mode--list-guide-topics)
                          nil nil nil nil "overview")))
  (require 'markdown-mode nil t)
  (blood-ts-mode--display-output (format "*blood-guide: %s*" topic)
                                 default-directory
                                 (if (fboundp 'markdown-view-mode)
                                     #'markdown-view-mode
                                   #'special-mode)
                                 "guide" topic))

;;;; Grammar installation

;;;###autoload
(defun blood-ts-mode-install-grammar ()
  "Install the Blood Tree-sitter grammar (`tree-sitter-blood').
Use the `blood' entry of `treesit-language-source-alist' if you added
one, and `blood-ts-mode-grammar-repository' otherwise.
Requires Emacs 29.1+ built with Tree-sitter (ABI 15+) and a C compiler."
  (interactive)
  (unless (treesit-available-p)
    (user-error "This Emacs was not built with Tree-sitter support"))
  (when (and (fboundp 'treesit-library-abi-version)
             (< (treesit-library-abi-version) 15))
    (user-error "Blood's Tree-sitter grammar requires ABI 15, but this Emacs supports up to ABI %d"
                (treesit-library-abi-version)))
  (blood-ts-mode--register-grammar-source)
  (treesit-install-language-grammar 'blood)
  (when (and (derived-mode-p 'blood-ts-mode)
             (treesit-ready-p 'blood t))
    (blood-ts-mode))
  (message "Installed Tree-sitter grammar for Blood."))

;;;; Major mode definition

(defvar-keymap blood-ts-mode-map
  :doc "Keymap for `blood-ts-mode'."
  "C-c C-c" #'blood-ts-mode-check
  "C-c C-t" #'blood-ts-mode-test
  "C-c C-f" #'blood-ts-mode-test-file
  "C-c C-p" #'blood-ts-mode-test-at-point
  "C-c C-l" #'blood-ts-mode-lint
  "C-c C-b" #'blood-ts-mode-build
  "C-c C-r" #'blood-ts-mode-run
  "C-c C-d" #'blood-ts-mode-show-at-point
  "C-c C-g" #'blood-ts-mode-guide)

;;;###autoload
(define-derived-mode blood-ts-mode prog-mode "Blood"
  "Major mode for editing Blood source files, powered by Tree-sitter.

Requires Emacs 29.1+ with Tree-sitter (ABI 15+) and the official
`tree-sitter-blood' grammar installed.  Run
`\\[blood-ts-mode-install-grammar]' to compile and install the grammar."
  :syntax-table blood-ts-mode-syntax-table
  :group 'blood-ts
  ;; Comments (`//' and `///' only; Blood refuses `/* */').
  (setq-local comment-start "// ")
  (setq-local comment-end "")
  (setq-local comment-start-skip "//+\\s-*")
  (setq-local comment-use-syntax t)
  (setq-local comment-multi-line nil)
  (setq-local parse-sexp-ignore-comments t)
  (setq-local adaptive-fill-regexp "[ \t]*///?[ \t]*")
  (setq-local syntax-propertize-function #'blood-ts-mode--syntax-propertize)
  ;; Indentation & electric characters.
  (setq-local indent-tabs-mode nil)
  (setq-local tab-width blood-ts-mode-indent-offset)
  (setq-local electric-indent-chars
              (append '(?\{ ?\} ?\( ?\) ?\[ ?\] ?\n) electric-indent-chars))
  (setq-local prettify-symbols-alist blood-ts-mode-prettify-symbols-alist)

  (if (not (treesit-ready-p 'blood))
      (message "Blood Tree-sitter grammar not available; run M-x blood-ts-mode-install-grammar")
    (treesit-parser-create 'blood)
    ;; Font-lock
    (setq-local treesit-font-lock-settings (blood-ts-mode--font-lock-settings))
    (setq-local treesit-font-lock-feature-list
                '((comment definition)
                  (keyword string type)
                  (attribute constant escape-sequence function number property variable)
                  (bracket delimiter operator misc-punctuation)))
    ;; Indentation
    (setq-local treesit-simple-indent-rules blood-ts-mode--indent-rules)
    ;; Navigation, Imenu & Outline
    (setq-local treesit-defun-type-regexp blood-ts-mode--defun-type-regexp)
    (setq-local treesit-defun-name-function #'blood-ts-mode--defun-name)
    (setq-local treesit-simple-imenu-settings blood-ts-mode--imenu-settings)
    (setq-local treesit-outline-predicate blood-ts-mode--defun-type-regexp)
    ;; Emacs 30+ structural navigation things.
    (when (boundp 'treesit-thing-settings)
      (setq-local treesit-thing-settings
                  `((blood
                     (sexp (not ,(rx bos (or "{" "}" "[" "]" "(" ")" "," ";") eos)))
                     (list ,(rx bos
                                (or "block" "parameters" "type_parameters" "type_arguments"
                                    "list_expr" "tuple_expr" "brace_list" "construct_expr"
                                    "match_expr" "struct_item" "enum_item" "trait_item"
                                    "impl_item" "service_item" "layer_item" "manifest_item")
                                eos))
                     (sentence ,(rx bos (or "statement" "let_statement" "defer_statement"
                                            "match_arm" "catch_arm" "field" "variant")
                                    eos))
                     (text ,(rx bos (or "line_comment" "doc_comment" "string"
                                        "raw_string" "block_string")
                                eos))))))
    (treesit-major-mode-setup)))

;;;; Language Server (Eglot) integration

(defun blood-ts-mode--lsp-contact (&rest _)
  "Return the command line of the Blood language server."
  (or blood-ts-mode-lsp-command
      (list blood-ts-mode-executable "lsp")))

(with-eval-after-load 'eglot
  (add-to-list 'eglot-server-programs
               '(blood-ts-mode . blood-ts-mode--lsp-contact)))

;;;; Auto-mode registration

;;;###autoload
(when (treesit-available-p)
  (add-to-list 'auto-mode-alist '("\\.blood\\'" . blood-ts-mode)))

(provide 'blood-ts-mode)
;;; blood-ts-mode.el ends here
