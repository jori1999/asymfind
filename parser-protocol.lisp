;;;; src/parser-protocol.lisp — generic parser protocol
;;;;
;;;; Any backend (regex, Tree-Sitter, …) implements two generics:
;;;;   PARSE-FILE   — scan a file and return a list of SOURCE-SYMBOLs
;;;;   PARSE-STRING — scan a string (useful for tests)
;;;;
;;;; Backends are selected by specialising on a parser object.  The
;;;; system ships with REGEX-PARSER; a future Tree-Sitter backend only
;;;; needs to provide its own class and methods.

(in-package #:asymfind/parser-protocol)

;;; ── Source symbol record ─────────────────────────────────────────────────

(defstruct (source-symbol (:constructor %make-source-symbol))
  "A single extracted symbol.

Fields
------
NAME       — the symbol string (e.g. \"my_function\")
KIND       — keyword (:function :variable :class :type :import :call)
FILE       — namestring of the source file
LINE       — 1-based line number (0 = unknown)
LANGUAGE   — normalised language name string"
  (name     ""  :type string  :read-only t)
  (kind     :unknown :type keyword :read-only t)
  (file     ""  :type string  :read-only t)
  (line     0   :type (integer 0) :read-only t)
  (language ""  :type string  :read-only t))

(defun make-source-symbol (&key name kind file (line 0) language)
  "Construct a SOURCE-SYMBOL, normalising NAME to a string."
  (%make-source-symbol
   :name     (string name)
   :kind     kind
   :file     (namestring file)
   :line     line
   :language (string language)))

(defun source-symbol-key (sym)
  "Return a deduplication key — a list (name file line kind)."
  (list (source-symbol-name     sym)
        (source-symbol-file     sym)
        (source-symbol-line     sym)
        (source-symbol-kind     sym)))

;;; ── Parser protocol ──────────────────────────────────────────────────────

(defgeneric parse-file (parser pathname language-name)
  (:documentation
   "Scan PATHNAME using PARSER and return a (possibly empty) list of SOURCE-SYMBOLs.

LANGUAGE-NAME is the normalised string name of the language.
Signals FILE-SCAN-ERROR (with a SKIP restart) on I/O or parse failure;
signals PATTERN-COMPILATION-FAILURE (with SKIP and USE-VALUE restarts)
if a regex cannot be compiled."))

(defgeneric parse-string (parser source-string language-name &key filename)
  (:documentation
   "Scan SOURCE-STRING as if it were a file named FILENAME.
Returns a list of SOURCE-SYMBOLs.  Useful for unit tests."))
