;;;; src/conditions.lisp — asymfind condition hierarchy
;;;;
;;;; Every condition carries enough context for a restart handler to
;;;; make a sensible recovery decision.  Three canonical restarts are
;;;; established throughout the codebase:
;;;;
;;;;   SKIP       — ignore the offending item and continue
;;;;   USE-VALUE  — substitute a caller-supplied value and continue
;;;;   ABORT      — propagate as an ordinary error
;;;;
;;;; A broken pattern NEVER crashes the whole scan; the worst case is
;;;; that one language definition contributes no symbols.

(in-package #:asymfind/conditions)

;;; ── Root ─────────────────────────────────────────────────────────────────

(define-condition asymfind-error (error)
  ()
  (:documentation "Root condition for all asymfind errors."))

;;; ── Language registry ────────────────────────────────────────────────────

(define-condition unknown-language (asymfind-error)
  ((unknown-language-name :initarg :language-name
                          :reader  unknown-language-name
                          :documentation "The name (string or keyword) that was not found."))
  (:report (lambda (c s)
             (format s "Unknown language: ~S.  Use LIST-LANGUAGES to see what is registered."
                     (unknown-language-name c))))
  (:documentation
   "Signalled when a language name is looked up but not found in the registry.
Restarts available: USE-VALUE (substitute a known language), SKIP."))

(define-condition circular-inheritance (asymfind-error)
  ((cycle-path :initarg :cycle-path
               :reader  cycle-path
               :documentation "List of language names forming the cycle."))
  (:report (lambda (c s)
             (format s "Circular inheritance detected: ~{~A~^ -> ~}."
                     (cycle-path c))))
  (:documentation
   "Signalled when the language inheritance graph contains a cycle.
Restarts available: SKIP (skip this language definition), ABORT."))

;;; ── Pattern compilation ──────────────────────────────────────────────────

(define-condition pattern-compilation-failure (asymfind-error)
  ((pattern-string :initarg :pattern-string
                   :reader  pattern-string
                   :documentation "The raw regex string that failed to compile.")
   (pattern-error  :initarg :pattern-error
                   :reader  pattern-error
                   :documentation "The underlying cl-ppcre or other error."))
  (:report (lambda (c s)
             (format s "Failed to compile pattern ~S: ~A"
                     (pattern-string c)
                     (pattern-error c))))
  (:documentation
   "Signalled when cl-ppcre cannot compile a regex from a language definition.
Restarts available: SKIP (omit this pattern), USE-VALUE (supply a pre-compiled
scanner), ABORT."))

;;; ── File scanning ────────────────────────────────────────────────────────

(define-condition file-scan-error (asymfind-error)
  ((offending-file :initarg :offending-file
                   :reader  offending-file
                   :documentation "Pathname of the file that caused the error.")
   (inner-error    :initarg :inner-error
                   :reader  inner-error
                   :documentation "The original condition."))
  (:report (lambda (c s)
             (format s "Error scanning ~A: ~A"
                     (offending-file c)
                     (inner-error c))))
  (:documentation
   "Signalled when an I/O or parse error occurs while scanning a source file.
Restarts available: SKIP (skip this file and continue), ABORT."))

;;; ── Persistence ──────────────────────────────────────────────────────────

(define-condition database-persistence-error (asymfind-error)
  ((offending-file :initarg :offending-file
                   :reader  offending-file
                   :documentation "Pathname involved in the persistence operation.")
   (inner-error    :initarg :inner-error
                   :reader  inner-error
                   :documentation "The original condition."))
  (:report (lambda (c s)
             (format s "Database persistence error on ~A: ~A"
                     (offending-file c)
                     (inner-error c))))
  (:documentation
   "Signalled when saving or loading the symbol database fails."))

;;; ── Utility macros ───────────────────────────────────────────────────────

(defmacro with-skip-restart (description &body body)
  "Wrap BODY in a SKIP restart labelled DESCRIPTION.
The restart returns NIL when invoked."
  `(restart-case (progn ,@body)
     (skip ()
       :report (lambda (s) (format s "Skip ~A and continue." ,description))
       nil)))

(defmacro with-use-value-restart (description &body body)
  "Wrap BODY in a USE-VALUE restart labelled DESCRIPTION.
The restart returns whatever value the handler supplies."
  (let ((val (gensym "VAL")))
    `(restart-case (progn ,@body)
       (use-value (,val)
         :report (lambda (s) (format s "Supply a replacement for ~A." ,description))
         ,val))))
