;; Pediatric Dosing Verifier Contract
;; Calculate pediatric doses, verify weight-based calculations, review concentrations, prevent errors, and ensure child safety

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVALID-PATIENT (err u101))
(define-constant ERR-INVALID-DOSE (err u102))
(define-constant ERR-DOSE-TOO-HIGH (err u103))
(define-constant ERR-DOSE-TOO-LOW (err u104))
(define-constant ERR-NOT-VERIFIED (err u105))
(define-constant ERR-ALREADY-VERIFIED (err u106))
(define-constant ERR-INVALID-CONCENTRATION (err u107))
(define-constant ERR-PATIENT-NOT-FOUND (err u108))
(define-constant ERR-CALCULATION-NOT-FOUND (err u109))
(define-constant ERR-INVALID-WEIGHT (err u110))

;; Data Variables
(define-data-var next-patient-id uint u1)
(define-data-var next-calculation-id uint u1)
(define-data-var total-calculations uint u0)
(define-data-var total-errors-prevented uint u0)

;; Data Maps
(define-map Pharmacists principal bool)

(define-map PatientRecords
    uint
    {
        weight-kg: uint,
        age-months: uint,
        registered-by: principal,
        registered-at: uint,
        is-active: bool
    }
)

(define-map DoseCalculations
    uint
    {
        patient-id: uint,
        medication-name: (string-ascii 50),
        dose-per-kg: uint,
        calculated-dose: uint,
        max-single-dose: uint,
        concentration-mg-per-ml: uint,
        volume-ml: uint,
        route: (string-ascii 20),
        calculated-by: principal,
        calculated-at: uint,
        is-verified: bool,
        verified-by: (optional principal),
        verified-at: (optional uint),
        is-approved: bool
    }
)

(define-map ConcentrationLimits
    (string-ascii 50)
    {
        min-concentration: uint,
        max-concentration: uint,
        standard-concentration: uint
    }
)

(define-map DoseRangeLimits
    (string-ascii 50)
    {
        min-dose-per-kg: uint,
        max-dose-per-kg: uint,
        absolute-max-dose: uint
    }
)

(define-map ErrorReports
    uint
    {
        calculation-id: uint,
        error-type: (string-ascii 50),
        severity: (string-ascii 20),
        reported-by: principal,
        reported-at: uint,
        resolved: bool
    }
)

(define-map VerificationOverrides
    uint
    {
        calculation-id: uint,
        override-reason: (string-ascii 200),
        overridden-by: principal,
        overridden-at: uint
    }
)

;; Authorization Functions
(define-private (is-contract-owner)
    (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-pharmacist (pharmacist principal))
    (default-to false (map-get? Pharmacists pharmacist))
)

(define-public (register-pharmacist (pharmacist principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (ok (map-set Pharmacists pharmacist true))
    )
)

(define-public (revoke-pharmacist (pharmacist principal))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (ok (map-set Pharmacists pharmacist false))
    )
)

;; Patient Management Functions
(define-public (register-patient (weight-kg uint) (age-months uint))
    (let
        (
            (patient-id (var-get next-patient-id))
        )
        (asserts! (is-pharmacist tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (> weight-kg u0) ERR-INVALID-WEIGHT)
        (asserts! (<= weight-kg u150) ERR-INVALID-WEIGHT)
        
        (map-set PatientRecords patient-id
            {
                weight-kg: weight-kg,
                age-months: age-months,
                registered-by: tx-sender,
                registered-at: block-height,
                is-active: true
            }
        )
        (var-set next-patient-id (+ patient-id u1))
        (ok patient-id)
    )
)

(define-public (update-patient-weight (patient-id uint) (new-weight-kg uint))
    (let
        (
            (patient (unwrap! (map-get? PatientRecords patient-id) ERR-PATIENT-NOT-FOUND))
        )
        (asserts! (is-pharmacist tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (> new-weight-kg u0) ERR-INVALID-WEIGHT)
        (asserts! (<= new-weight-kg u150) ERR-INVALID-WEIGHT)
        
        (ok (map-set PatientRecords patient-id
            (merge patient { weight-kg: new-weight-kg })
        ))
    )
)

;; Dose Range Configuration
(define-public (set-dose-range-limits 
    (medication (string-ascii 50))
    (min-dose-per-kg uint)
    (max-dose-per-kg uint)
    (absolute-max-dose uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (< min-dose-per-kg max-dose-per-kg) ERR-INVALID-DOSE)
        
        (ok (map-set DoseRangeLimits medication
            {
                min-dose-per-kg: min-dose-per-kg,
                max-dose-per-kg: max-dose-per-kg,
                absolute-max-dose: absolute-max-dose
            }
        ))
    )
)

;; Concentration Configuration
(define-public (set-concentration-limits
    (medication (string-ascii 50))
    (min-conc uint)
    (max-conc uint)
    (standard-conc uint))
    (begin
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        (asserts! (< min-conc max-conc) ERR-INVALID-CONCENTRATION)
        
        (ok (map-set ConcentrationLimits medication
            {
                min-concentration: min-conc,
                max-concentration: max-conc,
                standard-concentration: standard-conc
            }
        ))
    )
)

;; Dose Calculation Functions
(define-public (calculate-dose
    (patient-id uint)
    (medication-name (string-ascii 50))
    (dose-per-kg uint)
    (concentration-mg-per-ml uint)
    (route (string-ascii 20)))
    (let
        (
            (calculation-id (var-get next-calculation-id))
            (patient (unwrap! (map-get? PatientRecords patient-id) ERR-PATIENT-NOT-FOUND))
            (patient-weight (get weight-kg patient))
            (calculated-dose (* patient-weight dose-per-kg))
            (volume-ml (/ calculated-dose concentration-mg-per-ml))
            (dose-limits (map-get? DoseRangeLimits medication-name))
        )
        (asserts! (is-pharmacist tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (get is-active patient) ERR-INVALID-PATIENT)
        (asserts! (> dose-per-kg u0) ERR-INVALID-DOSE)
        (asserts! (> concentration-mg-per-ml u0) ERR-INVALID-CONCENTRATION)
        
        ;; Check dose limits if configured
        (match dose-limits
            limits
            (begin
                (asserts! (>= dose-per-kg (get min-dose-per-kg limits)) ERR-DOSE-TOO-LOW)
                (asserts! (<= dose-per-kg (get max-dose-per-kg limits)) ERR-DOSE-TOO-HIGH)
                (asserts! (<= calculated-dose (get absolute-max-dose limits)) ERR-DOSE-TOO-HIGH)
            )
            true
        )
        
        (map-set DoseCalculations calculation-id
            {
                patient-id: patient-id,
                medication-name: medication-name,
                dose-per-kg: dose-per-kg,
                calculated-dose: calculated-dose,
                max-single-dose: u0,
                concentration-mg-per-ml: concentration-mg-per-ml,
                volume-ml: volume-ml,
                route: route,
                calculated-by: tx-sender,
                calculated-at: block-height,
                is-verified: false,
                verified-by: none,
                verified-at: none,
                is-approved: false
            }
        )
        
        (var-set next-calculation-id (+ calculation-id u1))
        (var-set total-calculations (+ (var-get total-calculations) u1))
        (ok calculation-id)
    )
)

;; Verification Functions
(define-public (verify-calculation (calculation-id uint))
    (let
        (
            (calculation (unwrap! (map-get? DoseCalculations calculation-id) ERR-CALCULATION-NOT-FOUND))
        )
        (asserts! (is-pharmacist tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (not (is-eq tx-sender (get calculated-by calculation))) ERR-NOT-AUTHORIZED)
        (asserts! (not (get is-verified calculation)) ERR-ALREADY-VERIFIED)
        
        (ok (map-set DoseCalculations calculation-id
            (merge calculation {
                is-verified: true,
                verified-by: (some tx-sender),
                verified-at: (some block-height),
                is-approved: true
            })
        ))
    )
)

(define-public (reject-calculation (calculation-id uint) (reason (string-ascii 200)))
    (let
        (
            (calculation (unwrap! (map-get? DoseCalculations calculation-id) ERR-CALCULATION-NOT-FOUND))
        )
        (asserts! (is-pharmacist tx-sender) ERR-NOT-AUTHORIZED)
        (asserts! (not (get is-verified calculation)) ERR-ALREADY-VERIFIED)
        
        (var-set total-errors-prevented (+ (var-get total-errors-prevented) u1))
        
        (ok (map-set DoseCalculations calculation-id
            (merge calculation {
                is-verified: true,
                verified-by: (some tx-sender),
                verified-at: (some block-height),
                is-approved: false
            })
        ))
    )
)

;; Override Functions
(define-public (override-verification (calculation-id uint) (reason (string-ascii 200)))
    (let
        (
            (calculation (unwrap! (map-get? DoseCalculations calculation-id) ERR-CALCULATION-NOT-FOUND))
        )
        (asserts! (is-contract-owner) ERR-NOT-AUTHORIZED)
        
        (map-set VerificationOverrides calculation-id
            {
                calculation-id: calculation-id,
                override-reason: reason,
                overridden-by: tx-sender,
                overridden-at: block-height
            }
        )
        
        (ok (map-set DoseCalculations calculation-id
            (merge calculation {
                is-verified: true,
                verified-by: (some tx-sender),
                verified-at: (some block-height),
                is-approved: true
            })
        ))
    )
)

;; Error Reporting
(define-public (report-error
    (calculation-id uint)
    (error-type (string-ascii 50))
    (severity (string-ascii 20)))
    (begin
        (asserts! (is-pharmacist tx-sender) ERR-NOT-AUTHORIZED)
        
        (var-set total-errors-prevented (+ (var-get total-errors-prevented) u1))
        
        (ok (map-set ErrorReports calculation-id
            {
                calculation-id: calculation-id,
                error-type: error-type,
                severity: severity,
                reported-by: tx-sender,
                reported-at: block-height,
                resolved: false
            }
        ))
    )
)

;; Read-Only Functions
(define-read-only (get-patient-info (patient-id uint))
    (map-get? PatientRecords patient-id)
)

(define-read-only (get-calculation-info (calculation-id uint))
    (map-get? DoseCalculations calculation-id)
)

(define-read-only (get-dose-limits (medication (string-ascii 50)))
    (map-get? DoseRangeLimits medication)
)

(define-read-only (get-concentration-limits (medication (string-ascii 50)))
    (map-get? ConcentrationLimits medication)
)

(define-read-only (get-error-report (calculation-id uint))
    (map-get? ErrorReports calculation-id)
)

(define-read-only (get-override-info (calculation-id uint))
    (map-get? VerificationOverrides calculation-id)
)

(define-read-only (get-total-calculations)
    (ok (var-get total-calculations))
)

(define-read-only (get-total-errors-prevented)
    (ok (var-get total-errors-prevented))
)

(define-read-only (is-calculation-approved (calculation-id uint))
    (match (map-get? DoseCalculations calculation-id)
        calculation (ok (get is-approved calculation))
        ERR-CALCULATION-NOT-FOUND
    )
)

(define-read-only (check-pharmacist-status (pharmacist principal))
    (ok (is-pharmacist pharmacist))
)

