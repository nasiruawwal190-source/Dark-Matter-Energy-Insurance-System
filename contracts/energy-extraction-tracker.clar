;; Energy Extraction Tracker Contract
;; Tracks dark matter to energy conversion efficiency and system performance
;; Monitors extraction systems, calculates performance scores, and triggers alerts

;; CONSTANTS
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_INVALID_SYSTEM_ID (err u201))
(define-constant ERR_INVALID_EFFICIENCY (err u202))
(define-constant ERR_SYSTEM_NOT_FOUND (err u203))
(define-constant ERR_SYSTEM_INACTIVE (err u204))
(define-constant ERR_INVALID_ENERGY_OUTPUT (err u205))
(define-constant ERR_BASELINE_NOT_SET (err u206))
(define-constant ERR_INSUFFICIENT_DATA (err u207))
(define-constant ERR_MAINTENANCE_REQUIRED (err u208))

;; Energy and efficiency constants (scaled by 1000 for precision)
(define-constant MIN_EFFICIENCY u0)
(define-constant MAX_EFFICIENCY u100000) ;; 100%
(define-constant MIN_ENERGY_OUTPUT u0)
(define-constant MAX_ENERGY_OUTPUT u1000000000) ;; 1B units
(define-constant BASELINE_PERIOD u2160) ;; 6 hours for baseline calculation
(define-constant PERFORMANCE_THRESHOLD u80000) ;; 80% efficiency threshold
(define-constant CRITICAL_THRESHOLD u50000) ;; 50% efficiency critical threshold
(define-constant MAX_SYSTEMS u50)
(define-constant MAINTENANCE_INTERVAL u43200) ;; 12 hours

;; DATA MAPS AND VARIABLES

;; System registry for dark matter energy extraction systems
(define-map system-registry
  { system-id: uint }
  {
    operator: principal,
    system-name: (string-ascii 64),
    location: (string-ascii 64),
    system-type: (string-ascii 32),
    installation-date: uint,
    baseline-efficiency: uint,
    target-output: uint,
    last-maintenance: uint,
    is-active: bool,
    total-measurements: uint,
    cumulative-output: uint
  }
)

;; Real-time extraction performance data
(define-map extraction-data
  { system-id: uint, timestamp: uint }
  {
    energy-output: uint,
    conversion-efficiency: uint,
    system-temperature: uint,
    pressure-differential: uint,
    exotic-matter-consumption: uint,
    system-health: uint,
    anomalies-detected: uint
  }
)

;; Performance metrics cache
(define-map performance-metrics
  { system-id: uint }
  {
    current-efficiency: uint,
    average-efficiency: uint,
    peak-efficiency: uint,
    lowest-efficiency: uint,
    performance-score: uint,
    last-update: uint,
    status: (string-ascii 20),
    uptime-percentage: uint
  }
)

;; Historical performance trends (daily aggregates)
(define-map performance-history
  { system-id: uint, day: uint }
  {
    avg-efficiency: uint,
    total-output: uint,
    uptime-minutes: uint,
    maintenance-events: uint,
    alert-count: uint
  }
)

;; System alerts and notifications
(define-map system-alerts
  { alert-id: uint }
  {
    system-id: uint,
    alert-type: (string-ascii 32),
    severity: uint,
    timestamp: uint,
    efficiency-reading: uint,
    resolved: bool,
    resolution-time: uint,
    operator-notified: bool
  }
)

;; Baseline calculation data
(define-map baseline-calculations
  { system-id: uint }
  {
    measurement-count: uint,
    efficiency-sum: uint,
    output-sum: uint,
    last-calculation: uint,
    is-valid: bool
  }
)

;; System variables
(define-data-var next-system-id uint u1)
(define-data-var next-alert-id uint u1)
(define-data-var total-systems uint u0)
(define-data-var global-efficiency-average uint u0)
(define-data-var system-maintenance-due uint u0)

;; Authorized operators and technicians
(define-map authorized-users { user: principal } { role: (string-ascii 20) })

;; PRIVATE FUNCTIONS

;; Check if caller is authorized
(define-private (is-authorized (caller principal))
  (or 
    (is-eq caller CONTRACT_OWNER)
    (is-some (map-get? authorized-users { user: caller }))
  )
)

;; Validate efficiency value
(define-private (is-valid-efficiency (efficiency uint))
  (and (>= efficiency MIN_EFFICIENCY) (<= efficiency MAX_EFFICIENCY))
)

;; Validate energy output
(define-private (is-valid-output (output uint))
  (and (>= output MIN_ENERGY_OUTPUT) (<= output MAX_ENERGY_OUTPUT))
)

;; Calculate performance score based on efficiency and uptime
(define-private (calculate-performance-score (efficiency uint) (uptime uint))
  (let (
    (efficiency-score (/ (* efficiency u60) u100000)) ;; 60% weight for efficiency
    (uptime-score (/ (* uptime u40) u100))            ;; 40% weight for uptime
  )
    (+ efficiency-score uptime-score)
  )
)

;; Determine system status based on performance
(define-private (determine-system-status (efficiency uint) (system-health uint))
  (if (>= efficiency PERFORMANCE_THRESHOLD)
    "optimal"
    (if (>= efficiency CRITICAL_THRESHOLD)
      "suboptimal"
      (if (> system-health u0)
        "critical"
        "offline"
      )
    )
  )
)

;; Check if system needs maintenance
(define-private (needs-maintenance (system-id uint))
  (match (map-get? system-registry { system-id: system-id })
    system-info
      (let ((time-since-maintenance (- stacks-block-height (get last-maintenance system-info))))
        (> time-since-maintenance MAINTENANCE_INTERVAL)
      )
    false
  )
)

;; Calculate efficiency deviation from baseline
(define-private (calculate-efficiency-deviation (current uint) (baseline uint))
  (if (> baseline u0)
    (let ((deviation (if (> current baseline)
                         (- current baseline)
                         (- baseline current))))
      (/ (* deviation u100) baseline)
    )
    u0
  )
)

;; PUBLIC FUNCTIONS

;; Register new dark matter energy extraction system
(define-public (register-system
  (operator principal)
  (system-name (string-ascii 64))
  (location (string-ascii 64))
  (system-type (string-ascii 32))
  (target-output uint)
)
  (let (
    (system-id (var-get next-system-id))
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (< (var-get total-systems) MAX_SYSTEMS) ERR_INVALID_SYSTEM_ID)
    (asserts! (is-valid-output target-output) ERR_INVALID_ENERGY_OUTPUT)
    
    ;; Register system
    (map-set system-registry
      { system-id: system-id }
      {
        operator: operator,
        system-name: system-name,
        location: location,
        system-type: system-type,
        installation-date: current-time,
        baseline-efficiency: u0, ;; Will be set after baseline period
        target-output: target-output,
        last-maintenance: current-time,
        is-active: true,
        total-measurements: u0,
        cumulative-output: u0
      }
    )
    
    ;; Initialize baseline calculation
    (map-set baseline-calculations
      { system-id: system-id }
      {
        measurement-count: u0,
        efficiency-sum: u0,
        output-sum: u0,
        last-calculation: current-time,
        is-valid: false
      }
    )
    
    ;; Update counters
    (var-set next-system-id (+ system-id u1))
    (var-set total-systems (+ (var-get total-systems) u1))
    
    (ok system-id)
  )
)

;; Record energy extraction data
(define-public (record-efficiency-data
  (system-id uint)
  (energy-output uint)
  (conversion-efficiency uint)
  (system-temperature uint)
  (pressure-differential uint)
  (exotic-matter-consumption uint)
  (system-health uint)
)
  (let (
    (current-time stacks-block-height)
    (system-info (unwrap! (map-get? system-registry { system-id: system-id }) ERR_SYSTEM_NOT_FOUND))
    (baseline-info (unwrap! (map-get? baseline-calculations { system-id: system-id }) ERR_BASELINE_NOT_SET))
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active system-info) ERR_SYSTEM_INACTIVE)
    (asserts! (is-valid-efficiency conversion-efficiency) ERR_INVALID_EFFICIENCY)
    (asserts! (is-valid-output energy-output) ERR_INVALID_ENERGY_OUTPUT)
    
    ;; Store extraction data
    (map-set extraction-data
      { system-id: system-id, timestamp: current-time }
      {
        energy-output: energy-output,
        conversion-efficiency: conversion-efficiency,
        system-temperature: system-temperature,
        pressure-differential: pressure-differential,
        exotic-matter-consumption: exotic-matter-consumption,
        system-health: system-health,
        anomalies-detected: u0 ;; Would be determined by analysis
      }
    )
    
    ;; Update baseline calculations if still in baseline period
    (if (not (get is-valid baseline-info))
      (let (
        (new-count (+ (get measurement-count baseline-info) u1))
        (new-eff-sum (+ (get efficiency-sum baseline-info) conversion-efficiency))
        (new-out-sum (+ (get output-sum baseline-info) energy-output))
      )
        (map-set baseline-calculations
          { system-id: system-id }
          (merge baseline-info {
            measurement-count: new-count,
            efficiency-sum: new-eff-sum,
            output-sum: new-out-sum,
            is-valid: (>= new-count BASELINE_PERIOD)
          })
        )
        
        ;; Set baseline in system registry if period complete
        (if (>= new-count BASELINE_PERIOD)
          (let ((baseline-eff (/ new-eff-sum new-count)))
            (map-set system-registry
              { system-id: system-id }
              (merge system-info { baseline-efficiency: baseline-eff })
            )
          )
          true
        )
      )
      true
    )
    
    ;; Update system statistics
    (map-set system-registry
      { system-id: system-id }
      (merge system-info {
        total-measurements: (+ (get total-measurements system-info) u1),
        cumulative-output: (+ (get cumulative-output system-info) energy-output)
      })
    )
    
    ;; Calculate and store performance metrics
    (let (
      (status (determine-system-status conversion-efficiency system-health))
      (perf-score (calculate-performance-score conversion-efficiency u95)) ;; Assume 95% uptime
    )
      (map-set performance-metrics
        { system-id: system-id }
        {
          current-efficiency: conversion-efficiency,
          average-efficiency: conversion-efficiency, ;; Simplified - would calculate actual average
          peak-efficiency: conversion-efficiency,    ;; Would track actual peak
          lowest-efficiency: conversion-efficiency,  ;; Would track actual lowest
          performance-score: perf-score,
          last-update: current-time,
          status: status,
          uptime-percentage: u95
        }
      )
    )
    
    ;; Check for alerts
    (let (
      (baseline (get baseline-efficiency system-info))
    )
      (if (and (> baseline u0) (< conversion-efficiency CRITICAL_THRESHOLD))
        (begin
          (try! (trigger-efficiency-alert system-id "critical-efficiency" u5 conversion-efficiency))
          (ok { status: "critical", alert-triggered: true, efficiency: conversion-efficiency })
        )
        (if (and (> baseline u0) (< conversion-efficiency PERFORMANCE_THRESHOLD))
          (begin
            (try! (trigger-efficiency-alert system-id "low-efficiency" u3 conversion-efficiency))
            (ok { status: "warning", alert-triggered: true, efficiency: conversion-efficiency })
          )
          (ok { status: "normal", alert-triggered: false, efficiency: conversion-efficiency })
        )
      )
    )
  )
)

;; READ-ONLY FUNCTIONS

;; Calculate performance score for a system
(define-read-only (calculate-performance-score-public (system-id uint))
  (match (map-get? performance-metrics { system-id: system-id })
    metrics
      {
        score: (get performance-score metrics),
        efficiency: (get current-efficiency metrics),
        status: (get status metrics),
        uptime: (get uptime-percentage metrics)
      }
    {
      score: u0,
      efficiency: u0,
      status: "unknown",
      uptime: u0
    }
  )
)

;; Get system performance overview
(define-read-only (get-system-performance (system-id uint))
  (let (
    (system-info (map-get? system-registry { system-id: system-id }))
    (performance (map-get? performance-metrics { system-id: system-id }))
    (baseline-info (map-get? baseline-calculations { system-id: system-id }))
  )
    {
      system: system-info,
      performance: performance,
      baseline: baseline-info,
      needs-maintenance: (needs-maintenance system-id)
    }
  )
)

;; Trigger efficiency alert
(define-public (trigger-efficiency-alert
  (system-id uint)
  (alert-type (string-ascii 32))
  (severity uint)
  (efficiency-reading uint)
)
  (let (
    (alert-id (var-get next-alert-id))
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? system-registry { system-id: system-id })) ERR_SYSTEM_NOT_FOUND)
    
    (map-set system-alerts
      { alert-id: alert-id }
      {
        system-id: system-id,
        alert-type: alert-type,
        severity: severity,
        timestamp: current-time,
        efficiency-reading: efficiency-reading,
        resolved: false,
        resolution-time: u0,
        operator-notified: false
      }
    )
    
    (var-set next-alert-id (+ alert-id u1))
    (ok alert-id)
  )
)

;; Perform system maintenance
(define-public (perform-maintenance (system-id uint))
  (let (
    (system-info (unwrap! (map-get? system-registry { system-id: system-id }) ERR_SYSTEM_NOT_FOUND))
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set system-registry
      { system-id: system-id }
      (merge system-info { last-maintenance: current-time })
    )
    
    (ok true)
  )
)

;; Get global system statistics
(define-read-only (get-global-stats)
  {
    total-systems: (var-get total-systems),
    global-avg-efficiency: (var-get global-efficiency-average),
    systems-needing-maintenance: (var-get system-maintenance-due),
    next-system-id: (var-get next-system-id),
    next-alert-id: (var-get next-alert-id)
  }
)

;; Authorize user with specific role
(define-public (authorize-user (user principal) (role (string-ascii 20)))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-users { user: user } { role: role })
    (ok true)
  )
)

;; Deactivate system
(define-public (deactivate-system (system-id uint))
  (let (
    (system-info (unwrap! (map-get? system-registry { system-id: system-id }) ERR_SYSTEM_NOT_FOUND))
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set system-registry
      { system-id: system-id }
      (merge system-info { is-active: false })
    )
    
    (ok true)
  )
)

