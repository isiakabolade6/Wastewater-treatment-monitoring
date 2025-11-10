;; title: wastewater-monitor
;; version: 1.0.0
;; summary: Environmental compliance platform for wastewater treatment monitoring
;; description: Tracks treatment plant operations, effluent quality, discharge volumes, permit compliance, and violations

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-authorized (err u101))
(define-constant err-facility-exists (err u102))
(define-constant err-facility-not-found (err u103))
(define-constant err-invalid-data (err u104))
(define-constant err-permit-expired (err u105))
(define-constant err-violation-not-found (err u106))
(define-constant err-already-resolved (err u107))

;; Data Variables
(define-data-var facility-counter uint u0)
(define-data-var test-counter uint u0)
(define-data-var discharge-counter uint u0)
(define-data-var violation-counter uint u0)

;; Data Maps

;; Treatment Facilities Registry
(define-map facilities
  { facility-id: uint }
  {
    name: (string-ascii 100),
    operator: principal,
    permit-number: (string-ascii 50),
    permit-expiry: uint,
    location: (string-ascii 200),
    capacity: uint,
    active: bool,
    registered-at: uint
  }
)

;; Effluent Quality Test Records
(define-map effluent-tests
  { test-id: uint }
  {
    facility-id: uint,
    ph-level: uint,
    bod-level: uint,
    cod-level: uint,
    tss-level: uint,
    temperature: uint,
    tested-by: principal,
    test-date: uint,
    compliant: bool,
    lab-certified: bool
  }
)

;; Discharge Volume Records
(define-map discharge-records
  { discharge-id: uint }
  {
    facility-id: uint,
    volume-gallons: uint,
    discharge-date: uint,
    duration-hours: uint,
    receiving-water: (string-ascii 100),
    flow-rate: uint,
    recorded-by: principal
  }
)

;; Permit Information
(define-map permits
  { facility-id: uint }
  {
    permit-type: (string-ascii 50),
    issue-date: uint,
    expiry-date: uint,
    max-daily-discharge: uint,
    max-monthly-discharge: uint,
    regulatory-authority: (string-ascii 100),
    conditions: (string-ascii 500)
  }
)

;; Violation Records
(define-map violations
  { violation-id: uint }
  {
    facility-id: uint,
    violation-type: (string-ascii 100),
    severity: uint,
    detected-date: uint,
    parameter-exceeded: (string-ascii 50),
    actual-value: uint,
    limit-value: uint,
    corrective-action: (string-ascii 500),
    resolved: bool,
    resolution-date: uint,
    reported-by: principal
  }
)

;; Facility operator authorization
(define-map facility-operators
  { facility-id: uint, operator: principal }
  { authorized: bool }
)

;; Monthly discharge totals tracking
(define-map monthly-discharge-totals
  { facility-id: uint, year: uint, month: uint }
  { total-volume: uint }
)

;; Public Functions

;; Register a new treatment facility
(define-public (register-facility 
  (name (string-ascii 100))
  (permit-number (string-ascii 50))
  (permit-expiry uint)
  (location (string-ascii 200))
  (capacity uint))
  (let
    (
      (facility-id (+ (var-get facility-counter) u1))
    )
    (asserts! (> capacity u0) err-invalid-data)
    (asserts! (> permit-expiry stacks-block-height) err-invalid-data)
    (map-set facilities
      { facility-id: facility-id }
      {
        name: name,
        operator: tx-sender,
        permit-number: permit-number,
        permit-expiry: permit-expiry,
        location: location,
        capacity: capacity,
        active: true,
        registered-at: stacks-block-height
      }
    )
    (map-set facility-operators
      { facility-id: facility-id, operator: tx-sender }
      { authorized: true }
    )
    (var-set facility-counter facility-id)
    (ok facility-id)
  )
)

;; Record effluent quality test results
(define-public (record-effluent-test
  (facility-id uint)
  (ph-level uint)
  (bod-level uint)
  (cod-level uint)
  (tss-level uint)
  (temperature uint)
  (lab-certified bool))
  (let
    (
      (test-id (+ (var-get test-counter) u1))
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
      (is-compliant (and 
        (and (>= ph-level u60) (<= ph-level u90))
        (and (<= bod-level u300) (<= cod-level u500))
        (<= tss-level u300)
      ))
    )
    (asserts! (is-authorized-operator facility-id tx-sender) err-not-authorized)
    (asserts! (get active facility) err-facility-not-found)
    (map-set effluent-tests
      { test-id: test-id }
      {
        facility-id: facility-id,
        ph-level: ph-level,
        bod-level: bod-level,
        cod-level: cod-level,
        tss-level: tss-level,
        temperature: temperature,
        tested-by: tx-sender,
        test-date: stacks-block-height,
        compliant: is-compliant,
        lab-certified: lab-certified
      }
    )
    (var-set test-counter test-id)
    (ok test-id)
  )
)

;; Record discharge volume
(define-public (record-discharge
  (facility-id uint)
  (volume-gallons uint)
  (duration-hours uint)
  (receiving-water (string-ascii 100)))
  (let
    (
      (discharge-id (+ (var-get discharge-counter) u1))
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
      (flow-rate (/ volume-gallons duration-hours))
      (current-month (/ stacks-block-height u4320))
      (current-year (/ stacks-block-height u52560))
    )
    (asserts! (is-authorized-operator facility-id tx-sender) err-not-authorized)
    (asserts! (get active facility) err-facility-not-found)
    (asserts! (> volume-gallons u0) err-invalid-data)
    (asserts! (> duration-hours u0) err-invalid-data)
    (map-set discharge-records
      { discharge-id: discharge-id }
      {
        facility-id: facility-id,
        volume-gallons: volume-gallons,
        discharge-date: stacks-block-height,
        duration-hours: duration-hours,
        receiving-water: receiving-water,
        flow-rate: flow-rate,
        recorded-by: tx-sender
      }
    )
    (update-monthly-discharge facility-id current-year current-month volume-gallons)
    (var-set discharge-counter discharge-id)
    (ok discharge-id)
  )
)

;; Update permit information
(define-public (update-permit-status
  (facility-id uint)
  (permit-type (string-ascii 50))
  (issue-date uint)
  (expiry-date uint)
  (max-daily-discharge uint)
  (max-monthly-discharge uint)
  (regulatory-authority (string-ascii 100))
  (conditions (string-ascii 500)))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
    )
    (asserts! (is-eq tx-sender (get operator facility)) err-not-authorized)
    (asserts! (> expiry-date stacks-block-height) err-invalid-data)
    (map-set permits
      { facility-id: facility-id }
      {
        permit-type: permit-type,
        issue-date: issue-date,
        expiry-date: expiry-date,
        max-daily-discharge: max-daily-discharge,
        max-monthly-discharge: max-monthly-discharge,
        regulatory-authority: regulatory-authority,
        conditions: conditions
      }
    )
    (map-set facilities
      { facility-id: facility-id }
      (merge facility { permit-expiry: expiry-date })
    )
    (ok true)
  )
)

;; Report a compliance violation
(define-public (report-violation
  (facility-id uint)
  (violation-type (string-ascii 100))
  (severity uint)
  (parameter-exceeded (string-ascii 50))
  (actual-value uint)
  (limit-value uint)
  (corrective-action (string-ascii 500)))
  (let
    (
      (violation-id (+ (var-get violation-counter) u1))
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
    )
    (asserts! (get active facility) err-facility-not-found)
    (asserts! (and (>= severity u1) (<= severity u5)) err-invalid-data)
    (asserts! (> actual-value limit-value) err-invalid-data)
    (map-set violations
      { violation-id: violation-id }
      {
        facility-id: facility-id,
        violation-type: violation-type,
        severity: severity,
        detected-date: stacks-block-height,
        parameter-exceeded: parameter-exceeded,
        actual-value: actual-value,
        limit-value: limit-value,
        corrective-action: corrective-action,
        resolved: false,
        resolution-date: u0,
        reported-by: tx-sender
      }
    )
    (var-set violation-counter violation-id)
    (ok violation-id)
  )
)

;; Resolve a violation
(define-public (resolve-violation (violation-id uint))
  (let
    (
      (violation (unwrap! (map-get? violations { violation-id: violation-id }) err-violation-not-found))
    )
    (asserts! (not (get resolved violation)) err-already-resolved)
    (asserts! (is-authorized-operator (get facility-id violation) tx-sender) err-not-authorized)
    (map-set violations
      { violation-id: violation-id }
      (merge violation { resolved: true, resolution-date: stacks-block-height })
    )
    (ok true)
  )
)

;; Authorize additional operators for a facility
(define-public (authorize-operator (facility-id uint) (operator principal))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
    )
    (asserts! (is-eq tx-sender (get operator facility)) err-not-authorized)
    (map-set facility-operators
      { facility-id: facility-id, operator: operator }
      { authorized: true }
    )
    (ok true)
  )
)

;; Read-Only Functions

;; Get facility information
(define-read-only (get-facility-info (facility-id uint))
  (ok (map-get? facilities { facility-id: facility-id }))
)

;; Get compliance status
(define-read-only (get-compliance-status (facility-id uint))
  (let
    (
      (facility (unwrap! (map-get? facilities { facility-id: facility-id }) err-facility-not-found))
      (permit-valid (> (get permit-expiry facility) stacks-block-height))
    )
    (ok {
      facility-id: facility-id,
      active: (get active facility),
      permit-valid: permit-valid,
      permit-expiry: (get permit-expiry facility)
    })
  )
)

;; Get effluent test results
(define-read-only (get-effluent-test (test-id uint))
  (ok (map-get? effluent-tests { test-id: test-id }))
)

;; Get discharge record
(define-read-only (get-discharge-record (discharge-id uint))
  (ok (map-get? discharge-records { discharge-id: discharge-id }))
)

;; Get monthly discharge total
(define-read-only (get-monthly-discharge-total (facility-id uint) (year uint) (month uint))
  (ok (map-get? monthly-discharge-totals { facility-id: facility-id, year: year, month: month }))
)

;; Get permit information
(define-read-only (get-permit-info (facility-id uint))
  (ok (map-get? permits { facility-id: facility-id }))
)

;; Get violation details
(define-read-only (get-violation (violation-id uint))
  (ok (map-get? violations { violation-id: violation-id }))
)

;; Get facility counter
(define-read-only (get-facility-count)
  (ok (var-get facility-counter))
)

;; Get test counter
(define-read-only (get-test-count)
  (ok (var-get test-counter))
)

;; Get discharge counter
(define-read-only (get-discharge-count)
  (ok (var-get discharge-counter))
)

;; Get violation counter
(define-read-only (get-violation-count)
  (ok (var-get violation-counter))
)

;; Private Functions

;; Check if operator is authorized for facility
(define-private (is-authorized-operator (facility-id uint) (operator principal))
  (default-to false (get authorized (map-get? facility-operators { facility-id: facility-id, operator: operator })))
)

;; Update monthly discharge totals
(define-private (update-monthly-discharge (facility-id uint) (year uint) (month uint) (volume uint))
  (let
    (
      (current-total (default-to { total-volume: u0 } 
        (map-get? monthly-discharge-totals { facility-id: facility-id, year: year, month: month })))
      (new-total (+ (get total-volume current-total) volume))
    )
    (map-set monthly-discharge-totals
      { facility-id: facility-id, year: year, month: month }
      { total-volume: new-total }
    )
    true
  )
)

