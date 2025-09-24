;; Dark Matter Detection Oracle Contract
;; Monitors dark matter particle detection and interaction rates for insurance purposes
;; Provides real-time monitoring, validation, and threshold management

;; CONSTANTS
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_SENSOR_ID (err u101))
(define-constant ERR_INVALID_DETECTION_RATE (err u102))
(define-constant ERR_SENSOR_ALREADY_EXISTS (err u103))
(define-constant ERR_SENSOR_NOT_FOUND (err u104))
(define-constant ERR_INVALID_THRESHOLD (err u105))
(define-constant ERR_SENSOR_INACTIVE (err u106))
(define-constant ERR_CALIBRATION_REQUIRED (err u107))
(define-constant ERR_INVALID_TIMESTAMP (err u108))

;; Minimum and maximum detection rates (particles per second * 1000 for precision)
(define-constant MIN_DETECTION_RATE u0)
(define-constant MAX_DETECTION_RATE u1000000)
(define-constant CALIBRATION_INTERVAL u86400) ;; 24 hours in seconds
(define-constant MAX_SENSORS u100)
(define-constant ALERT_THRESHOLD_MULTIPLIER u150) ;; 150% of baseline

;; DATA MAPS AND VARIABLES

;; Sensor registry with metadata
(define-map sensor-registry
  { sensor-id: uint }
  {
    owner: principal,
    location: (string-ascii 64),
    sensor-type: (string-ascii 32),
    baseline-rate: uint,
    threshold-min: uint,
    threshold-max: uint,
    last-calibration: uint,
    is-active: bool,
    total-readings: uint
  }
)

;; Real-time detection data
(define-map detection-data
  { sensor-id: uint, timestamp: uint }
  {
    particle-flux: uint,
    interaction-rate: uint,
    signal-strength: uint,
    background-noise: uint,
    confidence-level: uint,
    anomaly-detected: bool
  }
)

;; Latest reading cache for quick access
(define-map latest-readings
  { sensor-id: uint }
  {
    timestamp: uint,
    particle-flux: uint,
    interaction-rate: uint,
    status: (string-ascii 16)
  }
)

;; Alert history for tracking anomalies
(define-map alert-history
  { alert-id: uint }
  {
    sensor-id: uint,
    alert-type: (string-ascii 32),
    timestamp: uint,
    severity: uint,
    resolved: bool,
    resolution-timestamp: uint
  }
)

;; System-wide variables
(define-data-var next-sensor-id uint u1)
(define-data-var next-alert-id uint u1)
(define-data-var total-sensors uint u0)
(define-data-var system-status (string-ascii 16) "operational")
(define-data-var last-system-check uint u0)

;; Authorized operators for sensor management
(define-map authorized-operators { operator: principal } { authorized: bool })

;; PRIVATE FUNCTIONS

;; Check if caller is authorized operator
(define-private (is-authorized (caller principal))
  (or 
    (is-eq caller CONTRACT_OWNER)
    (default-to false (get authorized (map-get? authorized-operators { operator: caller })))
  )
)

;; Validate detection rate values
(define-private (is-valid-rate (rate uint))
  (and (>= rate MIN_DETECTION_RATE) (<= rate MAX_DETECTION_RATE))
)

;; Check if sensor needs calibration
(define-private (needs-calibration (sensor-id uint))
  (match (map-get? sensor-registry { sensor-id: sensor-id })
    sensor-info
      (let ((time-since-calibration (- stacks-block-height (get last-calibration sensor-info))))
        (> time-since-calibration CALIBRATION_INTERVAL)
      )
    false
  )
)

;; Calculate anomaly score based on baseline deviation
(define-private (calculate-anomaly-score (current-rate uint) (baseline-rate uint))
  (let (
    (deviation (if (> current-rate baseline-rate)
                   (- current-rate baseline-rate)
                   (- baseline-rate current-rate)))
    (percentage (if (> baseline-rate u0)
                    (/ (* deviation u100) baseline-rate)
                    u0))
  )
    percentage
  )
)

;; Determine sensor status based on readings
(define-private (determine-status (sensor-id uint) (current-rate uint))
  (match (map-get? sensor-registry { sensor-id: sensor-id })
    sensor-info
      (let (
        (baseline (get baseline-rate sensor-info))
        (min-threshold (get threshold-min sensor-info))
        (max-threshold (get threshold-max sensor-info))
      )
        (if (and (>= current-rate min-threshold) (<= current-rate max-threshold))
          "normal"
          (if (> current-rate max-threshold)
            "high-activity"
            "low-activity"
          )
        )
      )
    "unknown"
  )
)

;; PUBLIC FUNCTIONS

;; Register a new dark matter detection sensor
(define-public (register-sensor 
  (owner principal)
  (location (string-ascii 64))
  (sensor-type (string-ascii 32))
  (baseline-rate uint)
  (threshold-min uint)
  (threshold-max uint)
)
  (let (
    (sensor-id (var-get next-sensor-id))
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (< (var-get total-sensors) MAX_SENSORS) ERR_INVALID_SENSOR_ID)
    (asserts! (is-valid-rate baseline-rate) ERR_INVALID_DETECTION_RATE)
    (asserts! (and (< threshold-min baseline-rate) (> threshold-max baseline-rate)) ERR_INVALID_THRESHOLD)
    
    ;; Store sensor information
    (map-set sensor-registry
      { sensor-id: sensor-id }
      {
        owner: owner,
        location: location,
        sensor-type: sensor-type,
        baseline-rate: baseline-rate,
        threshold-min: threshold-min,
        threshold-max: threshold-max,
        last-calibration: current-time,
        is-active: true,
        total-readings: u0
      }
    )
    
    ;; Update counters
    (var-set next-sensor-id (+ sensor-id u1))
    (var-set total-sensors (+ (var-get total-sensors) u1))
    
    (ok sensor-id)
  )
)

;; Update detection metrics for a sensor
(define-public (update-detection-metrics
  (sensor-id uint)
  (particle-flux uint)
  (interaction-rate uint)
  (signal-strength uint)
  (background-noise uint)
  (confidence-level uint)
)
  (let (
    (current-time stacks-block-height)
    (sensor-info (unwrap! (map-get? sensor-registry { sensor-id: sensor-id }) ERR_SENSOR_NOT_FOUND))
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active sensor-info) ERR_SENSOR_INACTIVE)
    (asserts! (is-valid-rate particle-flux) ERR_INVALID_DETECTION_RATE)
    (asserts! (is-valid-rate interaction-rate) ERR_INVALID_DETECTION_RATE)
    
    (let (
      (baseline (get baseline-rate sensor-info))
      (anomaly-score (calculate-anomaly-score particle-flux baseline))
      (anomaly-detected (> anomaly-score u50)) ;; Alert if >50% deviation
      (status (determine-status sensor-id particle-flux))
    )
      ;; Store detection data
      (map-set detection-data
        { sensor-id: sensor-id, timestamp: current-time }
        {
          particle-flux: particle-flux,
          interaction-rate: interaction-rate,
          signal-strength: signal-strength,
          background-noise: background-noise,
          confidence-level: confidence-level,
          anomaly-detected: anomaly-detected
        }
      )
      
      ;; Update latest reading cache
      (map-set latest-readings
        { sensor-id: sensor-id }
        {
          timestamp: current-time,
          particle-flux: particle-flux,
          interaction-rate: interaction-rate,
          status: status
        }
      )
      
      ;; Update sensor statistics
      (map-set sensor-registry
        { sensor-id: sensor-id }
        (merge sensor-info { total-readings: (+ (get total-readings sensor-info) u1) })
      )
      
      ;; Create alert if anomaly detected
      (if anomaly-detected
        (begin
          (try! (create-alert sensor-id "anomaly-detected" u3))
          (ok { status: status, anomaly: true, score: anomaly-score })
        )
        (ok { status: status, anomaly: false, score: anomaly-score })
      )
    )
  )
)

;; READ-ONLY FUNCTIONS

;; Get current detection status for a sensor
(define-read-only (get-detection-status (sensor-id uint))
  (let (
    (sensor-info (map-get? sensor-registry { sensor-id: sensor-id }))
    (latest-reading (map-get? latest-readings { sensor-id: sensor-id }))
  )
    {
      sensor: sensor-info,
      latest: latest-reading,
      needs-calibration: (needs-calibration sensor-id)
    }
  )
)

;; Validate incoming sensor data
(define-read-only (validate-sensor-data 
  (sensor-id uint)
  (particle-flux uint)
  (confidence-level uint)
)
  (match (map-get? sensor-registry { sensor-id: sensor-id })
    sensor-info
      {
        valid: (and 
          (get is-active sensor-info)
          (is-valid-rate particle-flux)
          (>= confidence-level u70) ;; Minimum 70% confidence
          (not (needs-calibration sensor-id))
        ),
        sensor-active: (get is-active sensor-info),
        rate-valid: (is-valid-rate particle-flux),
        confidence-ok: (>= confidence-level u70),
        calibration-ok: (not (needs-calibration sensor-id))
      }
    {
      valid: false,
      sensor-active: false,
      rate-valid: false,
      confidence-ok: false,
      calibration-ok: false
    }
  )
)

;; Create system alert
(define-public (create-alert
  (sensor-id uint)
  (alert-type (string-ascii 32))
  (severity uint)
)
  (let (
    (alert-id (var-get next-alert-id))
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-some (map-get? sensor-registry { sensor-id: sensor-id })) ERR_SENSOR_NOT_FOUND)
    
    (map-set alert-history
      { alert-id: alert-id }
      {
        sensor-id: sensor-id,
        alert-type: alert-type,
        timestamp: current-time,
        severity: severity,
        resolved: false,
        resolution-timestamp: u0
      }
    )
    
    (var-set next-alert-id (+ alert-id u1))
    (ok alert-id)
  )
)

;; Calibrate sensor (reset baseline and thresholds)
(define-public (calibrate-sensor
  (sensor-id uint)
  (new-baseline uint)
  (new-threshold-min uint)
  (new-threshold-max uint)
)
  (let (
    (sensor-info (unwrap! (map-get? sensor-registry { sensor-id: sensor-id }) ERR_SENSOR_NOT_FOUND))
    (current-time stacks-block-height)
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    (asserts! (is-valid-rate new-baseline) ERR_INVALID_DETECTION_RATE)
    (asserts! (and (< new-threshold-min new-baseline) (> new-threshold-max new-baseline)) ERR_INVALID_THRESHOLD)
    
    (map-set sensor-registry
      { sensor-id: sensor-id }
      (merge sensor-info {
        baseline-rate: new-baseline,
        threshold-min: new-threshold-min,
        threshold-max: new-threshold-max,
        last-calibration: current-time
      })
    )
    
    (ok true)
  )
)

;; Get system-wide statistics
(define-read-only (get-system-stats)
  {
    total-sensors: (var-get total-sensors),
    active-sensors: u0, ;; Would require iteration in real implementation
    system-status: (var-get system-status),
    last-check: (var-get last-system-check),
    next-sensor-id: (var-get next-sensor-id),
    next-alert-id: (var-get next-alert-id)
  }
)

;; Authorize operator for sensor management
(define-public (authorize-operator (operator principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-operators { operator: operator } { authorized: true })
    (ok true)
  )
)

;; Deactivate sensor
(define-public (deactivate-sensor (sensor-id uint))
  (let (
    (sensor-info (unwrap! (map-get? sensor-registry { sensor-id: sensor-id }) ERR_SENSOR_NOT_FOUND))
  )
    (asserts! (is-authorized tx-sender) ERR_UNAUTHORIZED)
    
    (map-set sensor-registry
      { sensor-id: sensor-id }
      (merge sensor-info { is-active: false })
    )
    
    (ok true)
  )
)

