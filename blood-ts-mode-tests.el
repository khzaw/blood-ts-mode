;;; blood-ts-mode-tests.el --- ERT tests for blood-ts-mode -*- lexical-binding: t; -*-

;;; Commentary:

;; Unit tests for `blood-ts-mode' covering Tree-sitter font-lock,
;; indentation, Imenu, defun names, syntax propertization, and
;; compilation error matching.

;;; Code:

(require 'cl-lib)
(require 'compile)
(require 'ert)
(require 'project)
(require 'treesit)
(require 'blood-ts-mode)

(defun blood-ts-mode-tests--require-grammar ()
  "Skip the current test if the `blood' Tree-sitter grammar is unavailable."
  (unless (treesit-ready-p 'blood t)
    (ert-skip "Blood Tree-sitter grammar (ABI 15+) not available")))

(defun blood-ts-mode-tests--face-at (substr)
  "Return the text property `face' at the start of SUBSTR in the current buffer."
  (save-excursion
    (goto-char (point-min))
    (should (search-forward substr nil t))
    (get-text-property (match-beginning 0) 'face)))

(defun blood-ts-mode-tests--reindent (source)
  "Return SOURCE after re-indenting all of it in `blood-ts-mode'."
  (with-temp-buffer
    (insert source)
    (blood-ts-mode)
    (let ((inhibit-message t))
      (indent-region (point-min) (point-max)))
    (buffer-substring-no-properties (point-min) (point-max))))

(defun blood-ts-mode-tests--should-indent (expected)
  "Check that EXPECTED is stable and is recovered from flush-left input."
  (should (equal (blood-ts-mode-tests--reindent expected) expected))
  (should (equal (blood-ts-mode-tests--reindent
                  (replace-regexp-in-string "^ +" "" expected))
                 expected)))

(ert-deftest blood-ts-mode-font-lock-test ()
  (blood-ts-mode-tests--require-grammar)
  (let ((treesit-font-lock-level 4))
    (with-temp-buffer
      (insert "/// Doc comment\n"
            "// Line comment\n"
            "namespace app.core\n"
            "@sealed\n"
            "@derive(Copy)\n"
            "@#deadbeef\n"
            "pub linear struct Point<T> {\n"
            "    pub x: buf<T>,\n"
            "    y: u64 = 42,\n"
            "}\n"
            "pub fn Point.new(x: u64) -> Point<u64>\n"
            "    needs { std.sys.Fs }\n"
            "    fails { NotFound }\n"
            "{\n"
            "    let s = \"hi $name (${user.age + 1})\\n$$\"\n"
            "    let v = .Some(x)\n"
            "    let n = s.len()\n"
            "    let a = self.count\n"
            "    Point { x, y: n }\n"
            "}\n"
            "pub fn helper() -> u64 { 0 }\n"
            "pub layer AuditLog.Silent: AuditLog {}\n")
    (blood-ts-mode)
    (font-lock-ensure)
    (should (eq (blood-ts-mode-tests--face-at "/// Doc comment") 'font-lock-doc-face))
    (should (eq (blood-ts-mode-tests--face-at "// Line comment") 'font-lock-comment-face))
    (should (eq (blood-ts-mode-tests--face-at "namespace") 'font-lock-keyword-face))
    (should (eq (blood-ts-mode-tests--face-at "@sealed") 'font-lock-preprocessor-face))
    (should (eq (blood-ts-mode-tests--face-at "@derive") 'font-lock-preprocessor-face))
    (should (eq (blood-ts-mode-tests--face-at "@#deadbeef") 'font-lock-preprocessor-face))
    (should (eq (blood-ts-mode-tests--face-at "linear") 'font-lock-keyword-face))
    (should (eq (blood-ts-mode-tests--face-at "buf") 'font-lock-builtin-face))
    (should (eq (blood-ts-mode-tests--face-at "u64") 'font-lock-type-face))
    (should (eq (blood-ts-mode-tests--face-at "42") 'font-lock-number-face))
    (should (eq (blood-ts-mode-tests--face-at "Point.new") 'font-lock-type-face))
    (should (eq (blood-ts-mode-tests--face-at "new(x:") 'font-lock-function-name-face))
    (should (eq (blood-ts-mode-tests--face-at "helper()") 'font-lock-function-name-face))
    (should (eq (blood-ts-mode-tests--face-at "AuditLog.Silent") 'font-lock-type-face))
    (should (eq (blood-ts-mode-tests--face-at "Silent:") 'font-lock-type-face))
    (should (eq (blood-ts-mode-tests--face-at "needs") 'font-lock-keyword-face))
    (should (eq (blood-ts-mode-tests--face-at "fails") 'font-lock-keyword-face))
    (should (eq (blood-ts-mode-tests--face-at "\"hi ") 'font-lock-string-face))
    (should (eq (blood-ts-mode-tests--face-at "$name") 'font-lock-variable-use-face))
    (should (eq (blood-ts-mode-tests--face-at "${") 'font-lock-misc-punctuation-face))
    (should (eq (blood-ts-mode-tests--face-at "1})") 'font-lock-number-face))
    (should (eq (blood-ts-mode-tests--face-at "\\n") 'font-lock-escape-face))
    (should (eq (blood-ts-mode-tests--face-at "$$") 'font-lock-escape-face))
    (should (eq (blood-ts-mode-tests--face-at ".Some") 'font-lock-constant-face))
    (should (eq (blood-ts-mode-tests--face-at "len()") 'font-lock-function-call-face))
    (should (eq (blood-ts-mode-tests--face-at "self.count") 'font-lock-builtin-face))
    (should (eq (blood-ts-mode-tests--face-at "count") 'font-lock-property-use-face)))))

(ert-deftest blood-ts-mode-indent-test ()
  (blood-ts-mode-tests--require-grammar)
  (let ((expected
         (concat
          "pub struct Point {\n"
          "    pub x: u64,\n"
          "    pub y: u64,\n"
          "}\n"
          "\n"
          "pub enum Color {\n"
          "    Red,\n"
          "    Rgb(u8, u8, u8),\n"
          "}\n"
          "\n"
          "pub fn demo(\n"
          "    a: u64,\n"
          "    b: u64,\n"
          ") -> u64\n"
          "    needs { std.sys.Fs }\n"
          "    fails { NotFound }\n"
          "{\n"
          "    provide { std.sys.Host } {\n"
          "        if a > b {\n"
          "            match a {\n"
          "                0 => 1,\n"
          "                _ => a,\n"
          "            }\n"
          "        } else {\n"
          "            try {\n"
          "                b\n"
          "            } catch {\n"
          "                _ => 0,\n"
          "            }\n"
          "        }\n"
          "    }\n"
          "}\n")))
    (with-temp-buffer
      (insert (replace-regexp-in-string "^ +" "" expected))
      (blood-ts-mode)
      (indent-region (point-min) (point-max))
      (should (equal (buffer-string) expected)))))

(ert-deftest blood-ts-mode-attribute-indent-test ()
  "Declarations align with the attributes that precede them."
  (blood-ts-mode-tests--require-grammar)
  (dolist (decl '("pub struct Pt {\n    x: u64,\n}\n"
                  "pub enum Event {\n    Tick,\n}\n"
                  "pub fn f() -> u64 {\n    0\n}\n"
                  "pub const MAX: u64 = 3\n"
                  "pub trait T {\n    fn f() -> u64\n}\n"
                  "impl Show for Pt {\n    fn f() -> u64 {\n        0\n    }\n}\n"
                  "pub service S {\n    fn f() -> u64\n}\n"
                  "pub layer L: S {\n    fn f() -> u64 = 0\n}\n"))
    (dolist (attrs '("@derive(Eq)\n"
                     "@#deadbeef\n"
                     "@repr(C, nopad) @derive(Eq)\n"
                     "@derive(\n    Eq,\n    Ord,\n)\n"
                     "@derive(Eq)\n// Comment.\n@foo\n/// Doc.\n"))
      (blood-ts-mode-tests--should-indent (concat attrs decl))))
  (blood-ts-mode-tests--should-indent
   (concat "@derive(Eq)\n"
           "pub struct Pt {\n"
           "    @foo\n"
           "    x: u64,\n"
           "    @foo\n"
           "    // Comment.\n"
           "    pub y: u64,\n"
           "}\n"
           "\n"
           "pub enum Event {\n"
           "    @foo\n"
           "    Tick,\n"
           "    @foo\n"
           "    Note {\n"
           "        tag: str,\n"
           "    },\n"
           "}\n")))

(ert-deftest blood-ts-mode-attribute-newline-indent-test ()
  "A new line after an attribute is not indented."
  (blood-ts-mode-tests--require-grammar)
  (with-temp-buffer
    (insert "@derive(Eq)\npub struct Pt {\n    x: u64,\n}\n")
    (blood-ts-mode)
    (goto-char (point-min))
    (end-of-line)
    (newline-and-indent)
    (should (= (current-column) 0))))

(ert-deftest blood-ts-mode-own-line-brace-indent-test ()
  "An opening brace on its own line aligns with its construct."
  (blood-ts-mode-tests--require-grammar)
  (blood-ts-mode-tests--should-indent
   (concat "@derive(Eq)\n"
           "pub struct Pt\n"
           "{\n"
           "    x: u64,\n"
           "}\n"
           "\n"
           "impl Show for Pt {\n"
           "    fn show(\n"
           "        p: Pt,\n"
           "    ) -> str\n"
           "        needs { std.sys.Fs }\n"
           "    {\n"
           "        if a\n"
           "        {\n"
           "            \"ok\"\n"
           "        }\n"
           "    }\n"
           "}\n")))

(ert-deftest blood-ts-mode-multiline-header-indent-test ()
  "A body is indented from the start of its construct, not from its brace."
  (blood-ts-mode-tests--require-grammar)
  (blood-ts-mode-tests--should-indent
   (concat "fn f()\n"
           "    needs { std.sys.Fs } {\n"
           "    if a\n"
           "        && b {\n"
           "        c()\n"
           "    } else if d\n"
           "        || e {\n"
           "        g()\n"
           "    } else {\n"
           "        h()\n"
           "    }\n"
           "    while a\n"
           "        && b {\n"
           "        c()\n"
           "    }\n"
           "    xs.each { x =>\n"
           "        y(x)\n"
           "    }\n"
           "}\n")))

(ert-deftest blood-ts-mode-multiline-list-indent-test ()
  "Type parameters, loop state and map entries are indented."
  (blood-ts-mode-tests--require-grammar)
  (blood-ts-mode-tests--should-indent
   (concat "pub struct Foo<\n"
           "    A,\n"
           "    B,\n"
           "> {\n"
           "    a: A,\n"
           "}\n"
           "\n"
           "fn f() {\n"
           "    let e = Map.new<\n"
           "        str,\n"
           "        u64,\n"
           "    >()\n"
           "    let m = [\n"
           "        \"a\": 1,\n"
           "        // Comment.\n"
           "        \"b\": 2,\n"
           "        \"c\": 3,\n"
           "    ]\n"
           "    loop (\n"
           "        i: u64 = 0,\n"
           "        acc: u64 = 0,\n"
           "    ) {\n"
           "        break\n"
           "    }\n"
           "}\n")))

(ert-deftest blood-ts-mode-manifest-test ()
  (blood-ts-mode-tests--require-grammar)
  (let ((expected (concat "Package {\n"
                          "    name: \"demo\",\n"
                          "    version: \"0.1.0\",\n"
                          "}\n")))
    (let ((treesit-font-lock-level 4))
      (with-temp-buffer
        (insert (replace-regexp-in-string "^ +" "" expected))
        (blood-ts-mode)
        (font-lock-ensure)
        (indent-region (point-min) (point-max))
        (should (equal (buffer-string) expected))
        (should (eq (blood-ts-mode-tests--face-at "Package") 'font-lock-type-face))
        (should (eq (blood-ts-mode-tests--face-at "name:") 'font-lock-property-use-face))))))

(ert-deftest blood-ts-mode-block-string-indent-preserved-test ()
  (blood-ts-mode-tests--require-grammar)
  (let ((src (concat "pub fn msg() -> str {\n"
                     "    \"\"\"\n"
                     "  keep two spaces\n"
                     "        keep eight spaces\n"
                     "    \"\"\"\n"
                     "}\n")))
    (with-temp-buffer
      (insert src)
      (blood-ts-mode)
      (indent-region (point-min) (point-max))
      (should (equal (buffer-string) src)))))

(ert-deftest blood-ts-mode-plain-string-indent-preserved-test ()
  "Re-indenting must not change the contents of a multi-line string."
  (blood-ts-mode-tests--require-grammar)
  (dolist (src '("pub fn multi() -> str {\n    \"line1\n  line2\n\nline3\"\n}\n"
                 "pub fn multi(n: str) -> str {\n    \"a\n$n b\n  ${n} c\n \\t d\n\"\n}\n"))
    (should (equal (blood-ts-mode-tests--reindent src) src))))

(ert-deftest blood-ts-mode-imenu-and-defun-name-test ()
  (blood-ts-mode-tests--require-grammar)
  (with-temp-buffer
    (insert "namespace app.core\n"
            "pub struct Point<T> { pub x: T }\n"
            "pub fn Point.new(x: u64) -> Point<u64> { Point { x } }\n"
            "impl Show for Point<u64> { fn show(p: Point<u64>) -> str { \"ok\" } }\n"
            "service Clock { fn now() -> u64 }\n"
            "layer LiveClock: Clock { fn now() -> u64 = 0 }\n"
            "bundle Default = { Clock }\n"
            "test \"creates point\" { assert true }\n")
    (blood-ts-mode)
    (let ((index (funcall imenu-create-index-function)))
      (should (assoc "Point.new" (cdr (assoc "Function" index))))
      (should (assoc "Point" (cdr (assoc "Struct" index))))
      (should (assoc "Show for Point<u64>" (cdr (assoc "Impl" index))))
      (should (assoc "Clock" (cdr (assoc "Service" index))))
      (should (assoc "LiveClock" (cdr (assoc "Layer" index))))
      (should (assoc "Default" (cdr (assoc "Bundle" index))))
      (should (assoc "creates point" (cdr (assoc "Test" index))))
      (should (assoc "app.core" (cdr (assoc "Namespace" index)))))
    (goto-char (point-min))
    (search-forward "assert true")
    (should (equal (blood-ts-mode--enclosing-test-name) "creates point"))))

(ert-deftest blood-ts-mode-syntax-propertize-raw-string-test ()
  (with-temp-buffer
    (insert "let s = r#\"has \"quote\" and \\\"#\nlet x = 1\n")
    (set-syntax-table blood-ts-mode-syntax-table)
    (setq-local syntax-propertize-function #'blood-ts-mode--syntax-propertize)
    (syntax-propertize (point-max))
    (goto-char (point-min))
    (search-forward "let x")
    ;; After the raw string closes, point must no longer be inside a string.
    (should-not (nth 3 (syntax-ppss)))))

(defun blood-ts-mode-tests--string-state (source chunk)
  "Return whether each position of SOURCE is inside a string, as a list.
Propertize CHUNK characters at a time, or all at once if CHUNK is nil."
  (with-temp-buffer
    (insert source)
    (set-syntax-table blood-ts-mode-syntax-table)
    (setq-local syntax-propertize-function #'blood-ts-mode--syntax-propertize)
    (let ((syntax-propertize-chunk-size (or chunk (point-max)))
          (pos (point-min))
          (state nil))
      (when chunk
        (while (< (setq pos (+ pos chunk)) (point-max))
          (syntax-propertize pos)))
      (syntax-propertize (point-max))
      (setq pos (point-min))
      (while (<= pos (point-max))
        (push (and (nth 3 (syntax-ppss pos)) t) state)
        (setq pos (1+ pos)))
      (nreverse state))))

(ert-deftest blood-ts-mode-syntax-propertize-literals-test ()
  "Each literal is one string, however the buffer is split into chunks."
  (dolist (literal '("\"r\""
                     "\"press r\""
                     "\"http://x\""
                     "\"it's $$${n} \\\" q\""
                     "\"a ${h(\"b\")} c\""
                     "\"a ${h(\"r\", '}', '\"', r#\"}\"\"#)} c\""
                     "\"a ${xs.map { x => \"${x}\" }} c\""
                     "\"one\n// two\nthree\""
                     "r\"\\\""
                     "r\"\""
                     "r#\"\"\"#"
                     "r#\"\"\"foo\"#"
                     "r##\"\"\"hello\"\"\" + \"# more\"##"
                     "r#\"one\n\"two\"\nthree\"#"
                     "\"\"\"\none \"two\n it's \\\n\"\"\""
                     "b\"\\\"r\""
                     "'\"'"
                     "'\\''"))
    ;; The surrounding strings catch state that leaks out of LITERAL.
    (let* ((before "fn f() { g(\"http://x\", ")
           (after ", \"z\") } // it's \"r\"\nfn g() {}\n")
           (source (concat before literal after))
           (whole (blood-ts-mode-tests--string-state source nil))
           (start (+ (length before) (string-match "[\"']" literal)))
           ;; The hashes that close a raw string are outside its quotes.
           (end (+ (length before)
                   (length (string-trim-right literal "#+"))))
           (next (+ (length before) (length literal))))
      (ert-info ((format "literal: %s" literal))
        (should-not (nth start whole))
        (dotimes (i (- end start 1))
          (should (nth (+ start 1 i) whole)))
        (should-not (nth end whole))
        (should-not (nth (+ next 2) whole))
        (should (nth (+ next 3) whole))
        (should-not (car (last whole)))
        (dolist (chunk '(1 7 20))
          (should (equal (blood-ts-mode-tests--string-state source chunk)
                         whole)))))))

(ert-deftest blood-ts-mode-syntax-propertize-long-string-test ()
  "Strings longer than a propertize chunk do not leak, even when edited."
  (dolist (quotes '(("r#\"" . "\"#") ("\"\"\"" . "\"\"\"") ("\"" . "\"")))
    (with-temp-buffer
      (insert "fn f() -> str {\n" (car quotes) "\n")
      (dotimes (_ 200)
        (insert "some text line\n"))
      (insert (cdr quotes) "\n}\nfn g() { \"a\" }\n")
      (set-syntax-table blood-ts-mode-syntax-table)
      (setq-local syntax-propertize-function #'blood-ts-mode--syntax-propertize)
      (dolist (edit '(nil t))
        (when edit
          (goto-char 700)
          (insert "x"))
        (dolist (pos '(300 700 1400))
          (should (nth 3 (syntax-ppss pos))))
        (goto-char (point-min))
        (search-forward "fn g")
        (should-not (nth 3 (syntax-ppss (point))))
        (search-forward "\"a")
        (should (nth 3 (syntax-ppss (point))))))))

(defun blood-ts-mode-tests--compilation-messages (output)
  "Return the (TYPE FILE LINE COLUMN) messages found in compiler OUTPUT."
  (with-temp-buffer
    (insert output)
    (let ((inhibit-message t))
      (compilation-mode))
    (compilation--ensure-parse (point-max))
    (let ((pos (point-min))
          (messages nil))
      (while (< pos (point-max))
        (let ((message (get-text-property pos 'compilation-message)))
          (when (and message (not (eq message (caar messages))))
            (let ((loc (compilation--message->loc message)))
              (push (list message
                          (pcase (compilation--message->type message)
                            (0 'info) (1 'warning) (2 'error))
                          (caar (compilation--loc->file-struct loc))
                          (compilation--loc->line loc)
                          (compilation--loc->col loc))
                    messages))))
        (setq pos (1+ pos)))
      (mapcar #'cdr (nreverse messages)))))

(ert-deftest blood-ts-mode-compilation-regexp-test ()
  "Each diagnostic printed by Blood 0.0.28 is exactly one error."
  (dolist
      (case
       '(("[check] rejected type_mismatch: expected `u64` (demo.f) at bad.blood:4:5 (expr 0)
 --> bad.blood:4:5
  |
4 |     \"x\"
error: 1 definition(s) refused\n"
          (error "bad.blood" 4 5) (info "bad.blood" 4 5))
         ("[load] rejected unbound_name: nope (sub/bad.blood) at sub/bad.blood:7:37\n"
          (error "sub/bad.blood" 7 37))
         ("[access] rejected use_after_move: use of `v` (demo:demo.bad.f) at bad.blood:6:14 (expr 7)
 --> bad.blood:6:14
  |
6 |     eat(move v)
 at bad.blood:5:14 (expr 5): `v` moved here
 --> bad.blood:5:14\n"
          (error "bad.blood" 6 14) (info "bad.blood" 6 14)
          (info "bad.blood" 5 14) (info "bad.blood" 5 14))
         ("  fail cases=1: blood failure: assert failed in demo:demo.t.fails here (t_tests.blood:9)\n"
          (error "t_tests.blood" 9 nil))
         ("  fail cases=1: blood trap: bounds_check in demo:demo.l.boom at l.blood:6: index 9\n"
          (error "l.blood" 6 nil))
         ("   ╭╴main.blood:15:23 ╶────── type_mismatch\n"
          (error "main.blood" 15 23))
         ("t_tests.blood:3:1: advice lint[unmarked_copy] (demo.t.P): `struct` holds values\n"
          (error "t_tests.blood" 3 1))))
    (should (equal (blood-ts-mode-tests--compilation-messages (car case))
                   (cdr case)))))

(defmacro blood-ts-mode-tests--with-files (files &rest body)
  "Run BODY in a new temporary directory that holds FILES.
A name that ends in a slash is created as a directory."
  (declare (indent 1))
  `(let* ((temporary-file-directory (file-truename temporary-file-directory))
          (default-directory
           (file-name-as-directory (make-temp-file "blood-ts-mode" t))))
     (unwind-protect
         (progn
           (dolist (file ,files)
             (make-directory (or (file-name-directory file) ".") t)
             (unless (directory-name-p file)
               (write-region "" nil file nil 'quiet)))
           ,@body)
       (delete-directory default-directory t))))

(ert-deftest blood-ts-mode-project-root-test ()
  "`project.el' and the CLI commands agree on the project root."
  (dolist (extra '(nil (".git/")))
    (blood-ts-mode-tests--with-files
        (append extra '("ws/workspace.blood" "ws/pkg/a/package.blood"
                        "ws/pkg/a/src/x.blood" "solo/package.blood"
                        "solo/src/x.blood" "other/x.txt"))
      (dolist (case '(("ws/pkg/a/src/" . "ws/")
                      ("ws/pkg/" . "ws/")
                      ("solo/src/" . "solo/")))
        (let ((dir (expand-file-name (car case)))
              (root (expand-file-name (cdr case))))
          (should (file-equal-p (blood-ts-mode-project-root dir) root))
          (should (file-equal-p (project-root (project-current nil dir)) root))))
      (should-not (blood-ts-mode-project-find (expand-file-name "other/"))))))

(defmacro blood-ts-mode-tests--with-commands (var &rest body)
  "Run BODY with `compile' recording (DIRECTORY . COMMAND) pairs in VAR."
  (declare (indent 1))
  `(let ((,var nil))
     (cl-letf (((symbol-function 'compile)
                (lambda (command &rest _)
                  (push (cons default-directory command) ,var))))
       ,@body)))

(ert-deftest blood-ts-mode-test-at-point-test ()
  "The enclosing test or function is passed as a literal target."
  (blood-ts-mode-tests--require-grammar)
  (dolist (case '(("fn P.make(x: u64) -> u64 { HERE }" . "P.make")
                  ("test \"plain\" { assert HERE }" . "plain")
                  ("test \"-dash\" { assert HERE }" . "-dash")
                  ("test \"say \\\"hi\\\" \\\\n $$5 \\u{e9}\" { assert HERE }"
                   . "say \"hi\" \\n $5 \u00e9")))
    (with-temp-buffer
      (insert (car case) "\n")
      (blood-ts-mode)
      (goto-char (point-min))
      (search-forward "HERE")
      (blood-ts-mode-tests--with-commands commands
        (blood-ts-mode-test-at-point)
        (should (equal (split-string-shell-command (cdar commands))
                       (list "blood" "test" "--" (cdr case))))))))

(ert-deftest blood-ts-mode-show-directory-test ()
  "`blood show' runs in the project of the buffer it is called from."
  (blood-ts-mode-tests--with-files '("a/package.blood" "a/src/x.blood"
                                     "b/package.blood" "b/x.blood")
    (let ((directories nil))
      (unwind-protect
          (cl-letf (((symbol-function 'call-process)
                     (lambda (&rest args)
                       (push (cons default-directory (nthcdr 4 args)) directories)
                       0)))
            (dolist (dir '("a/src/" "b/" "a/"))
              (let ((default-directory (expand-file-name dir)))
                (with-temp-buffer
                  (blood-ts-mode-show-at-point "P.make")
                  (with-current-buffer "*blood-show*"
                    (should (eq major-mode 'special-mode)))))))
        (when (get-buffer "*blood-show*")
          (kill-buffer "*blood-show*")))
      (should (equal (nreverse directories)
                     (mapcar (lambda (dir)
                               (list (expand-file-name dir)
                                     "show" "--sig" "--docs" "P.make"))
                             '("a/" "b/" "a/")))))))

(ert-deftest blood-ts-mode-guide-view-test ()
  "Guides use Markdown when available and stay read-only on refresh."
  (require 'markdown-mode nil t)
  (let ((name "*blood-guide: ert*"))
    (unwind-protect
        (cl-letf (((symbol-function 'call-process)
                   (lambda (_program _in _out _display &rest args)
                     (should (equal args '("guide" "ert")))
                     (insert "# Guide\n")
                     0)))
          (dolist (mode '(special-mode markdown-view-mode))
            (cl-letf (((symbol-function 'markdown-view-mode)
                       (when (eq mode 'markdown-view-mode)
                         (lambda ()
                           (text-mode)
                           (setq major-mode 'markdown-view-mode)
                           (read-only-mode 1)))))
              (blood-ts-mode-guide "ert")
              (with-current-buffer name
                (should (eq major-mode mode))
                (should buffer-read-only)
                (should-not (buffer-modified-p))
                (should (bobp))
                (should (equal (buffer-string) "# Guide\n"))))))
      (when (get-buffer name)
        (kill-buffer name)))))

(ert-deftest blood-ts-mode-path-at-point-test ()
  "The default for `blood show' is the dotted path up to point."
  (with-temp-buffer
    (set-syntax-table blood-ts-mode-syntax-table)
    (dolist (case '(("x = std.text.jo|in(a)" . "std.text.join")
                    ("x = std.te|xt.join(a)" . "std.text")
                    ("x = |std.text.join(a)" . "std")
                    ("x = std.text.join|(a)" . "std.text.join")
                    ("std.r#test.Temp|Dir" . "std.r#test.TempDir")
                    ("f(.So|me(x))" . "Some")
                    ("for i in a..b|b {" . "bb")
                    ("a + | b" . nil)))
      (erase-buffer)
      (insert (car case))
      (goto-char (point-min))
      (search-forward "|")
      (delete-char -1)
      (ert-info ((car case))
        (should (equal (blood-ts-mode--path-at-point) (cdr case)))))))

(ert-deftest blood-ts-mode-grammar-source-test ()
  "Installing the grammar respects a source configured by the user."
  (cl-letf* ((used nil)
             ((symbol-function 'treesit-library-abi-version) (lambda (&rest _) 15))
             ((symbol-function 'treesit-install-language-grammar)
              (lambda (lang &rest _)
                (setq used (assq lang treesit-language-source-alist)))))
    (let ((inhibit-message t)
          (blood-ts-mode--grammar-source nil))
      (let ((treesit-language-source-alist
             '((blood "https://example.invalid/fork" "v1.2.3"))))
        (blood-ts-mode-install-grammar)
        (should (equal used '(blood "https://example.invalid/fork" "v1.2.3"))))
      (let ((treesit-language-source-alist nil))
        (blood-ts-mode-install-grammar)
        (should (equal used (list 'blood blood-ts-mode-grammar-repository)))
        ;; The option still works when it is set after loading the package.
        (let ((blood-ts-mode-grammar-repository "https://example.invalid/later"))
          (blood-ts-mode-install-grammar)
          (should (equal used '(blood "https://example.invalid/later")))
          (should (= (length treesit-language-source-alist) 1)))))))

(ert-deftest blood-ts-mode-lsp-command-test ()
  "The language server uses the configured executable unless overridden."
  (require 'eglot)
  (let ((contact (cdr (assq 'blood-ts-mode eglot-server-programs)))
        (blood-ts-mode-executable "/opt/blood"))
    (should (functionp contact))
    (should (equal (funcall contact nil nil) '("/opt/blood" "lsp")))
    (let ((blood-ts-mode-lsp-command '("other" "--stdio")))
      (should (equal (funcall contact nil nil) '("other" "--stdio"))))))

(ert-deftest blood-ts-mode-guide-topics-test ()
  "Guide topics are read from `blood guide list --json' with a static fallback."
  (cl-letf (((symbol-function 'call-process)
             (lambda (_program _infile destination _display &rest args)
               (should (equal args '("guide" "list" "--json")))
               (when destination
                 (insert "{\"topics\":[{\"id\":\"overview\"},{\"id\":\"http\"}]}"))
               0)))
    (should (equal (blood-ts-mode--list-guide-topics) '("overview" "http"))))
  (cl-letf (((symbol-function 'call-process)
             (lambda (&rest _) 1)))
    (let ((topics (blood-ts-mode--list-guide-topics)))
      (should (equal topics blood-ts-mode--guide-topics))
      (should (member "resilience" topics))
      (should (member "http" topics))
      (should (member "telemetry" topics)))))

(provide 'blood-ts-mode-tests)
;;; blood-ts-mode-tests.el ends here
