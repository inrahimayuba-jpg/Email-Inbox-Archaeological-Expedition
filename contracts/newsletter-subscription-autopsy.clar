;; Newsletter Subscription Autopsy Contract
;; Identifies newsletters you forgot subscribing to and never opened
;; Tracks subscription patterns, engagement metrics, and dormant subscriptions

;; ===== CONSTANTS =====
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-UNAUTHORIZED (err u100))
(define-constant ERR-INVALID-EMAIL (err u101))
(define-constant ERR-SUBSCRIPTION-NOT-FOUND (err u102))
(define-constant ERR-INVALID-NEWSLETTER (err u103))
(define-constant ERR-ALREADY-SUBSCRIBED (err u104))
(define-constant ERR-INVALID-ACTION (err u105))
(define-constant ERR-SUBSCRIPTION-ALREADY-ACTIVE (err u106))
(define-constant ERR-SUBSCRIPTION-ALREADY-INACTIVE (err u107))

;; Health score thresholds
(define-constant HEALTHY-THRESHOLD u70)
(define-constant UNHEALTHY-THRESHOLD u30)
(define-constant DORMANT-DAYS u30)
(define-constant MAX-NEWSLETTERS-PER-USER u100)

;; ===== DATA MAPS AND VARS =====

;; Track newsletter subscriptions
(define-map subscriptions
    { user-email: (string-ascii 100), newsletter-id: (string-ascii 50) }
    {
        subscription-date: uint,
        status: (string-ascii 10), ;; "active", "paused", "cancelled"
        total-emails-sent: uint,
        emails-opened: uint,
        emails-clicked: uint,
        last-activity: uint,
        subscription-source: (string-ascii 50)
    }
)

;; Newsletter metadata
(define-map newsletters
    (string-ascii 50) ;; newsletter-id
    {
        name: (string-ascii 100),
        category: (string-ascii 50),
        frequency: (string-ascii 20), ;; "daily", "weekly", "monthly"
        total-subscribers: uint,
        average-open-rate: uint, ;; percentage * 100
        is-active: bool
    }
)

;; User subscription summary
(define-map user-stats
    (string-ascii 100) ;; user-email
    {
        total-subscriptions: uint,
        active-subscriptions: uint,
        dormant-subscriptions: uint,
        total-emails-received: uint,
        total-emails-opened: uint,
        overall-engagement-score: uint, ;; percentage * 100
        last-updated: uint
    }
)

;; Track dormant subscriptions for analysis
(define-map dormant-analysis
    { user-email: (string-ascii 100), newsletter-id: (string-ascii 50) }
    {
        days-dormant: uint,
        last-engagement-type: (string-ascii 20),
        recommendation: (string-ascii 50) ;; "unsubscribe", "reduce-frequency", "change-category"
    }
)

;; Global statistics
(define-data-var total-subscriptions uint u0)
(define-data-var total-newsletters uint u0)
(define-data-var total-users uint u0)
(define-data-var contract-version uint u1)

;; ===== PRIVATE FUNCTIONS =====

;; Validate email format (basic validation)
(define-private (is-valid-email (email (string-ascii 100)))
    (and 
        (> (len email) u5)
        (< (len email) u101)
        (is-some (index-of? email "@"))
    )
)

;; Calculate engagement score
(define-private (calculate-engagement-score (emails-sent uint) (emails-opened uint) (emails-clicked uint))
    (if (is-eq emails-sent u0)
        u0
        (let (
            (open-rate (/ (* emails-opened u100) emails-sent))
            (click-rate (/ (* emails-clicked u100) emails-sent))
        )
        ;; Weighted score: 60% open rate + 40% click rate
        (+ (/ (* open-rate u60) u100) (/ (* click-rate u40) u100))
        )
    )
)

;; Check if subscription is dormant
(define-private (is-dormant (last-activity uint) (current-block uint))
    (>= (- current-block last-activity) DORMANT-DAYS)
)

;; Generate subscription health recommendation
(define-private (get-health-recommendation (engagement-score uint) (days-dormant uint))
    (if (>= days-dormant DORMANT-DAYS)
        "unsubscribe"
        (if (< engagement-score UNHEALTHY-THRESHOLD)
            "reduce-frequency"
            "maintain"
        )
    )
)

;; Update user statistics
(define-private (update-user-stats (user-email (string-ascii 100)))
    (let (
        (current-stats (default-to 
            { total-subscriptions: u0, active-subscriptions: u0, dormant-subscriptions: u0,
              total-emails-received: u0, total-emails-opened: u0, overall-engagement-score: u0,
              last-updated: stacks-block-height }
            (map-get? user-stats user-email)
        ))
    )
    (map-set user-stats user-email
        (merge current-stats { last-updated: stacks-block-height })
    )
    (ok true)
    )
)

;; ===== PUBLIC FUNCTIONS =====

;; Create a new newsletter
(define-public (create-newsletter (newsletter-id (string-ascii 50)) (name (string-ascii 100)) 
                                (category (string-ascii 50)) (frequency (string-ascii 20)))
    (begin
        (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-UNAUTHORIZED)
        (asserts! (is-none (map-get? newsletters newsletter-id)) ERR-INVALID-NEWSLETTER)
        (map-set newsletters newsletter-id {
            name: name,
            category: category,
            frequency: frequency,
            total-subscribers: u0,
            average-open-rate: u0,
            is-active: true
        })
        (var-set total-newsletters (+ (var-get total-newsletters) u1))
        (ok newsletter-id)
    )
)

;; Subscribe user to newsletter
(define-public (subscribe-to-newsletter (user-email (string-ascii 100)) (newsletter-id (string-ascii 50)) 
                                       (source (string-ascii 50)))
    (let (
        (subscription-key { user-email: user-email, newsletter-id: newsletter-id })
        (existing-sub (map-get? subscriptions subscription-key))
        (newsletter-info (unwrap! (map-get? newsletters newsletter-id) ERR-INVALID-NEWSLETTER))
    )
    (asserts! (is-valid-email user-email) ERR-INVALID-EMAIL)
    (asserts! (is-none existing-sub) ERR-ALREADY-SUBSCRIBED)
    (asserts! (get is-active newsletter-info) ERR-INVALID-NEWSLETTER)
    
    ;; Create subscription record
    (map-set subscriptions subscription-key {
        subscription-date: stacks-block-height,
        status: "active",
        total-emails-sent: u0,
        emails-opened: u0,
        emails-clicked: u0,
        last-activity: stacks-block-height,
        subscription-source: source
    })
    
    ;; Update newsletter subscriber count
    (map-set newsletters newsletter-id 
        (merge newsletter-info { total-subscribers: (+ (get total-subscribers newsletter-info) u1) })
    )
    
    ;; Update global counters
    (var-set total-subscriptions (+ (var-get total-subscriptions) u1))
    (unwrap-panic (update-user-stats user-email))
    (ok true)
    )
)

;; Record email interaction (open/click)
(define-public (record-email-interaction (user-email (string-ascii 100)) (newsletter-id (string-ascii 50)) 
                                        (action (string-ascii 10)))
    (let (
        (subscription-key { user-email: user-email, newsletter-id: newsletter-id })
        (current-sub (unwrap! (map-get? subscriptions subscription-key) ERR-SUBSCRIPTION-NOT-FOUND))
    )
    (asserts! (is-valid-email user-email) ERR-INVALID-EMAIL)
    (asserts! (is-eq (get status current-sub) "active") ERR-INVALID-ACTION)
    
    ;; Update subscription based on action
    (if (is-eq action "open")
        (begin 
            (map-set subscriptions subscription-key
                (merge current-sub {
                    emails-opened: (+ (get emails-opened current-sub) u1),
                    last-activity: stacks-block-height
                })
            )
            (ok true)
        )
        (begin
            (map-set subscriptions subscription-key
                (merge current-sub {
                    emails-clicked: (+ (get emails-clicked current-sub) u1),
                    last-activity: stacks-block-height
                })
            )
            (ok true)
        )
    )
    )
)

;; Cancel subscription
(define-public (cancel-subscription (user-email (string-ascii 100)) (newsletter-id (string-ascii 50)))
    (let (
        (subscription-key { user-email: user-email, newsletter-id: newsletter-id })
        (current-sub (unwrap! (map-get? subscriptions subscription-key) ERR-SUBSCRIPTION-NOT-FOUND))
        (newsletter-info (unwrap! (map-get? newsletters newsletter-id) ERR-INVALID-NEWSLETTER))
    )
    (asserts! (is-valid-email user-email) ERR-INVALID-EMAIL)
    (asserts! (not (is-eq (get status current-sub) "cancelled")) ERR-SUBSCRIPTION-ALREADY-INACTIVE)
    
    ;; Update subscription status
    (map-set subscriptions subscription-key
        (merge current-sub { status: "cancelled" })
    )
    
    ;; Update newsletter subscriber count
    (map-set newsletters newsletter-id
        (merge newsletter-info { 
            total-subscribers: (if (> (get total-subscribers newsletter-info) u0) 
                                 (- (get total-subscribers newsletter-info) u1) 
                                 u0) 
        })
    )
    (ok true)
    )
)

;; ===== READ-ONLY FUNCTIONS =====

;; Get subscription health score
(define-read-only (get-subscription-health (user-email (string-ascii 100)) (newsletter-id (string-ascii 50)))
    (let (
        (subscription-key { user-email: user-email, newsletter-id: newsletter-id })
        (subscription-data (unwrap! (map-get? subscriptions subscription-key) ERR-SUBSCRIPTION-NOT-FOUND))
        (engagement-score (calculate-engagement-score 
            (get total-emails-sent subscription-data)
            (get emails-opened subscription-data)
            (get emails-clicked subscription-data)
        ))
        (days-since-activity (- stacks-block-height (get last-activity subscription-data)))
    )
    (ok {
        engagement-score: engagement-score,
        status: (get status subscription-data),
        days-since-activity: days-since-activity,
        is-dormant: (is-dormant (get last-activity subscription-data) stacks-block-height),
        recommendation: (get-health-recommendation engagement-score days-since-activity)
    })
    )
)

;; Get user's newsletter summary
(define-read-only (get-user-newsletter-summary (user-email (string-ascii 100)))
    (ok (default-to
        { total-subscriptions: u0, active-subscriptions: u0, dormant-subscriptions: u0,
          total-emails-received: u0, total-emails-opened: u0, overall-engagement-score: u0,
          last-updated: u0 }
        (map-get? user-stats user-email)
    ))
)

;; Get newsletter statistics
(define-read-only (get-newsletter-stats (newsletter-id (string-ascii 50)))
    (ok (map-get? newsletters newsletter-id))
)

;; Get subscription details
(define-read-only (get-subscription-details (user-email (string-ascii 100)) (newsletter-id (string-ascii 50)))
    (ok (map-get? subscriptions { user-email: user-email, newsletter-id: newsletter-id }))
)

;; Get global contract statistics
(define-read-only (get-global-stats)
    (ok {
        total-subscriptions: (var-get total-subscriptions),
        total-newsletters: (var-get total-newsletters),
        total-users: (var-get total-users),
        contract-version: (var-get contract-version)
    })
)
