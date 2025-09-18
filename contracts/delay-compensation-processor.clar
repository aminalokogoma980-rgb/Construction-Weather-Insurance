;; title: delay-compensation-processor
;; version: 1.0.0
;; summary: Automated compensation processing for weather-caused construction delays
;; description: This contract manages insurance policies, evaluates claims, and processes automatic payments based on weather data

;; traits

;; token definitions

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_POLICY (err u201))
(define-constant ERR_POLICY_NOT_FOUND (err u202))
(define-constant ERR_POLICY_EXPIRED (err u203))
(define-constant ERR_POLICY_SUSPENDED (err u204))
(define-constant ERR_INSUFFICIENT_FUNDS (err u205))
(define-constant ERR_CLAIM_NOT_FOUND (err u206))
(define-constant ERR_CLAIM_ALREADY_PAID (err u207))
(define-constant ERR_INVALID_AMOUNT (err u208))
(define-constant ERR_PAYMENT_FAILED (err u209))
(define-constant ERR_INVALID_DATE (err u210))
(define-constant ERR_NO_TRIGGERS (err u211))

;; Policy status constants
(define-constant POLICY_ACTIVE u1)
(define-constant POLICY_SUSPENDED u2)
(define-constant POLICY_EXPIRED u3)
(define-constant POLICY_CANCELLED u4)

;; Claim status constants
(define-constant CLAIM_PENDING u1)
(define-constant CLAIM_APPROVED u2)
(define-constant CLAIM_PAID u3)
(define-constant CLAIM_REJECTED u4)

;; Compensation rates (per hour delay in microSTX)
(define-constant RATE_MODERATE u100000) ;; 0.1 STX per hour
(define-constant RATE_HIGH u250000) ;; 0.25 STX per hour
(define-constant RATE_CRITICAL u500000) ;; 0.5 STX per hour

;; Maximum claim amounts
(define-constant MAX_DAILY_CLAIM u10000000) ;; 10 STX
(define-constant MAX_TOTAL_CLAIM u100000000) ;; 100 STX

;; data vars
(define-data-var total-policies uint u0)
(define-data-var total-claims uint u0)
(define-data-var total-payouts uint u0)
(define-data-var insurance-pool uint u0)
(define-data-var processing-fee uint u100000) ;; 0.1 STX
(define-data-var oracle-contract principal tx-sender)

;; data maps
;; Insurance policy registry
(define-map insurance-policies
  { policy-id: uint }
  {
    site-id: uint,
    policyholder: principal,
    premium-amount: uint,
    coverage-amount: uint,
    start-date: uint,
    end-date: uint,
    status: uint,
    policy-type: (string-ascii 30),
    created-at: uint
  }
)

;; Policy terms and conditions
(define-map policy-terms
  { policy-id: uint }
  {
    deductible: uint,
    max-daily-benefit: uint,
    max-total-benefit: uint,
    coverage-activities: (list 10 (string-ascii 30)),
    waiting-period: uint,
    claim-period: uint
  }
)

;; Claim records
(define-map claims
  { claim-id: uint }
  {
    policy-id: uint,
    site-id: uint,
    claimant: principal,
    claim-date: uint,
    delay-hours: uint,
    severity-level: uint,
    compensation-amount: uint,
    status: uint,
    processed-at: uint,
    payment-tx: (optional (buff 32))
  }
)

;; Daily claim summaries
(define-map daily-claims
  { policy-id: uint, date: uint }
  {
    total-delay-hours: uint,
    total-compensation: uint,
    claim-count: uint,
    max-severity: uint
  }
)

;; Premium payment tracking
(define-map premium-payments
  { policy-id: uint, payment-date: uint }
  {
    amount: uint,
    payer: principal,
    payment-method: (string-ascii 20),
    transaction-id: (optional (buff 32))
  }
)

;; Policy performance metrics
(define-map policy-metrics
  { policy-id: uint }
  {
    total-claims: uint,
    total-payouts: uint,
    claim-frequency: uint,
    loss-ratio: uint,
    last-claim-date: uint
  }
)

;; Automatic trigger configurations
(define-map trigger-configs
  { policy-id: uint }
  {
    auto-process: bool,
    min-severity: uint,
    max-auto-amount: uint,
    notification-required: bool
  }
)

;; public functions

;; Create new insurance policy
(define-public (create-policy
  (site-id uint)
  (premium-amount uint)
  (coverage-amount uint)
  (start-date uint)
  (end-date uint)
  (policy-type (string-ascii 30)))
  (let (
    (policy-id (+ (var-get total-policies) u1))
  )
    (asserts! (> coverage-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> premium-amount u0) ERR_INVALID_AMOUNT)
    (asserts! (> end-date start-date) ERR_INVALID_DATE)
    (asserts! (>= start-date stacks-block-height) ERR_INVALID_DATE)
    
    ;; Transfer premium to insurance pool
    (try! (stx-transfer? premium-amount tx-sender (as-contract tx-sender)))
    (var-set insurance-pool (+ (var-get insurance-pool) premium-amount))
    
    ;; Create policy record
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        site-id: site-id,
        policyholder: tx-sender,
        premium-amount: premium-amount,
        coverage-amount: coverage-amount,
        start-date: start-date,
        end-date: end-date,
        status: POLICY_ACTIVE,
        policy-type: policy-type,
        created-at: stacks-block-height
      }
    )
    
    ;; Set default policy terms
    (map-set policy-terms
      { policy-id: policy-id }
      {
        deductible: u0,
        max-daily-benefit: MAX_DAILY_CLAIM,
        max-total-benefit: coverage-amount,
        coverage-activities: (list "all"),
        waiting-period: u0,
        claim-period: u86400 ;; 24 hours
      }
    )
    
    ;; Set default trigger configuration
    (map-set trigger-configs
      { policy-id: policy-id }
      {
        auto-process: true,
        min-severity: u2, ;; Moderate and above
        max-auto-amount: (/ coverage-amount u10), ;; 10% of coverage
        notification-required: false
      }
    )
    
    ;; Initialize policy metrics
    (map-set policy-metrics
      { policy-id: policy-id }
      {
        total-claims: u0,
        total-payouts: u0,
        claim-frequency: u0,
        loss-ratio: u0,
        last-claim-date: u0
      }
    )
    
    (var-set total-policies policy-id)
    (ok policy-id)
  )
)

;; Process weather-triggered claim
(define-public (process-weather-claim
  (policy-id uint)
  (site-id uint)
  (delay-hours uint)
  (severity-level uint))
  (let (
    (policy (unwrap! (map-get? insurance-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    (terms (unwrap! (map-get? policy-terms { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    (trigger-config (unwrap! (map-get? trigger-configs { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    (claim-id (+ (var-get total-claims) u1))
    (compensation (calculate-compensation delay-hours severity-level terms))
    (current-date (/ (unwrap! (get-stacks-block-info? time stacks-block-height) ERR_INVALID_DATE) u86400))
  )
    ;; Validate policy and claim
    (asserts! (is-eq (get status policy) POLICY_ACTIVE) ERR_POLICY_SUSPENDED)
    (asserts! (is-eq (get site-id policy) site-id) ERR_INVALID_POLICY)
    (asserts! (<= stacks-block-height (get end-date policy)) ERR_POLICY_EXPIRED)
    (asserts! (>= severity-level (get min-severity trigger-config)) ERR_NO_TRIGGERS)
    (asserts! (> delay-hours u0) ERR_INVALID_AMOUNT)
    
    ;; Check daily claim limits
    (let (
      (daily-summary (default-to 
        { total-delay-hours: u0, total-compensation: u0, claim-count: u0, max-severity: u0 }
        (map-get? daily-claims { policy-id: policy-id, date: current-date })
      ))
    )
      (asserts! (<= (+ (get total-compensation daily-summary) compensation) 
        (get max-daily-benefit terms)) ERR_INSUFFICIENT_FUNDS)
    )
    
    ;; Create claim record
    (map-set claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        site-id: site-id,
        claimant: (get policyholder policy),
        claim-date: current-date,
        delay-hours: delay-hours,
        severity-level: severity-level,
        compensation-amount: compensation,
        status: CLAIM_APPROVED,
        processed-at: stacks-block-height,
        payment-tx: none
      }
    )
    
    ;; Process payment if auto-processing enabled and amount within limits
    (if (and 
      (get auto-process trigger-config)
      (<= compensation (get max-auto-amount trigger-config))
    )
      (begin
        (try! (execute-payment claim-id))
        (ok { claim-id: claim-id, status: "paid", amount: compensation })
      )
      (ok { claim-id: claim-id, status: "approved", amount: compensation })
    )
  )
)

;; Execute approved claim payment
(define-public (execute-payment (claim-id uint))
  (let (
    (claim (unwrap! (map-get? claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
    (policy (unwrap! (map-get? insurance-policies { policy-id: (get policy-id claim) }) ERR_POLICY_NOT_FOUND))
  )
    (asserts! (is-eq (get status claim) CLAIM_APPROVED) ERR_CLAIM_ALREADY_PAID)
    (asserts! (or 
      (is-eq tx-sender (get claimant claim))
      (is-eq tx-sender CONTRACT_OWNER)
    ) ERR_UNAUTHORIZED)
    
    ;; Verify sufficient funds in pool
    (asserts! (>= (var-get insurance-pool) (get compensation-amount claim)) ERR_INSUFFICIENT_FUNDS)
    
    ;; Transfer compensation
    (try! (as-contract (stx-transfer? (get compensation-amount claim) tx-sender (get claimant claim))))
    
    ;; Update insurance pool
    (var-set insurance-pool (- (var-get insurance-pool) (get compensation-amount claim)))
    (var-set total-payouts (+ (var-get total-payouts) (get compensation-amount claim)))
    
    ;; Update claim status
    (map-set claims
      { claim-id: claim-id }
      (merge claim { status: CLAIM_PAID, payment-tx: none })
    )
    
    ;; Update daily summary
    (update-daily-summary (get policy-id claim) (get claim-date claim) 
      (get delay-hours claim) (get compensation-amount claim) (get severity-level claim))
    
    ;; Update policy metrics
    (update-policy-metrics (get policy-id claim) (get compensation-amount claim))
    
    (ok true)
  )
)

;; Update policy terms
(define-public (update-policy-terms
  (policy-id uint)
  (max-daily-benefit uint)
  (max-total-benefit uint))
  (let (
    (policy (unwrap! (map-get? insurance-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    (current-terms (unwrap! (map-get? policy-terms { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
  )
    (asserts! (is-eq tx-sender (get policyholder policy)) ERR_UNAUTHORIZED)
    (asserts! (> max-daily-benefit u0) ERR_INVALID_AMOUNT)
    (asserts! (> max-total-benefit u0) ERR_INVALID_AMOUNT)
    
    (map-set policy-terms
      { policy-id: policy-id }
      (merge current-terms {
        max-daily-benefit: max-daily-benefit,
        max-total-benefit: max-total-benefit
      })
    )
    (ok true)
  )
)

;; Suspend policy
(define-public (suspend-policy (policy-id uint))
  (let (
    (policy (unwrap! (map-get? insurance-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
  )
    (asserts! (or 
      (is-eq tx-sender (get policyholder policy))
      (is-eq tx-sender CONTRACT_OWNER)
    ) ERR_UNAUTHORIZED)
    
    (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy { status: POLICY_SUSPENDED })
    )
    (ok true)
  )
)

;; Add funds to insurance pool
(define-public (add-pool-funds (amount uint))
  (begin
    (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
    (var-set insurance-pool (+ (var-get insurance-pool) amount))
    (ok true)
  )
)

;; read only functions

;; Get policy information
(define-read-only (get-policy-info (policy-id uint))
  (map-get? insurance-policies { policy-id: policy-id })
)

;; Get policy terms
(define-read-only (get-policy-terms (policy-id uint))
  (map-get? policy-terms { policy-id: policy-id })
)

;; Get claim information
(define-read-only (get-claim-info (claim-id uint))
  (map-get? claims { claim-id: claim-id })
)

;; Get daily claim summary
(define-read-only (get-daily-claims (policy-id uint) (date uint))
  (map-get? daily-claims { policy-id: policy-id, date: date })
)

;; Get policy metrics
(define-read-only (get-policy-metrics (policy-id uint))
  (map-get? policy-metrics { policy-id: policy-id })
)

;; Calculate compensation amount
(define-read-only (calculate-compensation-preview (delay-hours uint) (severity-level uint))
  (let (
    (base-rate (get-compensation-rate severity-level))
  )
    (* delay-hours base-rate)
  )
)

;; Get insurance pool status
(define-read-only (get-pool-status)
  {
    total-funds: (var-get insurance-pool),
    total-policies: (var-get total-policies),
    total-claims: (var-get total-claims),
    total-payouts: (var-get total-payouts)
  }
)

;; Check policy eligibility for claim
(define-read-only (check-claim-eligibility (policy-id uint) (site-id uint))
  (match (map-get? insurance-policies { policy-id: policy-id })
    policy (let (
      (terms (default-to 
        { deductible: u0, max-daily-benefit: u0, max-total-benefit: u0, 
          coverage-activities: (list), waiting-period: u0, claim-period: u0 }
        (map-get? policy-terms { policy-id: policy-id })
      ))
      (current-date (/ (default-to u0 (get-stacks-block-info? time stacks-block-height)) u86400))
    )
      {
        eligible: (and 
          (is-eq (get status policy) POLICY_ACTIVE)
          (is-eq (get site-id policy) site-id)
          (<= stacks-block-height (get end-date policy))
        ),
        daily-limit-remaining: (- (get max-daily-benefit terms) 
          (get total-compensation 
            (default-to { total-delay-hours: u0, total-compensation: u0, claim-count: u0, max-severity: u0 }
              (map-get? daily-claims { policy-id: policy-id, date: current-date })
            )
          )
        ),
        policy-status: (get status policy)
      }
    )
    { eligible: false, daily-limit-remaining: u0, policy-status: u0 }
  )
)

;; private functions

;; Calculate compensation based on delay hours and severity
(define-private (calculate-compensation (delay-hours uint) (severity-level uint) (terms (tuple (deductible uint) (max-daily-benefit uint) (max-total-benefit uint) (coverage-activities (list 10 (string-ascii 30))) (waiting-period uint) (claim-period uint))))
  (let (
    (base-rate (get-compensation-rate severity-level))
    (gross-compensation (* delay-hours base-rate))
    (net-compensation (if (> gross-compensation (get deductible terms))
      (- gross-compensation (get deductible terms))
      u0
    ))
  )
    (if (<= net-compensation (get max-daily-benefit terms))
      net-compensation
      (get max-daily-benefit terms)
    )
  )
)

;; Get compensation rate per hour based on severity
(define-private (get-compensation-rate (severity-level uint))
  (if (is-eq severity-level u4) ;; CRITICAL
    RATE_CRITICAL
    (if (is-eq severity-level u3) ;; HIGH
      RATE_HIGH
      (if (is-eq severity-level u2) ;; MODERATE
        RATE_MODERATE
        u0 ;; No compensation for low/none
      )
    )
  )
)

;; Update daily claim summary
(define-private (update-daily-summary (policy-id uint) (date uint) (delay-hours uint) (compensation uint) (severity uint))
  (let (
    (current-summary (default-to 
      { total-delay-hours: u0, total-compensation: u0, claim-count: u0, max-severity: u0 }
      (map-get? daily-claims { policy-id: policy-id, date: date })
    ))
  )
    (map-set daily-claims
      { policy-id: policy-id, date: date }
      {
        total-delay-hours: (+ (get total-delay-hours current-summary) delay-hours),
        total-compensation: (+ (get total-compensation current-summary) compensation),
        claim-count: (+ (get claim-count current-summary) u1),
        max-severity: (if (> severity (get max-severity current-summary)) severity (get max-severity current-summary))
      }
    )
  )
)

;; Update policy performance metrics
(define-private (update-policy-metrics (policy-id uint) (payout-amount uint))
  (let (
    (current-metrics (default-to 
      { total-claims: u0, total-payouts: u0, claim-frequency: u0, loss-ratio: u0, last-claim-date: u0 }
      (map-get? policy-metrics { policy-id: policy-id })
    ))
    (policy (unwrap-panic (map-get? insurance-policies { policy-id: policy-id })))
  )
    (map-set policy-metrics
      { policy-id: policy-id }
      {
        total-claims: (+ (get total-claims current-metrics) u1),
        total-payouts: (+ (get total-payouts current-metrics) payout-amount),
        claim-frequency: (+ (get claim-frequency current-metrics) u1),
        loss-ratio: (if (> (get premium-amount policy) u0)
          (/ (* (+ (get total-payouts current-metrics) payout-amount) u100) (get premium-amount policy))
          u0
        ),
        last-claim-date: (/ (default-to u0 (get-stacks-block-info? time stacks-block-height)) u86400)
      }
    )
  )
)

