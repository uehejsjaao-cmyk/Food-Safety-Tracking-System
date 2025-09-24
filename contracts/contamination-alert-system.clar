;; contamination-alert-system
;; Automated alerts and recalls based on safety threshold breaches
;; Manages contamination detection, batch recalls, and compliance reporting

;; Constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u401))
(define-constant ERR_NOT_FOUND (err u404))
(define-constant ERR_INVALID_PARAMETER (err u400))
(define-constant ERR_BATCH_NOT_FOUND (err u403))
(define-constant ERR_RECALL_ALREADY_ACTIVE (err u409))
(define-constant ERR_RECALL_NOT_ACTIVE (err u410))
(define-constant ERR_INVALID_RISK_LEVEL (err u405))
(define-constant ERR_INSUFFICIENT_EVIDENCE (err u406))

;; Risk levels for contamination
(define-constant RISK_LOW u1)
(define-constant RISK_MEDIUM u2)
(define-constant RISK_HIGH u3)
(define-constant RISK_CRITICAL u4)

;; Contamination types
(define-constant CONTAM_BACTERIAL u1)
(define-constant CONTAM_CHEMICAL u2)
(define-constant CONTAM_PHYSICAL u3)
(define-constant CONTAM_ALLERGEN u4)

;; Data Variables
(define-data-var contamination-report-counter uint u0)
(define-data-var recall-id-counter uint u0)
(define-data-var investigation-id-counter uint u0)
(define-data-var compliance-report-counter uint u0)

;; Data Maps

;; Store contamination reports
(define-map contamination-reports
  { report-id: uint }
  {
    batch-id: uint,
    contamination-type: uint,
    risk-level: uint,
    description: (string-ascii 256),
    reported-by: principal,
    location: (string-ascii 128),
    evidence-hash: (string-ascii 64),
    reported-at: uint,
    is-verified: bool,
    verified-by: (optional principal),
    verified-at: (optional uint)
  }
)

;; Store recall information
(define-map product-recalls
  { recall-id: uint }
  {
    batch-id: uint,
    recall-reason: (string-ascii 256),
    risk-level: uint,
    affected-products: (string-ascii 512),
    recall-scope: (string-ascii 64), ;; "local", "regional", "national", "international"
    initiated-by: principal,
    initiated-at: uint,
    is-active: bool,
    estimated-units: uint,
    recovered-units: uint
  }
)

;; Store investigation records
(define-map contamination-investigations
  { investigation-id: uint }
  {
    contamination-report-id: uint,
    investigator: principal,
    status: (string-ascii 32), ;; "open", "closed", "pending"
    findings: (string-ascii 512),
    root-cause: (string-ascii 256),
    corrective-actions: (string-ascii 512),
    started-at: uint,
    completed-at: (optional uint)
  }
)

;; Store compliance reports
(define-map compliance-reports
  { compliance-id: uint }
  {
    report-type: (string-ascii 32), ;; "FDA", "USDA", "local", "audit"
    batch-id: uint,
    recall-id: (optional uint),
    submitted-by: principal,
    submitted-to: (string-ascii 128),
    report-data: (string-ascii 512),
    submission-date: uint,
    response-received: bool,
    compliance-status: (string-ascii 32) ;; "compliant", "non-compliant", "pending"
  }
)

;; Store batch safety status
(define-map batch-safety-status
  { batch-id: uint }
  {
    current-status: (string-ascii 32), ;; "safe", "suspect", "contaminated", "recalled"
    last-updated: uint,
    updated-by: principal,
    quarantine-status: bool,
    safety-score: uint ;; 0-100 safety rating
  }
)

;; Store authorized inspectors
(define-map authorized-inspectors
  { inspector: principal }
  {
    name: (string-ascii 64),
    certification: (string-ascii 64),
    authorized-by: principal,
    authorized-at: uint,
    is-active: bool
  }
)

;; Store recall notifications
(define-map recall-notifications
  { recall-id: uint, notified-party: principal }
  {
    notification-type: (string-ascii 32), ;; "distributor", "retailer", "consumer"
    notified-at: uint,
    acknowledgment-received: bool,
    acknowledged-at: (optional uint)
  }
)

;; Private Functions

;; Check if user is authorized inspector
(define-private (is-authorized-inspector (inspector principal))
  (match (map-get? authorized-inspectors { inspector: inspector })
    inspector-info (get is-active inspector-info)
    false
  )
)

;; Check if risk level is valid
(define-private (is-valid-risk-level (risk-level uint))
  (and (>= risk-level RISK_LOW) (<= risk-level RISK_CRITICAL))
)

;; Check if contamination type is valid
(define-private (is-valid-contamination-type (contam-type uint))
  (and (>= contam-type CONTAM_BACTERIAL) (<= contam-type CONTAM_ALLERGEN))
)

;; Determine if automatic recall is required based on risk level
(define-private (requires-automatic-recall (risk-level uint))
  (>= risk-level RISK_HIGH)
)

;; Calculate safety score based on contamination reports
(define-private (calculate-safety-score (contamination-count uint) (risk-level uint))
  (let (
    (base-score u100)
    (contamination-penalty (* contamination-count u10))
    (risk-penalty (* risk-level u15))
  )
    (if (> (+ contamination-penalty risk-penalty) base-score)
      u0
      (- base-score (+ contamination-penalty risk-penalty))
    )
  )
)

;; Update batch safety status
(define-private (update-batch-safety-status 
  (batch-id uint) 
  (new-status (string-ascii 32)) 
  (safety-score uint)
)
  (map-set batch-safety-status
    { batch-id: batch-id }
    {
      current-status: new-status,
      last-updated: stacks-block-height,
      updated-by: tx-sender,
      quarantine-status: (is-eq new-status "contaminated"),
      safety-score: safety-score
    }
  )
)

;; Create automatic recall for high-risk contamination
(define-private (initiate-automatic-recall 
  (batch-id uint) 
  (contamination-report-id uint) 
  (risk-level uint)
)
  (let (
    (recall-id (+ (var-get recall-id-counter) u1))
  )
    (var-set recall-id-counter recall-id)
    (map-set product-recalls
      { recall-id: recall-id }
      {
        batch-id: batch-id,
        recall-reason: "Automatic recall due to high-risk contamination",
        risk-level: risk-level,
        affected-products: "All products from affected batch",
        recall-scope: (if (>= risk-level RISK_CRITICAL) "national" "regional"),
        initiated-by: tx-sender,
        initiated-at: stacks-block-height,
        is-active: true,
        estimated-units: u0,
        recovered-units: u0
      }
    )
    (update-batch-safety-status batch-id "recalled" u0)
    (ok recall-id)
  )
)

;; Public Functions

;; Register authorized inspector
(define-public (register-inspector 
  (inspector principal) 
  (name (string-ascii 64)) 
  (certification (string-ascii 64))
)
  (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-authorized-inspector tx-sender)) ERR_UNAUTHORIZED)
  (map-set authorized-inspectors
    { inspector: inspector }
    {
      name: name,
      certification: certification,
      authorized-by: tx-sender,
      authorized-at: stacks-block-height,
      is-active: true
    }
  )
  (ok true)
)

;; Report contamination incident
(define-public (report-contamination
  (batch-id uint)
  (contamination-type uint)
  (risk-level uint)
  (description (string-ascii 256))
  (location (string-ascii 128))
  (evidence-hash (string-ascii 64))
)
  (let (
    (report-id (+ (var-get contamination-report-counter) u1))
  )
    (asserts! (is-valid-contamination-type contamination-type) ERR_INVALID_PARAMETER)
    (asserts! (is-valid-risk-level risk-level) ERR_INVALID_RISK_LEVEL)
    (asserts! (> (len evidence-hash) u0) ERR_INSUFFICIENT_EVIDENCE)
    
    (var-set contamination-report-counter report-id)
    (map-set contamination-reports
      { report-id: report-id }
      {
        batch-id: batch-id,
        contamination-type: contamination-type,
        risk-level: risk-level,
        description: description,
        reported-by: tx-sender,
        location: location,
        evidence-hash: evidence-hash,
        reported-at: stacks-block-height,
        is-verified: false,
        verified-by: none,
        verified-at: none
      }
    )
    
    ;; Update batch safety status
    (let (
      (safety-score (calculate-safety-score u1 risk-level))
    )
      (update-batch-safety-status batch-id "suspect" safety-score)
    )
    
    ;; Initiate automatic recall if high risk
    (if (requires-automatic-recall risk-level)
      (begin
        (unwrap! (initiate-automatic-recall batch-id report-id risk-level) ERR_INVALID_PARAMETER)
        (ok { report-id: report-id, automatic-recall: true })
      )
      (ok { report-id: report-id, automatic-recall: false })
    )
  )
)

;; Verify contamination report (inspector only)
(define-public (verify-contamination-report (report-id uint) (is-confirmed bool))
  (let (
    (report (unwrap! (map-get? contamination-reports { report-id: report-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-authorized-inspector tx-sender) ERR_UNAUTHORIZED)
    (asserts! (not (get is-verified report)) ERR_INVALID_PARAMETER)
    
    (map-set contamination-reports
      { report-id: report-id }
      (merge report {
        is-verified: true,
        verified-by: (some tx-sender),
        verified-at: (some stacks-block-height)
      })
    )
    
    ;; Update batch status based on verification
    (if is-confirmed
      (update-batch-safety-status (get batch-id report) "contaminated" u0)
      (update-batch-safety-status (get batch-id report) "safe" u90)
    )
    
    (ok true)
  )
)

;; Initiate manual product recall
(define-public (initiate-recall
  (batch-id uint)
  (recall-reason (string-ascii 256))
  (risk-level uint)
  (affected-products (string-ascii 512))
  (recall-scope (string-ascii 64))
  (estimated-units uint)
)
  (let (
    (recall-id (+ (var-get recall-id-counter) u1))
  )
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-authorized-inspector tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (is-valid-risk-level risk-level) ERR_INVALID_RISK_LEVEL)
    
    (var-set recall-id-counter recall-id)
    (map-set product-recalls
      { recall-id: recall-id }
      {
        batch-id: batch-id,
        recall-reason: recall-reason,
        risk-level: risk-level,
        affected-products: affected-products,
        recall-scope: recall-scope,
        initiated-by: tx-sender,
        initiated-at: stacks-block-height,
        is-active: true,
        estimated-units: estimated-units,
        recovered-units: u0
      }
    )
    
    (update-batch-safety-status batch-id "recalled" u0)
    (ok recall-id)
  )
)

;; Update recall progress
(define-public (update-recall-progress (recall-id uint) (recovered-units uint))
  (let (
    (recall (unwrap! (map-get? product-recalls { recall-id: recall-id }) ERR_NOT_FOUND))
  )
    (asserts! (or (is-eq tx-sender (get initiated-by recall)) (is-authorized-inspector tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (get is-active recall) ERR_RECALL_NOT_ACTIVE)
    
    (map-set product-recalls
      { recall-id: recall-id }
      (merge recall { recovered-units: recovered-units })
    )
    
    ;; Close recall if all units recovered
    (if (>= recovered-units (get estimated-units recall))
      (begin
        (map-set product-recalls
          { recall-id: recall-id }
          (merge recall { is-active: false })
        )
        (ok { recall-completed: true })
      )
      (ok { recall-completed: false })
    )
  )
)

;; Start contamination investigation
(define-public (start-investigation 
  (contamination-report-id uint)
  (investigator principal)
)
  (let (
    (investigation-id (+ (var-get investigation-id-counter) u1))
    (report (unwrap! (map-get? contamination-reports { contamination-report-id: contamination-report-id }) ERR_NOT_FOUND))
  )
    (asserts! (is-authorized-inspector tx-sender) ERR_UNAUTHORIZED)
    
    (var-set investigation-id-counter investigation-id)
    (map-set contamination-investigations
      { investigation-id: investigation-id }
      {
        contamination-report-id: contamination-report-id,
        investigator: investigator,
        status: "open",
        findings: "",
        root-cause: "",
        corrective-actions: "",
        started-at: stacks-block-height,
        completed-at: none
      }
    )
    (ok investigation-id)
  )
)

;; Complete investigation with findings
(define-public (complete-investigation
  (investigation-id uint)
  (findings (string-ascii 512))
  (root-cause (string-ascii 256))
  (corrective-actions (string-ascii 512))
)
  (let (
    (investigation (unwrap! (map-get? contamination-investigations { investigation-id: investigation-id }) ERR_NOT_FOUND))
  )
    (asserts! (or (is-eq tx-sender (get investigator investigation)) (is-authorized-inspector tx-sender)) ERR_UNAUTHORIZED)
    (asserts! (is-eq (get status investigation) "open") ERR_INVALID_PARAMETER)
    
    (map-set contamination-investigations
      { investigation-id: investigation-id }
      (merge investigation {
        status: "closed",
        findings: findings,
        root-cause: root-cause,
        corrective-actions: corrective-actions,
        completed-at: (some stacks-block-height)
      })
    )
    (ok true)
  )
)

;; Submit compliance report to regulatory authority
(define-public (submit-compliance-report
  (report-type (string-ascii 32))
  (batch-id uint)
  (recall-id (optional uint))
  (submitted-to (string-ascii 128))
  (report-data (string-ascii 512))
)
  (let (
    (compliance-id (+ (var-get compliance-report-counter) u1))
  )
    (asserts! (or (is-eq tx-sender CONTRACT_OWNER) (is-authorized-inspector tx-sender)) ERR_UNAUTHORIZED)
    
    (var-set compliance-report-counter compliance-id)
    (map-set compliance-reports
      { compliance-id: compliance-id }
      {
        report-type: report-type,
        batch-id: batch-id,
        recall-id: recall-id,
        submitted-by: tx-sender,
        submitted-to: submitted-to,
        report-data: report-data,
        submission-date: stacks-block-height,
        response-received: false,
        compliance-status: "pending"
      }
    )
    (ok compliance-id)
  )
)

;; Read-only Functions

;; Get contamination report
(define-read-only (get-contamination-report (report-id uint))
  (map-get? contamination-reports { report-id: report-id })
)

;; Get recall information
(define-read-only (get-recall (recall-id uint))
  (map-get? product-recalls { recall-id: recall-id })
)

;; Get investigation details
(define-read-only (get-investigation (investigation-id uint))
  (map-get? contamination-investigations { investigation-id: investigation-id })
)

;; Get batch safety status
(define-read-only (get-batch-safety-status (batch-id uint))
  (map-get? batch-safety-status { batch-id: batch-id })
)

;; Get compliance report
(define-read-only (get-compliance-report (compliance-id uint))
  (map-get? compliance-reports { compliance-id: compliance-id })
)

;; Check if inspector is authorized
(define-read-only (check-inspector-authorization (inspector principal))
  (is-authorized-inspector inspector)
)

;; Get system counters
(define-read-only (get-system-counters)
  {
    contamination-reports: (var-get contamination-report-counter),
    recalls: (var-get recall-id-counter),
    investigations: (var-get investigation-id-counter),
    compliance-reports: (var-get compliance-report-counter)
  }
)
