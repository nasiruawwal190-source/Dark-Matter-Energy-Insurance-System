;; Exotic Energy Claims Contract
;; Handles payouts when dark matter energy systems fail to achieve extraction targets
;; Manages insurance claims, premium collection, and automated payout processing

;; CONSTANTS
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_INVALID_POLICY_ID (err u301))
(define-constant ERR_POLICY_NOT_FOUND (err u302))
(define-constant ERR_POLICY_EXPIRED (err u303))
(define-constant ERR_CLAIM_ALREADY_EXISTS (err u304))
(define-constant ERR_CLAIM_NOT_FOUND (err u305))
(define-constant ERR_INSUFFICIENT_FUNDS (err u306))
(define-constant ERR_INVALID_PREMIUM (err u307))
(define-constant ERR_POLICY_INACTIVE (err u308))
(define-constant ERR_CLAIM_PROCESSING_FAILED (err u309))
(define-constant ERR_INVALID_COVERAGE_AMOUNT (err u310))
(define-constant ERR_PAYOUT_CALCULATION_ERROR (err u311))
(define-constant ERR_EVIDENCE_INSUFFICIENT (err u312))

;; Premium and coverage constants (in micro-STX)
(define-constant MIN_PREMIUM u1000000)     ;; 1 STX minimum premium
(define-constant MAX_PREMIUM u1000000000)  ;; 1,000 STX maximum premium
(define-constant MIN_COVERAGE u10000000)   ;; 10 STX minimum coverage
(define-constant MAX_COVERAGE u100000000000) ;; 100,000 STX maximum coverage
(define-constant POLICY_DURATION u525600)   ;; 1 year in minutes
(define-constant GRACE_PERIOD u43200)       ;; 30 days grace period
(define-constant MAX_POLICIES u200)
(define-constant CLAIM_PROCESSING_TIME u10080) ;; 1 week processing time
(define-constant BASE_PREMIUM_RATE u500)    ;; 0.5% base premium rate
(define-constant RISK_MULTIPLIER_MAX u2500) ;; 2.5x maximum risk multiplier

;; Performance thresholds for claims eligibility
(define-constant EFFICIENCY_THRESHOLD_MIN u60000)  ;; 60% minimum efficiency
(define-constant PAYOUT_THRESHOLD_MIN u70000)      ;; 70% threshold for partial payout
(define-constant PAYOUT_THRESHOLD_FULL u50000)     ;; 50% threshold for full payout

;; DATA MAPS AND VARIABLES

;; Insurance policy registry
(define-map insurance-policies
  { policy-id: uint }
  {
    policyholder: principal,
    system-id: uint,
    coverage-amount: uint,
    premium-amount: uint,
    policy-start: uint,
    policy-end: uint,
    is-active: bool,
    claims-count: uint,
    total-payouts: uint,
    risk-score: uint,
    deductible: uint
  }
)

;; Claims registry and processing
(define-map insurance-claims
  { claim-id: uint }
  {
    policy-id: uint,
    claimant: principal,
    claim-type: (string-ascii 32),
    submitted-at: uint,
    efficiency-evidence: uint,
    baseline-efficiency: uint,
    loss-amount: uint,
    claimed-amount: uint,
    status: (string-ascii 20),
    processed-at: uint,
    payout-amount: uint,
    rejection-reason: (string-ascii 100)
  }
)

;; Premium payment history
(define-map premium-payments
  { payment-id: uint }
  {
    policy-id: uint,
    payer: principal,
    amount: uint,
    payment-date: uint,
    period-start: uint,
    period-end: uint,
    late-fee: uint
  }
)

;; Risk assessment data
(define-map risk-assessments
  { system-id: uint }
  {
    base-risk-score: uint,
    system-age: uint,
    maintenance-history: uint,
    efficiency-variance: uint,
    location-risk: uint,
    technology-risk: uint,
    overall-risk: uint,
    last-assessment: uint
  }
)

;; Payout calculations and evidence
(define-map payout-calculations
  { claim-id: uint }
  {
    baseline-performance: uint,
    actual-performance: uint,
    performance-deficit: uint,
    coverage-percentage: uint,
    deductible-applied: uint,
    calculated-payout: uint,
    evidence-score: uint,
    verification-status: bool
  }
)

;; Reserve fund management
(define-map reserve-funds
  { fund-type: (string-ascii 20) }
  {
    total-reserves: uint,
    allocated-reserves: uint,
    available-reserves: uint,
    last-updated: uint
  }
)

;; System variables
(define-data-var next-policy-id uint u1)
(define-data-var next-claim-id uint u1)
(define-data-var next-payment-id uint u1)
(define-data-var total-policies uint u0)
(define-data-var total-claims uint u0)
(define-data-var total-premiums-collected uint u0)
(define-data-var total-payouts-made uint u0)
(define-data-var reserve-ratio uint u15000) ;; 150% reserve requirement

;; Claims processors and underwriters
(define-map authorized-processors { processor: principal } { role: (string-ascii 20) })

;; PRIVATE FUNCTIONS

;; Check authorization
(define-private (is-authorized (caller principal))
  (or 
    (is-eq caller CONTRACT_OWNER)
    (is-some (map-get? authorized-processors { processor: caller }))
  )
)

;; Validate premium amount
(define-private (is-valid-premium (amount uint))
  (and (>= amount MIN_PREMIUM) (<= amount MAX_PREMIUM))
)

;; Validate coverage amount
(define-private (is-valid-coverage (amount uint))
  (and (>= amount MIN_COVERAGE) (<= amount MAX_COVERAGE))
)

;; Check if policy is active and valid
(define-private (is-policy-valid (policy-id uint))
  (match (map-get? insurance-policies { policy-id: policy-id })
    policy-info
      (let (
        (current-time stacks-block-height)
        (policy-end (get policy-end policy-info))
        (grace-end (+ policy-end GRACE_PERIOD))
      )
        (and 
          (get is-active policy-info)
          (< current-time grace-end)
        )
      )
    false
  )
)

;; Calculate premium based on coverage and risk
(define-private (calculate-premium (coverage-amount uint) (risk-score uint))
  (let (
    (base-premium (/ (* coverage-amount BASE_PREMIUM_RATE) u100000))
    (risk-multiplier (+ u1000 (/ (* risk-score u1500) u100))) ;; 1.0x to 2.5x
    (adjusted-premium (/ (* base-premium risk-multiplier) u1000))
  )
    (if (> adjusted-premium MAX_PREMIUM)
        MAX_PREMIUM
        (if (< adjusted-premium MIN_PREMIUM)
            MIN_PREMIUM
            adjusted-premium
        )
    )
  )
)

;; Calculate payout based on performance deficit
(define-private (calculate-payout-amount 
  (coverage-amount uint) 
  (baseline-efficiency uint) 
  (actual-efficiency uint)
  (deductible uint)
)
  (if (and (> baseline-efficiency u0) (< actual-efficiency baseline-efficiency))
    (let (
      (deficit-percentage (/ (* (- baseline-efficiency actual-efficiency) u100) baseline-efficiency))
      (payout-percentage (if (>= deficit-percentage u50) ;; 50% or more deficit
                             u100  ;; Full coverage
                             (/ (* deficit-percentage u2) u1))) ;; Scaled payout
      (gross-payout (/ (* coverage-amount payout-percentage) u100))
      (net-payout (if (> gross-payout deductible)
                      (- gross-payout deductible)
                      u0))
    )
      net-payout
    )
    u0
  )
)

;; Assess risk score for a system
(define-private (assess-system-risk (system-id uint))
  ;; Simplified risk assessment - in reality would analyze multiple factors
  (let (
    (base-risk u5000)  ;; 50% base risk score
    (age-factor u1000) ;; Would be calculated based on system age
    (tech-factor u1500) ;; Technology-specific risk
  )
    (+ base-risk age-factor tech-factor)
  )
)

;; Validate claim evidence
(define-private (validate-claim-evidence 
  (efficiency-evidence uint) 
  (baseline-efficiency uint)
)
  (and 
    (> baseline-efficiency u0)
    (< efficiency-evidence baseline-efficiency)
    (>= (- baseline-efficiency efficiency-evidence) u10000) ;; At least 10% deficit
  )
)

;; PUBLIC FUNCTIONS

;; Create new insurance policy
(define-public (create-policy
  (policyholder principal)
  (system-id uint)
  (coverage-amount uint)
  (deductible uint)
)
  (let (
    (policy-id (var-get next-policy-id))
    (current-time stacks-block-height)
    (policy-end (+ current-time POLICY_DURATION))
    (risk-score (assess-system-risk system-id))
    (premium-amount (calculate-premium coverage-amount risk-score))
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (< (var-get total-policies) MAX_POLICIES) ERR_INVALID_POLICY_ID)
    (asserts! (is-valid-coverage coverage-amount) ERR_INVALID_COVERAGE_AMOUNT)
    (asserts! (is-valid-premium premium-amount) ERR_INVALID_PREMIUM)
    
    ;; Create policy
    (map-set insurance-policies
      { policy-id: policy-id }
      {
        policyholder: policyholder,
        system-id: system-id,
        coverage-amount: coverage-amount,
        premium-amount: premium-amount,
        policy-start: current-time,
        policy-end: policy-end,
        is-active: true,
        claims-count: u0,
        total-payouts: u0,
        risk-score: risk-score,
        deductible: deductible
      }
    )
    
    ;; Store risk assessment
    (map-set risk-assessments
      { system-id: system-id }
      {
        base-risk-score: risk-score,
        system-age: u0, ;; Would be calculated
        maintenance-history: u100, ;; Perfect score initially
        efficiency-variance: u0,
        location-risk: u1000,
        technology-risk: u1500,
        overall-risk: risk-score,
        last-assessment: current-time
      }
    )
    
    ;; Update counters
    (var-set next-policy-id (+ policy-id u1))
    (var-set total-policies (+ (var-get total-policies) u1))
    
    (ok { policy-id: policy-id, premium-amount: premium-amount })
  )
)

;; Submit insurance claim
(define-public (submit-claim
  (policy-id uint)
  (claim-type (string-ascii 32))
  (efficiency-evidence uint)
  (baseline-efficiency uint)
  (claimed-amount uint)
)
  (let (
    (claim-id (var-get next-claim-id))
    (current-time stacks-block-height)
    (policy-info (unwrap! (map-get? insurance-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
  )
    (asserts! (is-policy-valid policy-id) ERR_POLICY_EXPIRED)
    (asserts! (is-eq tx-sender (get policyholder policy-info)) ERR_UNAUTHORIZED)
    (asserts! (validate-claim-evidence efficiency-evidence baseline-efficiency) ERR_EVIDENCE_INSUFFICIENT)
    (asserts! (<= claimed-amount (get coverage-amount policy-info)) ERR_INVALID_COVERAGE_AMOUNT)
    
    ;; Create claim record
    (map-set insurance-claims
      { claim-id: claim-id }
      {
        policy-id: policy-id,
        claimant: tx-sender,
        claim-type: claim-type,
        submitted-at: current-time,
        efficiency-evidence: efficiency-evidence,
        baseline-efficiency: baseline-efficiency,
        loss-amount: claimed-amount,
        claimed-amount: claimed-amount,
        status: "submitted",
        processed-at: u0,
        payout-amount: u0,
        rejection-reason: ""
      }
    )
    
    ;; Update policy claims count
    (map-set insurance-policies
      { policy-id: policy-id }
      (merge policy-info { claims-count: (+ (get claims-count policy-info) u1) })
    )
    
    ;; Update system counters
    (var-set next-claim-id (+ claim-id u1))
    (var-set total-claims (+ (var-get total-claims) u1))
    
    (ok claim-id)
  )
)

;; Process approved claim payout
(define-public (process-payout (claim-id uint))
  (let (
    (claim-info (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
    (policy-info (unwrap! (map-get? insurance-policies { policy-id: (get policy-id claim-info) }) ERR_POLICY_NOT_FOUND))
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status claim-info) "approved") ERR_CLAIM_PROCESSING_FAILED)
    
    (let (
      (payout-amount (calculate-payout-amount
        (get coverage-amount policy-info)
        (get baseline-efficiency claim-info)
        (get efficiency-evidence claim-info)
        (get deductible policy-info)
      ))
    )
      (asserts! (> payout-amount u0) ERR_PAYOUT_CALCULATION_ERROR)
      
      ;; Store payout calculation details
      (map-set payout-calculations
        { claim-id: claim-id }
        {
          baseline-performance: (get baseline-efficiency claim-info),
          actual-performance: (get efficiency-evidence claim-info),
          performance-deficit: (- (get baseline-efficiency claim-info) (get efficiency-evidence claim-info)),
          coverage-percentage: u100, ;; Simplified
          deductible-applied: (get deductible policy-info),
          calculated-payout: payout-amount,
          evidence-score: u95, ;; Would be calculated based on evidence quality
          verification-status: true
        }
      )
      
      ;; Update claim status
      (map-set insurance-claims
        { claim-id: claim-id }
        (merge claim-info {
          status: "paid",
          processed-at: current-time,
          payout-amount: payout-amount
        })
      )
      
      ;; Update policy totals
      (map-set insurance-policies
        { policy-id: (get policy-id claim-info) }
        (merge policy-info {
          total-payouts: (+ (get total-payouts policy-info) payout-amount)
        })
      )
      
      ;; Update global statistics
      (var-set total-payouts-made (+ (var-get total-payouts-made) payout-amount))
      
      (ok payout-amount)
    )
  )
)

;; Collect premium payment
(define-public (collect-premium (policy-id uint))
  (let (
    (policy-info (unwrap! (map-get? insurance-policies { policy-id: policy-id }) ERR_POLICY_NOT_FOUND))
    (payment-id (var-get next-payment-id))
    (current-time stacks-block-height)
  )
    (asserts! (is-eq tx-sender (get policyholder policy-info)) ERR_UNAUTHORIZED)
    (asserts! (get is-active policy-info) ERR_POLICY_INACTIVE)
    
    ;; Record premium payment
    (map-set premium-payments
      { payment-id: payment-id }
      {
        policy-id: policy-id,
        payer: tx-sender,
        amount: (get premium-amount policy-info),
        payment-date: current-time,
        period-start: current-time,
        period-end: (+ current-time POLICY_DURATION),
        late-fee: u0
      }
    )
    
    ;; Update counters
    (var-set next-payment-id (+ payment-id u1))
    (var-set total-premiums-collected (+ (var-get total-premiums-collected) (get premium-amount policy-info)))
    
    (ok (get premium-amount policy-info))
  )
)

;; READ-ONLY FUNCTIONS

;; Get policy details
(define-read-only (get-policy-details (policy-id uint))
  (match (map-get? insurance-policies { policy-id: policy-id })
    policy-info
      {
        policy: (some policy-info),
        is-valid: (is-policy-valid policy-id),
        risk-assessment: (map-get? risk-assessments { system-id: (get system-id policy-info) })
      }
    {
      policy: none,
      is-valid: false,
      risk-assessment: none
    }
  )
)

;; Get claim status and details
(define-read-only (get-claim-details (claim-id uint))
  (match (map-get? insurance-claims { claim-id: claim-id })
    claim-info
      {
        claim: (some claim-info),
        calculation: (map-get? payout-calculations { claim-id: claim-id })
      }
    {
      claim: none,
      calculation: none
    }
  )
)

;; Update premium rates based on risk assessment
(define-public (update-premium-rates (system-id uint) (new-risk-score uint))
  (let (
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set risk-assessments
      { system-id: system-id }
      {
        base-risk-score: new-risk-score,
        system-age: u0,
        maintenance-history: u100,
        efficiency-variance: u0,
        location-risk: u1000,
        technology-risk: u1500,
        overall-risk: new-risk-score,
        last-assessment: current-time
      }
    )
    
    (ok new-risk-score)
  )
)

;; Get system statistics
(define-read-only (get-system-statistics)
  {
    total-policies: (var-get total-policies),
    total-claims: (var-get total-claims),
    total-premiums: (var-get total-premiums-collected),
    total-payouts: (var-get total-payouts-made),
    reserve-ratio: (var-get reserve-ratio),
    next-policy-id: (var-get next-policy-id),
    next-claim-id: (var-get next-claim-id)
  }
)

;; Authorize claims processor
(define-public (authorize-processor (processor principal) (role (string-ascii 20)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-processors { processor: processor } { role: role })
    (ok true)
  )
)

;; Approve or reject claim
(define-public (process-claim-decision (claim-id uint) (approve bool) (reason (string-ascii 100)))
  (let (
    (claim-info (unwrap! (map-get? insurance-claims { claim-id: claim-id }) ERR_CLAIM_NOT_FOUND))
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status claim-info) "submitted") ERR_CLAIM_PROCESSING_FAILED)
    
    (map-set insurance-claims
      { claim-id: claim-id }
      (merge claim-info {
        status: (if approve "approved" "rejected"),
        processed-at: current-time,
        rejection-reason: (if approve "" reason)
      })
    )
    
    (ok approve)
  )
)

