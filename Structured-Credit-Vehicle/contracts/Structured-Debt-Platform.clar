;; Collateral Debt Obligation (CDO) Smart Contract
;; A comprehensive implementation with multiple tranches, waterfall payments, and risk management

;; ==============================================
;; CONSTANTS AND ERROR CODES
;; ==============================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-AUTHORIZED (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-INSUFFICIENT-BALANCE (err u103))
(define-constant ERR-TRANCHE-NOT-FOUND (err u104))
(define-constant ERR-POOL-CLOSED (err u105))
(define-constant ERR-INVALID-TRANCHE (err u106))
(define-constant ERR-ALREADY-INITIALIZED (err u107))
(define-constant ERR-NOT-INITIALIZED (err u108))
(define-constant ERR-INVALID-MATURITY (err u109))
(define-constant ERR-DISTRIBUTION-FAILED (err u110))
(define-constant ERR-ASSET-NOT-FOUND (err u111))
(define-constant ERR-INVALID-RATING (err u112))
(define-constant ERR-INVALID-PRINCIPAL (err u113))
(define-constant ERR-INVALID-RATE (err u114))

;; Tranche types
(define-constant SENIOR-TRANCHE u1)
(define-constant MEZZANINE-TRANCHE u2)
(define-constant EQUITY-TRANCHE u3)

;; Pool status
(define-constant POOL-ACTIVE u1)
(define-constant POOL-CLOSED u2)
(define-constant POOL-DEFAULTED u3)

;; ==============================================
;; DATA VARIABLES
;; ==============================================

(define-data-var pool-initialized bool false)
(define-data-var pool-status uint POOL-ACTIVE)
(define-data-var total-pool-value uint u0)
(define-data-var next-asset-id uint u1)
(define-data-var next-investor-id uint u1)
(define-data-var pool-creation-time uint u0)
(define-data-var pool-maturity-time uint u0)
(define-data-var last-distribution-time uint u0)

;; ==============================================
;; DATA MAPS
;; ==============================================

;; Pool assets (debt securities)
(define-map pool-assets
  { asset-id: uint }
  {
    issuer: principal,
    face-value: uint,
    interest-rate: uint, ;; basis points (e.g., 500 = 5%)
    maturity-date: uint,
    credit-rating: uint, ;; 1-10 scale (1=AAA, 10=D)
    current-value: uint,
    is-defaulted: bool,
    last-payment: uint
  }
)

;; Tranche information
(define-map tranches
  { tranche-type: uint }
  {
    total-capacity: uint,
    current-investment: uint,
    interest-rate: uint, ;; basis points
    priority: uint, ;; 1=highest priority
    accumulated-interest: uint,
    last-payment-time: uint
  }
)

;; Investor positions in each tranche
(define-map investor-positions
  { investor: principal, tranche-type: uint }
  {
    investment-amount: uint,
    entry-time: uint,
    accumulated-interest: uint,
    last-claim-time: uint
  }
)

;; Total investment per investor across all tranches
(define-map total-investor-balances
  { investor: principal }
  { total-invested: uint, total-earned: uint }
)

;; Authorized managers
(define-map authorized-managers
  { manager: principal }
  { is-authorized: bool }
)

;; ==============================================
;; AUTHORIZATION FUNCTIONS
;; ==============================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (is-authorized-manager)
  (default-to false (get is-authorized (map-get? authorized-managers { manager: tx-sender })))
)

(define-private (is-authorized)
  (or (is-owner) (is-authorized-manager))
)

;; ==============================================
;; VALIDATION FUNCTIONS
;; ==============================================

(define-private (is-valid-tranche (tranche-type uint))
  (or (is-eq tranche-type SENIOR-TRANCHE)
      (or (is-eq tranche-type MEZZANINE-TRANCHE)
          (is-eq tranche-type EQUITY-TRANCHE)))
)

(define-private (is-valid-principal (address principal))
  (not (is-eq address CONTRACT-OWNER))
)

(define-private (is-valid-interest-rate (rate uint))
  (and (>= rate u0) (<= rate u10000)) ;; 0% to 100%
)

(define-private (is-valid-maturity (maturity uint))
  (> maturity stacks-block-height)
)

;; ==============================================
;; INITIALIZATION FUNCTIONS
;; ==============================================

(define-public (initialize-pool (maturity-blocks uint))
  (begin
    (asserts! (is-owner) ERR-OWNER-ONLY)
    (asserts! (not (var-get pool-initialized)) ERR-ALREADY-INITIALIZED)
    (asserts! (> maturity-blocks u0) ERR-INVALID-MATURITY)
    
    ;; Set pool parameters
    (var-set pool-initialized true)
    (var-set pool-creation-time stacks-block-height)
    (var-set pool-maturity-time (+ stacks-block-height maturity-blocks))
    (var-set last-distribution-time stacks-block-height)
    
    ;; Initialize tranches
    (map-set tranches { tranche-type: SENIOR-TRANCHE }
      {
        total-capacity: u10000000000, ;; 100M units
        current-investment: u0,
        interest-rate: u300, ;; 3%
        priority: u1,
        accumulated-interest: u0,
        last-payment-time: stacks-block-height
      }
    )
    
    (map-set tranches { tranche-type: MEZZANINE-TRANCHE }
      {
        total-capacity: u5000000000, ;; 50M units
        current-investment: u0,
        interest-rate: u600, ;; 6%
        priority: u2,
        accumulated-interest: u0,
        last-payment-time: stacks-block-height
      }
    )
    
    (map-set tranches { tranche-type: EQUITY-TRANCHE }
      {
        total-capacity: u2000000000, ;; 20M units
        current-investment: u0,
        interest-rate: u1200, ;; 12%
        priority: u3,
        accumulated-interest: u0,
        last-payment-time: stacks-block-height
      }
    )
    
    (ok true)
  )
)

;; ==============================================
;; ASSET MANAGEMENT FUNCTIONS
;; ==============================================

(define-public (add-pool-asset 
  (issuer principal)
  (face-value uint)
  (interest-rate uint)
  (maturity-date uint)
  (credit-rating uint))
  (let
    (
      (asset-id (var-get next-asset-id))
    )
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (var-get pool-initialized) ERR-NOT-INITIALIZED)
    (asserts! (> face-value u0) ERR-INVALID-AMOUNT)
    (asserts! (<= credit-rating u10) ERR-INVALID-RATING)
    (asserts! (>= credit-rating u1) ERR-INVALID-RATING)
    (asserts! (is-valid-interest-rate interest-rate) ERR-INVALID-RATE)
    (asserts! (is-valid-maturity maturity-date) ERR-INVALID-MATURITY)
    (asserts! (not (is-eq issuer CONTRACT-OWNER)) ERR-INVALID-PRINCIPAL)
    
    ;; Add asset to pool (using inputs after validation)
    (map-set pool-assets { asset-id: asset-id }
      {
        issuer: issuer,
        face-value: face-value,
        interest-rate: interest-rate,
        maturity-date: maturity-date,
        credit-rating: credit-rating,
        current-value: face-value,
        is-defaulted: false,
        last-payment: stacks-block-height
      }
    )
    
    ;; Update pool value and next asset ID
    (var-set total-pool-value (+ (var-get total-pool-value) face-value))
    (var-set next-asset-id (+ asset-id u1))
    
    (ok asset-id)
  )
)

(define-public (mark-asset-default (asset-id uint) (recovery-rate uint))
  (let
    (
      (asset (unwrap! (map-get? pool-assets { asset-id: asset-id }) ERR-ASSET-NOT-FOUND))
      (old-value (get current-value asset))
      (new-value (/ (* old-value recovery-rate) u10000)) ;; recovery-rate in basis points
      (validated-id asset-id) ;; Bind to local after validation
    )
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (<= recovery-rate u10000) ERR-INVALID-AMOUNT)
    (asserts! (< asset-id (var-get next-asset-id)) ERR-ASSET-NOT-FOUND)
    
    ;; Update asset status (asset-id validated by successful map-get and range check)
    (map-set pool-assets { asset-id: validated-id }
      (merge asset {
        is-defaulted: true,
        current-value: new-value
      })
    )
    
    ;; Update total pool value
    (var-set total-pool-value 
      (- (+ (var-get total-pool-value) new-value) old-value))
    
    (ok true)
  )
)

;; ==============================================
;; INVESTMENT FUNCTIONS
;; ==============================================

(define-public (invest-in-tranche (tranche-type uint) (amount uint))
  (let
    (
      (tranche (unwrap! (map-get? tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (current-position (default-to 
        { investment-amount: u0, entry-time: u0, accumulated-interest: u0, last-claim-time: u0 }
        (map-get? investor-positions { investor: tx-sender, tranche-type: tranche-type })))
      (total-balance (default-to 
        { total-invested: u0, total-earned: u0 }
        (map-get? total-investor-balances { investor: tx-sender })))
    )
    (asserts! (var-get pool-initialized) ERR-NOT-INITIALIZED)
    (asserts! (is-eq (var-get pool-status) POOL-ACTIVE) ERR-POOL-CLOSED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (is-valid-tranche tranche-type) ERR-INVALID-TRANCHE)
    (asserts! (<= (+ (get current-investment tranche) amount) 
                  (get total-capacity tranche)) ERR-INSUFFICIENT-BALANCE)
    
    ;; Update tranche information (tranche-type validated by successful map-get and is-valid-tranche)
    (map-set tranches { tranche-type: tranche-type }
      (merge tranche {
        current-investment: (+ (get current-investment tranche) amount)
      })
    )
    
    ;; Update investor position
    (map-set investor-positions { investor: tx-sender, tranche-type: tranche-type }
      {
        investment-amount: (+ (get investment-amount current-position) amount),
        entry-time: (if (is-eq (get investment-amount current-position) u0) 
                       stacks-block-height 
                       (get entry-time current-position)),
        accumulated-interest: (get accumulated-interest current-position),
        last-claim-time: stacks-block-height
      }
    )
    
    ;; Update total investor balance
    (map-set total-investor-balances { investor: tx-sender }
      {
        total-invested: (+ (get total-invested total-balance) amount),
        total-earned: (get total-earned total-balance)
      }
    )
    
    (ok true)
  )
)

;; ==============================================
;; INTEREST CALCULATION FUNCTIONS
;; ==============================================

(define-private (calculate-interest (principal-amount uint) (rate uint) (time-periods uint))
  ;; Simple interest calculation: principal * rate * time / (10000 * periods-per-year)
  ;; Assuming daily compounding with 365 periods per year
  (/ (* (* principal-amount rate) time-periods) (* u10000 u365))
)

(define-public (calculate-investor-interest (investor principal) (tranche-type uint))
  (let
    (
      (position (unwrap! (map-get? investor-positions 
                         { investor: investor, tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (tranche (unwrap! (map-get? tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (time-since-last-claim (- stacks-block-height (get last-claim-time position)))
      (interest (calculate-interest 
                 (get investment-amount position)
                 (get interest-rate tranche)
                 time-since-last-claim))
    )
    (ok interest)
  )
)

;; ==============================================
;; DISTRIBUTION FUNCTIONS (WATERFALL)
;; ==============================================

(define-public (distribute-payments)
  (let
    (
      (available-cash (var-get total-pool-value))
      (senior-tranche (unwrap! (map-get? tranches { tranche-type: SENIOR-TRANCHE }) 
                              ERR-TRANCHE-NOT-FOUND))
      (mezz-tranche (unwrap! (map-get? tranches { tranche-type: MEZZANINE-TRANCHE }) 
                            ERR-TRANCHE-NOT-FOUND))
      (equity-tranche (unwrap! (map-get? tranches { tranche-type: EQUITY-TRANCHE }) 
                              ERR-TRANCHE-NOT-FOUND))
    )
    (asserts! (is-authorized) ERR-NOT-AUTHORIZED)
    (asserts! (var-get pool-initialized) ERR-NOT-INITIALIZED)
    
    ;; Calculate interest owed to each tranche
    (let
      (
        (senior-interest (calculate-tranche-interest SENIOR-TRANCHE))
        (mezz-interest (calculate-tranche-interest MEZZANINE-TRANCHE))
        (equity-interest (calculate-tranche-interest EQUITY-TRANCHE))
        (total-interest-owed (+ (+ senior-interest mezz-interest) equity-interest))
      )
      
      ;; Distribute according to waterfall (senior first)
      (if (>= available-cash senior-interest)
        (begin
          (try! (update-tranche-interest SENIOR-TRANCHE senior-interest))
          (if (>= (- available-cash senior-interest) mezz-interest)
            (begin
              (try! (update-tranche-interest MEZZANINE-TRANCHE mezz-interest))
              (if (>= (- (- available-cash senior-interest) mezz-interest) equity-interest)
                (try! (update-tranche-interest EQUITY-TRANCHE equity-interest))
                (try! (update-tranche-interest EQUITY-TRANCHE 
                      (- (- available-cash senior-interest) mezz-interest)))
              )
            )
            (try! (update-tranche-interest MEZZANINE-TRANCHE 
                  (- available-cash senior-interest)))
          )
        )
        (try! (update-tranche-interest SENIOR-TRANCHE available-cash))
      )
      
      (var-set last-distribution-time stacks-block-height)
      (ok true)
    )
  )
)

(define-private (calculate-tranche-interest (tranche-type uint))
  (let
    (
      (tranche (unwrap-panic (map-get? tranches { tranche-type: tranche-type })))
      (time-since-last (- stacks-block-height (get last-payment-time tranche)))
    )
    (calculate-interest 
      (get current-investment tranche)
      (get interest-rate tranche)
      time-since-last)
  )
)

(define-private (update-tranche-interest (tranche-type uint) (interest-amount uint))
  (let
    (
      (tranche (unwrap! (map-get? tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
    )
    (map-set tranches { tranche-type: tranche-type }
      (merge tranche {
        accumulated-interest: (+ (get accumulated-interest tranche) interest-amount),
        last-payment-time: stacks-block-height
      })
    )
    (ok true)
  )
)

;; ==============================================
;; CLAIM FUNCTIONS
;; ==============================================

(define-public (claim-interest (tranche-type uint))
  (let
    (
      (position (unwrap! (map-get? investor-positions 
                         { investor: tx-sender, tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (tranche (unwrap! (map-get? tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (total-balance (default-to 
        { total-invested: u0, total-earned: u0 }
        (map-get? total-investor-balances { investor: tx-sender })))
      (interest-earned (unwrap! (calculate-investor-interest tx-sender tranche-type) ERR-DISTRIBUTION-FAILED))
    )
    (asserts! (> interest-earned u0) ERR-INVALID-AMOUNT)
    
    ;; Update investor position
    (map-set investor-positions { investor: tx-sender, tranche-type: tranche-type }
      (merge position {
        accumulated-interest: (+ (get accumulated-interest position) interest-earned),
        last-claim-time: stacks-block-height
      })
    )
    
    ;; Update total investor earnings
    (map-set total-investor-balances { investor: tx-sender }
      {
        total-invested: (get total-invested total-balance),
        total-earned: (+ (get total-earned total-balance) interest-earned)
      }
    )
    
    (ok interest-earned)
  )
)

(define-public (withdraw-investment (tranche-type uint) (amount uint))
  (let
    (
      (position (unwrap! (map-get? investor-positions 
                         { investor: tx-sender, tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (tranche (unwrap! (map-get? tranches { tranche-type: tranche-type }) ERR-TRANCHE-NOT-FOUND))
      (total-balance (unwrap! (map-get? total-investor-balances { investor: tx-sender }) 
                             ERR-INSUFFICIENT-BALANCE))
    )
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (<= amount (get investment-amount position)) ERR-INSUFFICIENT-BALANCE)
    (asserts! (>= stacks-block-height (var-get pool-maturity-time)) ERR-POOL-CLOSED)
    (asserts! (is-valid-tranche tranche-type) ERR-INVALID-TRANCHE)
    
    ;; Update tranche (tranche-type validated by successful map-get and is-valid-tranche)
    (map-set tranches { tranche-type: tranche-type }
      (merge tranche {
        current-investment: (- (get current-investment tranche) amount)
      })
    )
    
    ;; Update investor position
    (map-set investor-positions { investor: tx-sender, tranche-type: tranche-type }
      (merge position {
        investment-amount: (- (get investment-amount position) amount)
      })
    )
    
    ;; Update total investor balance
    (map-set total-investor-balances { investor: tx-sender }
      {
        total-invested: (- (get total-invested total-balance) amount),
        total-earned: (get total-earned total-balance)
      }
    )
    
    (ok amount)
  )
)

;; ==============================================
;; ADMINISTRATIVE FUNCTIONS
;; ==============================================

(define-public (add-authorized-manager (manager principal))
  (begin
    (asserts! (is-owner) ERR-OWNER-ONLY)
    (asserts! (not (is-eq manager CONTRACT-OWNER)) ERR-INVALID-PRINCIPAL)
    (asserts! (not (is-eq manager tx-sender)) ERR-INVALID-PRINCIPAL)
    (map-set authorized-managers { manager: manager } { is-authorized: true })
    (ok true)
  )
)

(define-public (remove-authorized-manager (manager principal))
  (begin
    (asserts! (is-owner) ERR-OWNER-ONLY)
    (asserts! (not (is-eq manager CONTRACT-OWNER)) ERR-INVALID-PRINCIPAL)
    (map-set authorized-managers { manager: manager } { is-authorized: false })
    (ok true)
  )
)

(define-public (close-pool)
  (begin
    (asserts! (is-owner) ERR-OWNER-ONLY)
    (var-set pool-status POOL-CLOSED)
    (ok true)
  )
)

(define-public (emergency-stop)
  (begin
    (asserts! (is-owner) ERR-OWNER-ONLY)
    (var-set pool-status POOL-DEFAULTED)
    (ok true)
  )
)

;; ==============================================
;; READ-ONLY FUNCTIONS
;; ==============================================

(define-read-only (get-pool-info)
  {
    initialized: (var-get pool-initialized),
    status: (var-get pool-status),
    total-value: (var-get total-pool-value),
    creation-time: (var-get pool-creation-time),
    maturity-time: (var-get pool-maturity-time),
    last-distribution: (var-get last-distribution-time)
  }
)

(define-read-only (get-tranche-info (tranche-type uint))
  (map-get? tranches { tranche-type: tranche-type })
)

(define-read-only (get-investor-position (investor principal) (tranche-type uint))
  (map-get? investor-positions { investor: investor, tranche-type: tranche-type })
)

(define-read-only (get-asset-info (asset-id uint))
  (map-get? pool-assets { asset-id: asset-id })
)

(define-read-only (get-total-investor-balance (investor principal))
  (map-get? total-investor-balances { investor: investor })
)

(define-read-only (is-manager-authorized (manager principal))
  (default-to false (get is-authorized (map-get? authorized-managers { manager: manager })))
)

(define-read-only (get-pool-utilization)
  (let
    (
      (senior (default-to { current-investment: u0, total-capacity: u1 } 
                         (map-get? tranches { tranche-type: SENIOR-TRANCHE })))
      (mezz (default-to { current-investment: u0, total-capacity: u1 } 
                       (map-get? tranches { tranche-type: MEZZANINE-TRANCHE })))
      (equity (default-to { current-investment: u0, total-capacity: u1 } 
                         (map-get? tranches { tranche-type: EQUITY-TRANCHE })))
    )
    {
      senior-utilization: (/ (* (get current-investment senior) u10000) (get total-capacity senior)),
      mezz-utilization: (/ (* (get current-investment mezz) u10000) (get total-capacity mezz)),
      equity-utilization: (/ (* (get current-investment equity) u10000) (get total-capacity equity))
    }
  )
)

;; ==============================================
;; UTILITY FUNCTIONS
;; ==============================================

(define-read-only (calculate-pool-yield)
  (let
    (
      (total-assets (var-get total-pool-value))
      (senior-investment (default-to u0 (get current-investment 
                                        (map-get? tranches { tranche-type: SENIOR-TRANCHE }))))
      (mezz-investment (default-to u0 (get current-investment 
                                      (map-get? tranches { tranche-type: MEZZANINE-TRANCHE }))))
      (equity-investment (default-to u0 (get current-investment 
                                        (map-get? tranches { tranche-type: EQUITY-TRANCHE }))))
      (total-investment (+ (+ senior-investment mezz-investment) equity-investment))
    )
    (if (> total-investment u0)
      (/ (* total-assets u10000) total-investment)
      u0
    )
  )
)

(define-read-only (get-time-to-maturity)
  (if (> (var-get pool-maturity-time) stacks-block-height)
    (- (var-get pool-maturity-time) stacks-block-height)
    u0
  )
)