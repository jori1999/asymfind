;;;; src/database.lisp — in-memory symbol database
;;;;
;;;; A DATABASE holds:
;;;;   SYMBOLS       — hash-table keyed by dedup-key  -> SOURCE-SYMBOL
;;;;   CALLS         — hash-table caller-name         -> list of callee names
;;;;   DEPENDENCIES  — hash-table file                -> list of imported files
;;;;
;;;; All insertions deduplicate: the same (name file line kind) tuple is
;;;; stored only once regardless of how many times it is offered.

(in-package #:asymfind/database)

;;; ── Database structure ───────────────────────────────────────────────────

(defstruct (database (:constructor %make-database))
  "Container for all extracted symbols and graph edges.

Slots
-----
SYMBOLS      — hash-table dedup-key -> SOURCE-SYMBOL
CALLS        — hash-table caller-name(string) -> list of callee-name(string)
CALLERS      — hash-table callee-name -> list of caller-name (reverse index)
DEPENDENCIES — hash-table file(string) -> list of import-target(string)
DEPENDENTS   — hash-table import-target -> list of file (reverse index)"
  (symbols      (make-hash-table :test #'equal) :type hash-table)
  (calls        (make-hash-table :test #'equal) :type hash-table)
  (callers      (make-hash-table :test #'equal) :type hash-table)
  (dependencies (make-hash-table :test #'equal) :type hash-table)
  (dependents   (make-hash-table :test #'equal) :type hash-table))

(defun make-database ()
  "Return a fresh, empty DATABASE."
  (%make-database))

;;; ── Symbol insertion ─────────────────────────────────────────────────────

(defun db-add-symbol (db sym)
  "Add SYM (a SOURCE-SYMBOL) to DB, silently ignoring exact duplicates.

Returns T if the symbol was new, NIL if it was already present."
  (let ((key (asymfind/parser-protocol:source-symbol-key sym)))
    (unless (gethash key (database-symbols db))
      (setf (gethash key (database-symbols db)) sym)
      ;; Maintain call / dependency edges derived from :call and :import kinds
      (case (asymfind/parser-protocol:source-symbol-kind sym)
        (:call
         (let ((caller-file (asymfind/parser-protocol:source-symbol-file sym))
               (callee-name (asymfind/parser-protocol:source-symbol-name sym)))
           (pushnew callee-name
                    (gethash caller-file (database-calls db) '())
                    :test #'equal)
           (pushnew caller-file
                    (gethash callee-name (database-callers db) '())
                    :test #'equal)))
        (:import
         (let ((src-file  (asymfind/parser-protocol:source-symbol-file sym))
               (dep-target (asymfind/parser-protocol:source-symbol-name sym)))
           (pushnew dep-target
                    (gethash src-file (database-dependencies db) '())
                    :test #'equal)
           (pushnew src-file
                    (gethash dep-target (database-dependents db) '())
                    :test #'equal))))
      t)))

(defun db-add-symbols (db sym-list)
  "Add all SOURCE-SYMBOLs in SYM-LIST to DB.  Returns the count of new symbols."
  (loop for s in sym-list count (db-add-symbol db s)))

;;; ── Queries ──────────────────────────────────────────────────────────────

(defun db-lookup (db name &key kind file)
  "Return a list of SOURCE-SYMBOLs matching NAME.

Optional keyword filters:
  KIND — keyword  (:function :class …)
  FILE — string   (exact filename)"
  (loop for sym being the hash-values of (database-symbols db)
        when (and (string= name (asymfind/parser-protocol:source-symbol-name sym))
                  (or (null kind)
                      (eq kind (asymfind/parser-protocol:source-symbol-kind sym)))
                  (or (null file)
                      (string= file (asymfind/parser-protocol:source-symbol-file sym))))
          collect sym))

(defun db-symbols (db)
  "Return a list of all SOURCE-SYMBOLs in DB."
  (loop for v being the hash-values of (database-symbols db) collect v))

(defun db-symbols-by-kind (db kind)
  "Return all SOURCE-SYMBOLs in DB whose kind is KIND."
  (loop for v being the hash-values of (database-symbols db)
        when (eq kind (asymfind/parser-protocol:source-symbol-kind v))
          collect v))

(defun db-symbols-by-file (db file)
  "Return all SOURCE-SYMBOLs in DB belonging to FILE (exact namestring match)."
  (loop for v being the hash-values of (database-symbols db)
        when (string= file (asymfind/parser-protocol:source-symbol-file v))
          collect v))

(defun db-size (db)
  "Return the number of distinct symbols in DB."
  (hash-table-count (database-symbols db)))

(defun db-clear (db)
  "Remove all data from DB in place.  Returns DB."
  (clrhash (database-symbols      db))
  (clrhash (database-calls        db))
  (clrhash (database-callers      db))
  (clrhash (database-dependencies db))
  (clrhash (database-dependents   db))
  db)

;;; ── Call graph accessors ─────────────────────────────────────────────────

(defun db-add-call (db caller-name callee-name)
  "Record a direct call from CALLER-NAME to CALLEE-NAME."
  (pushnew callee-name (gethash caller-name (database-calls   db) '()) :test #'equal)
  (pushnew caller-name (gethash callee-name (database-callers db) '()) :test #'equal))

(defun db-calls (db caller-name)
  "Return the list of callee names called by CALLER-NAME."
  (gethash caller-name (database-calls db) '()))

(defun db-callers (db callee-name)
  "Return the list of caller names that call CALLEE-NAME."
  (gethash callee-name (database-callers db) '()))

;;; ── Dependency graph accessors ───────────────────────────────────────────

(defun db-add-dependency (db source-file imported-target)
  "Record that SOURCE-FILE depends on IMPORTED-TARGET."
  (pushnew imported-target
           (gethash source-file (database-dependencies db) '())
           :test #'equal)
  (pushnew source-file
           (gethash imported-target (database-dependents db) '())
           :test #'equal))

(defun db-dependencies (db source-file)
  "Return the list of import targets that SOURCE-FILE depends on."
  (gethash source-file (database-dependencies db) '()))

(defun db-dependents (db import-target)
  "Return the list of files that depend on IMPORT-TARGET."
  (gethash import-target (database-dependents db) '()))
