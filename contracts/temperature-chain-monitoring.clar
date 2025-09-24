;; temperature-chain-monitoring
;; IoT temperature sensors tracking food storage conditions throughout the supply chain
;; Monitors temperature thresholds, maintains historical data, and triggers alerts

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_INVALID_TEMPERATURE (err u400))
(define-constant ERR_INVALID_THRESHOLD (err u402))
(define-constant ERR_BATCH_NOT_FOUND (err u403))
(define-constant ERR_SENSOR_ALREADY_EXISTS (err u409))
(define-constant ERR_INVALID_SENSOR_ID (err u405))

;; Temperature thresholds in Celsius * 100 (to handle decimals)
(define-constant MIN_FROZEN_TEMP -1800) ;; -18.00C
(define-constant MAX_FROZEN_TEMP 0)     ;; 0.00C  
(define-constant MIN_COLD_TEMP 100)     ;; 1.00C
(define-constant MAX_COLD_TEMP 800)     ;; 8.00C
(define-constant MIN_ROOM_TEMP 1800)    ;; 18.00C
(define-constant MAX_ROOM_TEMP 2500)    ;; 25.00C

;; Data Variables
(define-data-var sensor-id-counter uint u0)
(define-data-var batch-id-counter uint u0)
(define-data-var alert-id-counter uint u0)

;; Data Maps

;; Store sensor information
(define-map sensors
  { sensor-id: uint }
  {
    location: (string-ascii 64),
    sensor-type: (string-ascii 32),
    owner: principal,
    is-active: bool,
    created-at: uint
  }
)

;; Store food batch information
(define-map food-batches
  { batch-id: uint }
  {
    product-name: (string-ascii 64),
    temperature-category: (string-ascii 16), ;; "frozen", "cold", "room"
    min-temp-threshold: int,
    max-temp-threshold: int,
    owner: principal,
    created-at: uint,
    is-active: bool
  }
)

;; Store temperature readings
(define-map temperature-readings
  { sensor-id: uint, timestamp: uint }
  {
    batch-id: uint,
    temperature: int,
    humidity: uint,
    recorded-by: principal
  }
)

;; Store temperature alerts
(define-map temperature-alerts
  { alert-id: uint }
  {
    sensor-id: uint,
    batch-id: uint,
    alert-type: (string-ascii 32), ;; "threshold-breach", "sensor-failure"
    temperature: int,
    threshold-min: int,
    threshold-max: int,
    timestamp: uint,
    is-resolved: bool
  }
)

;; Store sensor assignments to batches
(define-map sensor-batch-assignments
  { sensor-id: uint, batch-id: uint }
  {
    assigned-at: uint,
    assigned-by: principal,
    is-active: bool
  }
)

;; Store authorized users for each batch
(define-map batch-authorized-users
  { batch-id: uint, user: principal }
  { authorized: bool }
)

;; Private Functions

;; Check if user is authorized for a specific batch
(define-private (is-authorized-for-batch (batch-id uint) (user principal))
  (or 
    (is-eq user CONTRACT_OWNER)
    (match (map-get? food-batches { batch-id: batch-id })
      batch-info (is-eq user (get owner batch-info))
      false
    )
    (default-to false (get authorized (map-get? batch-authorized-users { batch-id: batch-id, user: user })))
  )
)

;; Validate temperature based on category
(define-private (is-temperature-valid (temperature int) (category (string-ascii 16)))
  (if (is-eq category "frozen")
    (and (>= temperature MIN_FROZEN_TEMP) (<= temperature MAX_FROZEN_TEMP))
    (if (is-eq category "cold")
      (and (>= temperature MIN_COLD_TEMP) (<= temperature MAX_COLD_TEMP))
      (if (is-eq category "room")
        (and (>= temperature MIN_ROOM_TEMP) (<= temperature MAX_ROOM_TEMP))
        false
      )
    )
  )
)

;; Get temperature thresholds for category
(define-private (get-category-thresholds (category (string-ascii 16)))
  (if (is-eq category "frozen")
    { min: MIN_FROZEN_TEMP, max: MAX_FROZEN_TEMP }
    (if (is-eq category "cold")
      { min: MIN_COLD_TEMP, max: MAX_COLD_TEMP }
      (if (is-eq category "room")
        { min: MIN_ROOM_TEMP, max: MAX_ROOM_TEMP }
        { min: 0, max: 0 }
      )
    )
  )
)

;; Check if temperature reading breaches thresholds
(define-private (check-temperature-breach (temperature int) (min-threshold int) (max-threshold int))
  (or (< temperature min-threshold) (> temperature max-threshold))
)

;; Generate alert for temperature breach
(define-private (create-temperature-alert 
  (sensor-id uint) 
  (batch-id uint) 
  (temperature int) 
  (min-threshold int) 
  (max-threshold int)
)
  (let (
    (alert-id (+ (var-get alert-id-counter) u1))
  )
    (var-set alert-id-counter alert-id)
    (map-set temperature-alerts
      { alert-id: alert-id }
      {
        sensor-id: sensor-id,
        batch-id: batch-id,
        alert-type: "threshold-breach",
        temperature: temperature,
        threshold-min: min-threshold,
        threshold-max: max-threshold,
        timestamp: stacks-block-height,
        is-resolved: false
      }
    )
    (ok alert-id)
  )
)

;; Public Functions

;; Register a new IoT temperature sensor
(define-public (register-sensor (location (string-ascii 64)) (sensor-type (string-ascii 32)))
  (let (
    (sensor-id (+ (var-get sensor-id-counter) u1))
  )
    (var-set sensor-id-counter sensor-id)
    (map-set sensors
      { sensor-id: sensor-id }
      {
        location: location,
        sensor-type: sensor-type,
        owner: tx-sender,
        is-active: true,
        created-at: stacks-block-height
      }
    )
    (ok sensor-id)
  )
)

;; Create a new food batch with temperature requirements
(define-public (create-food-batch 
  (product-name (string-ascii 64)) 
  (temperature-category (string-ascii 16))
)
  (let (
    (batch-id (+ (var-get batch-id-counter) u1))
    (thresholds (get-category-thresholds temperature-category))
  )
    (asserts! (> (get max thresholds) 0) ERR_INVALID_TEMPERATURE)
    (var-set batch-id-counter batch-id)
    (map-set food-batches
      { batch-id: batch-id }
      {
        product-name: product-name,
        temperature-category: temperature-category,
        min-temp-threshold: (get min thresholds),
        max-temp-threshold: (get max thresholds),
        owner: tx-sender,
        created-at: stacks-block-height,
        is-active: true
      }
    )
    (ok batch-id)
  )
)

;; Assign sensor to monitor a specific food batch
(define-public (assign-sensor-to-batch (sensor-id uint) (batch-id uint))
  (let (
    (sensor (unwrap! (map-get? sensors { sensor-id: sensor-id }) ERR_NOT_FOUND))
    (batch (unwrap! (map-get? food-batches { batch-id: batch-id }) ERR_BATCH_NOT_FOUND))
  )
    (asserts! (is-authorized-for-batch batch-id tx-sender) ERR_UNAUTHORIZED)
    (asserts! (get is-active sensor) ERR_INVALID_SENSOR_ID)
    (asserts! (get is-active batch) ERR_BATCH_NOT_FOUND)
    
    (map-set sensor-batch-assignments
      { sensor-id: sensor-id, batch-id: batch-id }
      {
        assigned-at: stacks-block-height,
        assigned-by: tx-sender,
        is-active: true
      }
    )
    (ok true)
  )
)

;; Record temperature reading from IoT sensor
(define-public (record-temperature 
  (sensor-id uint) 
  (batch-id uint) 
  (temperature int) 
  (humidity uint)
)
  (let (
    (sensor (unwrap! (map-get? sensors { sensor-id: sensor-id }) ERR_NOT_FOUND))
    (batch (unwrap! (map-get? food-batches { batch-id: batch-id }) ERR_BATCH_NOT_FOUND))
    (assignment (unwrap! (map-get? sensor-batch-assignments 
      { sensor-id: sensor-id, batch-id: batch-id }) ERR_UNAUTHORIZED))
    (timestamp stacks-block-height)
  )
    (asserts! (get is-active sensor) ERR_INVALID_SENSOR_ID)
    (asserts! (get is-active batch) ERR_BATCH_NOT_FOUND)
    (asserts! (get is-active assignment) ERR_UNAUTHORIZED)
    (asserts! (and (>= temperature -5000) (<= temperature 10000)) ERR_INVALID_TEMPERATURE)
    
    ;; Store the temperature reading
    (map-set temperature-readings
      { sensor-id: sensor-id, timestamp: timestamp }
      {
        batch-id: batch-id,
        temperature: temperature,
        humidity: humidity,
        recorded-by: tx-sender
      }
    )
    
    ;; Check for temperature breach and create alert if needed
    (let (
      (min-threshold (get min-temp-threshold batch))
      (max-threshold (get max-temp-threshold batch))
    )
      (if (check-temperature-breach temperature min-threshold max-threshold)
        (begin
          (unwrap! (create-temperature-alert sensor-id batch-id temperature min-threshold max-threshold) ERR_INVALID_TEMPERATURE)
          (ok { reading-recorded: true, alert-generated: true })
        )
        (ok { reading-recorded: true, alert-generated: false })
      )
    )
  )
)

;; Authorize user to access batch data
(define-public (authorize-user-for-batch (batch-id uint) (user principal))
  (let (
    (batch (unwrap! (map-get? food-batches { batch-id: batch-id }) ERR_BATCH_NOT_FOUND))
  )
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-eq tx-sender (get owner batch))) ERR_UNAUTHORIZED)
    (map-set batch-authorized-users
      { batch-id: batch-id, user: user }
      { authorized: true }
    )
    (ok true)
  )
)

;; Resolve temperature alert
(define-public (resolve-alert (alert-id uint))
  (let (
    (alert (unwrap! (map-get? temperature-alerts { alert-id: alert-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-authorized-for-batch (get batch-id alert) tx-sender) ERR_UNAUTHORIZED)
    (map-set temperature-alerts
      { alert-id: alert-id }
      (merge alert { is-resolved: true })
    )
    (ok true)
  )
)

;; Deactivate sensor
(define-public (deactivate-sensor (sensor-id uint))
  (let (
    (sensor (unwrap! (map-get? sensors { sensor-id: sensor-id }) ERR_NOT_FOUND))
  )
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-eq tx-sender (get owner sensor))) ERR_UNAUTHORIZED)
    (map-set sensors
      { sensor-id: sensor-id }
      (merge sensor { is-active: false })
    )
    (ok true)
  )
)

;; Read-only Functions

;; Get sensor information
(define-read-only (get-sensor (sensor-id uint))
  (map-get? sensors { sensor-id: sensor-id })
)

;; Get food batch information
(define-read-only (get-food-batch (batch-id uint))
  (map-get? food-batches { batch-id: batch-id })
)

;; Get temperature reading
(define-read-only (get-temperature-reading (sensor-id uint) (timestamp uint))
  (map-get? temperature-readings { sensor-id: sensor-id, timestamp: timestamp })
)

;; Get alert information
(define-read-only (get-alert (alert-id uint))
  (map-get? temperature-alerts { alert-id: alert-id })
)

;; Get sensor assignment to batch
(define-read-only (get-sensor-assignment (sensor-id uint) (batch-id uint))
  (map-get? sensor-batch-assignments { sensor-id: sensor-id, batch-id: batch-id })
)

;; Get current counters
(define-read-only (get-counters)
  {
    sensors: (var-get sensor-id-counter),
    batches: (var-get batch-id-counter),
    alerts: (var-get alert-id-counter)
  }
)

;; Check if user is authorized for batch
(define-read-only (check-batch-authorization (batch-id uint) (user principal))
  (is-authorized-for-batch batch-id user)
)
