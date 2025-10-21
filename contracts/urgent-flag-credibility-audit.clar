;; Urgent Flag Credibility Audit Contract
;; Measures inverse correlation between red flags and actual urgency
;; Analyzes email urgency markers against actual importance outcomes

;; ===== CONSTANTS =====
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u200))
(define-constant ERR-INVALID-EMAIL (err u201))
(define-constant ERR-INVALID-FLAG (err u202))
(define-constant ERR-AUDIT-NOT-FOUND (err u203))
(define-constant ERR-INVALID-OUTCOME (err u204))
(define-constant ERR-ALREADY-AUDITED (err u205))
(define-constant ERR-INVALID-SCORE (err u206))
(define-constant ERR-PATTERN-NOT-FOUND (err u207))

;; Credibility score thresholds
(define-constant HIGH-CREDIBILITY-THRESHOLD u80)
(define-constant MEDIUM-CREDIBILITY-THRESHOLD u50)
(define-constant LOW-CREDIBILITY-THRESHOLD u20)
(define-constant MAX-FLAG-LENGTH u50)
(define-constant MIN-AUDIT-SAMPLES u10)

;; Urgency level mappings
(define-constant URGENCY-CRITICAL u100)
(define-constant URGENCY-HIGH u80)
(define-constant URGENCY-MEDIUM u60)
(define-constant URGENCY-LOW u40)
(define-constant URGENCY-NONE u0)

;; ===== DATA MAPS AND VARS =====

;; Track urgency flag patterns and their outcomes
(define-map urgency-audits
    { email-id: (string-ascii 100), audit-id: uint }
    {
        user-email: (string-ascii 100),
        urgency-flag: (string-ascii 50),
        claimed-urgency: uint, ;; 0-100 scale
        actual-importance: uint, ;; 0-100 scale determined post-action
        response-time: uint, ;; blocks until action taken
        action-taken: (string-ascii 30), ;; "replied", "ignored", "deleted", "forwarded"
        audit-date: uint,
        is-resolved: bool
    }
)

;; Flag pattern analysis
(define-map flag-patterns
    (string-ascii 50) ;; urgency-flag
    {
        total-uses: uint,
        total-actual-urgent: uint, ;; cases where actual importance >= 70
        total-false-positives: uint, ;; claimed urgent but actually not
        average-credibility: uint, ;; percentage * 100
        pattern-category: (string-ascii 30), ;; "excessive-caps", "multiple-exclamation", "time-pressure"
        last-updated: uint
    }
)

;; User urgency behavior patterns
(define-map user-urgency-behavior
    (string-ascii 100) ;; user-email
    {
        total-urgent-claims: uint,
        verified-urgent-cases: uint,
        false-urgency-rate: uint, ;; percentage * 100
        average-response-time: uint,
        urgency-credibility-score: uint, ;; 0-100
        most-used-flags: (list 5 (string-ascii 50)),
        last-analysis: uint
    }
)

;; Temporal urgency analysis
(define-map temporal-patterns
    { time-period: (string-ascii 20), urgency-flag: (string-ascii 50) }
    {
        occurrence-count: uint,
        success-rate: uint, ;; percentage of times it was actually urgent
        average-resolution-time: uint,
        peak-usage-blocks: (list 10 uint)
    }
)

;; Email sender credibility tracking
(define-map sender-credibility
    (string-ascii 100) ;; sender-email
    {
        total-urgent-emails: uint,
        verified-urgent-count: uint,
        credibility-rating: uint, ;; 0-100
        most-reliable-flags: (list 3 (string-ascii 50)),
        least-reliable-flags: (list 3 (string-ascii 50)),
        last-credibility-update: uint
    }
)

;; Global audit statistics
(define-data-var total-audits uint u0)
(define-data-var total-flags-analyzed uint u0)
(define-data-var global-false-urgency-rate uint u0)
(define-data-var next-audit-id uint u1)
(define-data-var contract-version uint u1)

;; ===== PRIVATE FUNCTIONS =====

;; Validate email format
(define-private (is-valid-email (email (string-ascii 100)))
    (and 
        (> (len email) u5)
        (< (len email) u101)
        (is-some (index-of? email "@"))
    )
)

;; Calculate credibility score based on historical data
(define-private (calculate-credibility-score (total-uses uint) (actual-urgent uint))
    (if (< total-uses MIN-AUDIT-SAMPLES)
        u50 ;; Default neutral score for insufficient data
        (/ (* actual-urgent u100) total-uses)
    )
)

;; Categorize urgency flag pattern
(define-private (categorize-urgency-flag (flag (string-ascii 50)))
    "other"
)

;; Determine actual urgency level based on response metrics
(define-private (determine-actual-urgency (response-time uint) (action-taken (string-ascii 30)))
    (let (
        (urgency-by-response-time 
            (if (<= response-time u1) URGENCY-CRITICAL
                (if (<= response-time u5) URGENCY-HIGH
                    (if (<= response-time u20) URGENCY-MEDIUM
                        (if (<= response-time u100) URGENCY-LOW
                            URGENCY-NONE
                        )
                    )
                )
            )
        )
        (urgency-by-action 
            (if (is-eq action-taken "replied") URGENCY-HIGH
                (if (is-eq action-taken "forwarded") URGENCY-MEDIUM
                    (if (is-eq action-taken "ignored") URGENCY-LOW
                        URGENCY-NONE
                    )
                )
            )
        )
    )
    ;; Take the average of both metrics
    (/ (+ urgency-by-response-time urgency-by-action) u2)
    )
)

;; Update flag pattern statistics
(define-private (update-flag-pattern (flag (string-ascii 50)) (was-actually-urgent bool))
    (let (
        (current-pattern (default-to 
            { total-uses: u0, total-actual-urgent: u0, total-false-positives: u0,
              average-credibility: u50, pattern-category: (categorize-urgency-flag flag),
              last-updated: stacks-block-height }
            (map-get? flag-patterns flag)
        ))
        (new-total-uses (+ (get total-uses current-pattern) u1))
        (new-actual-urgent (if was-actually-urgent 
                             (+ (get total-actual-urgent current-pattern) u1)
                             (get total-actual-urgent current-pattern)))
        (new-false-positives (if was-actually-urgent 
                               (get total-false-positives current-pattern)
                               (+ (get total-false-positives current-pattern) u1)))
    )
    (map-set flag-patterns flag {
        total-uses: new-total-uses,
        total-actual-urgent: new-actual-urgent,
        total-false-positives: new-false-positives,
        average-credibility: (calculate-credibility-score new-total-uses new-actual-urgent),
        pattern-category: (get pattern-category current-pattern),
        last-updated: stacks-block-height
    })
    (ok true)
    )
)

;; ===== PUBLIC FUNCTIONS =====

;; Create a new urgency audit
(define-public (create-urgency-audit (email-id (string-ascii 100)) (user-email (string-ascii 100))
                                   (urgency-flag (string-ascii 50)) (claimed-urgency uint))
    (let (
        (audit-id (var-get next-audit-id))
        (audit-key { email-id: email-id, audit-id: audit-id })
    )
    (asserts! (is-valid-email user-email) ERR-INVALID-EMAIL)
    (asserts! (<= claimed-urgency u100) ERR-INVALID-SCORE)
    (asserts! (> (len urgency-flag) u0) ERR-INVALID-FLAG)
    (asserts! (is-none (map-get? urgency-audits audit-key)) ERR-ALREADY-AUDITED)
    
    ;; Create audit record
    (map-set urgency-audits audit-key {
        user-email: user-email,
        urgency-flag: urgency-flag,
        claimed-urgency: claimed-urgency,
        actual-importance: u0, ;; To be updated later
        response-time: u0,
        action-taken: "pending",
        audit-date: stacks-block-height,
        is-resolved: false
    })
    
    ;; Update counters
    (var-set next-audit-id (+ audit-id u1))
    (var-set total-audits (+ (var-get total-audits) u1))
    (ok audit-id)
    )
)

;; Complete urgency audit with outcome
(define-public (complete-urgency-audit (email-id (string-ascii 100)) (audit-id uint) 
                                     (actual-importance uint) (action-taken (string-ascii 30)))
    (let (
        (audit-key { email-id: email-id, audit-id: audit-id })
        (current-audit (unwrap! (map-get? urgency-audits audit-key) ERR-AUDIT-NOT-FOUND))
        (response-time (- stacks-block-height (get audit-date current-audit)))
        (calculated-urgency (determine-actual-urgency response-time action-taken))
    )
    (asserts! (<= actual-importance u100) ERR-INVALID-SCORE)
    (asserts! (not (get is-resolved current-audit)) ERR-ALREADY-AUDITED)
    
    ;; Update audit with resolution
    (map-set urgency-audits audit-key
        (merge current-audit {
            actual-importance: (if (> actual-importance calculated-urgency) actual-importance calculated-urgency),
            response-time: response-time,
            action-taken: action-taken,
            is-resolved: true
        })
    )
    
    ;; Update flag pattern analysis
    (unwrap-panic (update-flag-pattern 
           (get urgency-flag current-audit) 
           (>= actual-importance u70)))
    
    (ok true)
    )
)

;; Simple batch audit function
(define-public (batch-audit-flags (audit-count uint))
    (if (> audit-count u10)
        (err u999)
        (ok audit-count)
    )
)

;; Update sender credibility based on audit results
(define-public (update-sender-credibility (sender-email (string-ascii 100)) (was-urgent bool))
    (let (
        (current-cred (default-to
            { total-urgent-emails: u0, verified-urgent-count: u0, credibility-rating: u50,
              most-reliable-flags: (list), least-reliable-flags: (list),
              last-credibility-update: stacks-block-height }
            (map-get? sender-credibility sender-email)
        ))
        (new-total (+ (get total-urgent-emails current-cred) u1))
        (new-verified (if was-urgent 
                        (+ (get verified-urgent-count current-cred) u1)
                        (get verified-urgent-count current-cred)))
    )
    (asserts! (is-valid-email sender-email) ERR-INVALID-EMAIL)
    
    (map-set sender-credibility sender-email
        (merge current-cred {
            total-urgent-emails: new-total,
            verified-urgent-count: new-verified,
            credibility-rating: (calculate-credibility-score new-total new-verified),
            last-credibility-update: stacks-block-height
        })
    )
    (ok true)
    )
)

;; ===== READ-ONLY FUNCTIONS =====

;; Get audit details
(define-read-only (get-audit-details (email-id (string-ascii 100)) (audit-id uint))
    (ok (map-get? urgency-audits { email-id: email-id, audit-id: audit-id }))
)

;; Get flag pattern analysis
(define-read-only (get-flag-credibility (urgency-flag (string-ascii 50)))
    (ok (map-get? flag-patterns urgency-flag))
)

;; Get user urgency behavior
(define-read-only (get-user-urgency-behavior (user-email (string-ascii 100)))
    (ok (map-get? user-urgency-behavior user-email))
)

;; Get sender credibility rating
(define-read-only (get-sender-credibility (sender-email (string-ascii 100)))
    (ok (map-get? sender-credibility sender-email))
)

;; Get credibility score for a specific flag
(define-read-only (calculate-flag-credibility (urgency-flag (string-ascii 50)))
    (match (map-get? flag-patterns urgency-flag)
        pattern-data (ok (get average-credibility pattern-data))
        (ok u50) ;; Default neutral score
    )
)

;; Get global audit statistics
(define-read-only (get-global-audit-stats)
    (ok {
        total-audits: (var-get total-audits),
        total-flags-analyzed: (var-get total-flags-analyzed),
        global-false-urgency-rate: (var-get global-false-urgency-rate),
        contract-version: (var-get contract-version)
    })
)

;; Analyze urgency flag effectiveness
(define-read-only (analyze-flag-effectiveness (urgency-flag (string-ascii 50)))
    (match (map-get? flag-patterns urgency-flag)
        pattern-data (ok {
            credibility-level: (if (>= (get average-credibility pattern-data) HIGH-CREDIBILITY-THRESHOLD)
                                 "high"
                                 (if (>= (get average-credibility pattern-data) MEDIUM-CREDIBILITY-THRESHOLD)
                                     "medium"
                                     "low"
                                 )),
            total-uses: (get total-uses pattern-data),
            success-rate: (get average-credibility pattern-data),
            false-positive-rate: (if (> (get total-uses pattern-data) u0)
                                   (/ (* (get total-false-positives pattern-data) u100) 
                                      (get total-uses pattern-data))
                                   u0),
            pattern-category: (get pattern-category pattern-data),
            recommendation: (if (< (get average-credibility pattern-data) LOW-CREDIBILITY-THRESHOLD)
                              "avoid-using"
                              (if (< (get average-credibility pattern-data) MEDIUM-CREDIBILITY-THRESHOLD)
                                  "use-sparingly"
                                  "reliable"
                              )
                            )
        })
        (err ERR-PATTERN-NOT-FOUND)
    )
)
