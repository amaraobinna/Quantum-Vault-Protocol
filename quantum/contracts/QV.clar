;; Quantum Vault Protocol
;; A robust yield optimization protocol for sBTC with auto-reinvestment and multi-vault support

;; Constants
(define-constant vault-administrator tx-sender)
(define-constant err-admin-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-insufficient-funds (err u102))
(define-constant err-invalid-parameter (err u103))
(define-constant err-vault-suspended (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-already-exists (err u106))
(define-constant err-slippage-exceeded (err u107))

;; Data Variables
(define-data-var platform-fee-basis-points uint u250) ;; 2.5% (basis points)
(define-data-var profit-share-basis-points uint u1000) ;; 10% on profits
(define-data-var aggregate-locked-capital uint u0)
(define-data-var reserve-wallet principal vault-administrator)
(define-data-var auto-reinvest-active bool true)

;; Data Maps
(define-map investment-vaults
  uint
  {
    name: (string-ascii 50),
    protocol: (string-ascii 30),
    apy: uint,
    tvl: uint,
    risk-score: uint, ;; 1-10
    is-active: bool,
    last-harvest: uint
  }
)

(define-map participant-positions
  {participant: principal, vault-id: uint}
  {
    capital: uint,
    ownership-units: uint,
    entry-block: uint,
    last-reinvest: uint,
    accrued-yield: uint
  }
)

(define-map vault-reserves
  uint
  {
    aggregate-capital: uint,
    aggregate-units: uint,
    accumulated-yield: uint
  }
)

(define-map participant-aggregate-capital
  principal
  uint
)

(define-map authorized-executors
  principal
  bool
)

;; Read-only functions
(define-read-only (get-investment-vault (vault-id uint))
  (map-get? investment-vaults vault-id)
)

(define-read-only (get-participant-position (participant principal) (vault-id uint))
  (map-get? participant-positions {participant: participant, vault-id: vault-id})
)

(define-read-only (get-vault-reserves (vault-id uint))
  (map-get? vault-reserves vault-id)
)

(define-read-only (get-participant-aggregate-capital (participant principal))
  (default-to u0 (map-get? participant-aggregate-capital participant))
)

(define-read-only (compute-ownership-units (capital uint) (vault-id uint))
  (let (
    (reserves (default-to {aggregate-capital: u0, aggregate-units: u0, accumulated-yield: u0}
              (map-get? vault-reserves vault-id)))
    (aggregate-capital (get aggregate-capital reserves))
    (aggregate-units (get aggregate-units reserves))
  )
    (if (is-eq aggregate-units u0)
      capital
      (/ (* capital aggregate-units) aggregate-capital)
    )
  )
)

(define-read-only (compute-redemption-capital (ownership-units uint) (vault-id uint))
  (let (
    (reserves (default-to {aggregate-capital: u0, aggregate-units: u0, accumulated-yield: u0}
              (map-get? vault-reserves vault-id)))
    (aggregate-capital (get aggregate-capital reserves))
    (aggregate-units (get aggregate-units reserves))
  )
    (if (is-eq aggregate-units u0)
      u0
      (/ (* ownership-units aggregate-capital) aggregate-units)
    )
  )
)

(define-read-only (get-platform-fee-rate)
  (var-get platform-fee-basis-points)
)

(define-read-only (get-profit-share-rate)
  (var-get profit-share-basis-points)
)

(define-read-only (get-aggregate-locked-capital)
  (var-get aggregate-locked-capital)
)

(define-read-only (is-authorized-executor (participant principal))
  (default-to false (map-get? authorized-executors participant))
)

;; Private functions
(define-private (compute-fee-amount (capital uint) (fee-basis-points uint))
  (/ (* capital fee-basis-points) u10000)
)

;; Public functions - Vault Management
(define-public (initialize-vault 
  (vault-id uint)
  (name (string-ascii 50))
  (protocol (string-ascii 30))
  (apy uint)
  (risk-score uint)
)
  (begin
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (asserts! (is-none (map-get? investment-vaults vault-id)) err-already-exists)
    (asserts! (> vault-id u0) err-invalid-parameter)
    (asserts! (> (len name) u0) err-invalid-parameter)
    (asserts! (> (len protocol) u0) err-invalid-parameter)
    (asserts! (<= apy u100000) err-invalid-parameter) ;; Max 1000% APY
    (asserts! (<= risk-score u10) err-invalid-parameter)
    
    (map-set investment-vaults vault-id {
      name: name,
      protocol: protocol,
      apy: apy,
      tvl: u0,
      risk-score: risk-score,
      is-active: true,
      last-harvest: stacks-block-height
    })
    
    (map-set vault-reserves vault-id {
      aggregate-capital: u0,
      aggregate-units: u0,
      accumulated-yield: u0
    })
    
    (ok true)
  )
)

(define-public (modify-vault-apy (vault-id uint) (updated-apy uint))
  (let (
    (vault (unwrap! (map-get? investment-vaults vault-id) err-not-found))
    (validated-vault-id vault-id)
    (validated-apy updated-apy)
  )
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (asserts! (> validated-vault-id u0) err-invalid-parameter)
    (asserts! (<= validated-apy u100000) err-invalid-parameter)
    
    (map-set investment-vaults validated-vault-id (merge vault {apy: validated-apy}))
    (ok true)
  )
)

(define-public (suspend-vault (vault-id uint))
  (let (
    (vault (unwrap! (map-get? investment-vaults vault-id) err-not-found))
    (validated-vault-id vault-id)
  )
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (asserts! (> validated-vault-id u0) err-invalid-parameter)
    
    (map-set investment-vaults validated-vault-id (merge vault {is-active: false}))
    (ok true)
  )
)

(define-public (reactivate-vault (vault-id uint))
  (let (
    (vault (unwrap! (map-get? investment-vaults vault-id) err-not-found))
    (validated-vault-id vault-id)
  )
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (asserts! (> validated-vault-id u0) err-invalid-parameter)
    
    (map-set investment-vaults validated-vault-id (merge vault {is-active: true}))
    (ok true)
  )
)

;; Public functions - Participant Operations
(define-public (allocate-capital (vault-id uint) (capital uint))
  (let (
    (vault (unwrap! (map-get? investment-vaults vault-id) err-not-found))
    (reserves (default-to {aggregate-capital: u0, aggregate-units: u0, accumulated-yield: u0}
              (map-get? vault-reserves vault-id)))
    (ownership-units (compute-ownership-units capital vault-id))
    (platform-fee (compute-fee-amount capital (var-get platform-fee-basis-points)))
    (net-capital (- capital platform-fee))
    (current-position (default-to {capital: u0, ownership-units: u0, entry-block: u0, 
                                   last-reinvest: u0, accrued-yield: u0}
                      (map-get? participant-positions {participant: tx-sender, vault-id: vault-id})))
  )
    (asserts! (> vault-id u0) err-invalid-parameter)
    (asserts! (> capital u0) err-invalid-parameter)
    (asserts! (get is-active vault) err-vault-suspended)
    
    ;; Update participant position
    (map-set participant-positions 
      {participant: tx-sender, vault-id: vault-id}
      {
        capital: (+ (get capital current-position) net-capital),
        ownership-units: (+ (get ownership-units current-position) ownership-units),
        entry-block: (if (is-eq (get capital current-position) u0) 
                         stacks-block-height 
                         (get entry-block current-position)),
        last-reinvest: stacks-block-height,
        accrued-yield: (get accrued-yield current-position)
      }
    )
    
    ;; Update vault reserves
    (map-set vault-reserves vault-id {
      aggregate-capital: (+ (get aggregate-capital reserves) net-capital),
      aggregate-units: (+ (get aggregate-units reserves) ownership-units),
      accumulated-yield: (get accumulated-yield reserves)
    })
    
    ;; Update participant aggregate capital
    (map-set participant-aggregate-capital tx-sender 
      (+ (get-participant-aggregate-capital tx-sender) net-capital))
    
    ;; Update aggregate locked capital
    (var-set aggregate-locked-capital (+ (var-get aggregate-locked-capital) net-capital))
    
    (ok {ownership-units: ownership-units, net-capital: net-capital, platform-fee: platform-fee})
  )
)

(define-public (redeem-capital (vault-id uint) (ownership-units uint))
  (let (
    (validated-vault-id vault-id)
    (validated-units ownership-units)
    (vault (unwrap! (map-get? investment-vaults validated-vault-id) err-not-found))
    (participant-position (unwrap! (map-get? participant-positions {participant: tx-sender, vault-id: validated-vault-id}) 
                   err-not-found))
    (reserves (unwrap! (map-get? vault-reserves validated-vault-id) err-not-found))
    (redemption-capital (compute-redemption-capital validated-units validated-vault-id))
  )
    (asserts! (> validated-vault-id u0) err-invalid-parameter)
    (asserts! (> validated-units u0) err-invalid-parameter)
    (asserts! (>= (get ownership-units participant-position) validated-units) err-insufficient-funds)
    (asserts! (>= (get aggregate-capital reserves) redemption-capital) err-insufficient-funds)
    
    ;; Update participant position
    (map-set participant-positions 
      {participant: tx-sender, vault-id: validated-vault-id}
      (merge participant-position {
        capital: (- (get capital participant-position) redemption-capital),
        ownership-units: (- (get ownership-units participant-position) validated-units)
      })
    )
    
    ;; Update vault reserves
    (map-set vault-reserves validated-vault-id {
      aggregate-capital: (- (get aggregate-capital reserves) redemption-capital),
      aggregate-units: (- (get aggregate-units reserves) validated-units),
      accumulated-yield: (get accumulated-yield reserves)
    })
    
    ;; Update participant aggregate capital
    (map-set participant-aggregate-capital tx-sender 
      (- (get-participant-aggregate-capital tx-sender) redemption-capital))
    
    ;; Update aggregate locked capital
    (var-set aggregate-locked-capital (- (var-get aggregate-locked-capital) redemption-capital))
    
    (ok {capital: redemption-capital, ownership-units: validated-units})
  )
)

(define-public (reinvest-yield (vault-id uint))
  (let (
    (vault (unwrap! (map-get? investment-vaults vault-id) err-not-found))
    (participant-position (unwrap! (map-get? participant-positions {participant: tx-sender, vault-id: vault-id}) 
                   err-not-found))
    (yield-amount (get accrued-yield participant-position))
    (profit-share (compute-fee-amount yield-amount (var-get profit-share-basis-points)))
    (net-yield (- yield-amount profit-share))
    (new-units (compute-ownership-units net-yield vault-id))
  )
    (asserts! (get is-active vault) err-vault-suspended)
    (asserts! (> yield-amount u0) err-invalid-parameter)
    
    ;; Update participant position with reinvested yield
    (map-set participant-positions 
      {participant: tx-sender, vault-id: vault-id}
      (merge participant-position {
        capital: (+ (get capital participant-position) net-yield),
        ownership-units: (+ (get ownership-units participant-position) new-units),
        last-reinvest: stacks-block-height,
        accrued-yield: u0
      })
    )
    
    (ok {reinvested: net-yield, profit-share: profit-share, new-units: new-units})
  )
)

(define-public (execute-harvest (vault-id uint) (yield-amount uint))
  (let ((vault (unwrap! (map-get? investment-vaults vault-id) err-not-found)))
    (asserts! (or (is-eq tx-sender vault-administrator) (is-authorized-executor tx-sender)) err-unauthorized)
    (asserts! (get is-active vault) err-vault-suspended)
    
    (map-set investment-vaults vault-id (merge vault {last-harvest: stacks-block-height}))
    (ok true)
  )
)

;; Admin functions
(define-public (configure-platform-fee (updated-fee uint))
  (begin
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (asserts! (<= updated-fee u1000) err-invalid-parameter) ;; Max 10%
    (var-set platform-fee-basis-points updated-fee)
    (ok true)
  )
)

(define-public (configure-profit-share (updated-fee uint))
  (begin
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (asserts! (<= updated-fee u2000) err-invalid-parameter) ;; Max 20%
    (var-set profit-share-basis-points updated-fee)
    (ok true)
  )
)

(define-public (authorize-executor (executor principal))
  (let ((validated-executor executor))
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (asserts! (not (is-eq validated-executor vault-administrator)) err-invalid-parameter)
    (map-set authorized-executors validated-executor true)
    (ok true)
  )
)

(define-public (revoke-executor (executor principal))
  (let ((validated-executor executor))
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (asserts! (not (is-eq validated-executor vault-administrator)) err-invalid-parameter)
    (map-set authorized-executors validated-executor false)
    (ok true)
  )
)

(define-public (toggle-auto-reinvest)
  (begin
    (asserts! (is-eq tx-sender vault-administrator) err-admin-only)
    (var-set auto-reinvest-active (not (var-get auto-reinvest-active)))
    (ok (var-get auto-reinvest-active))
  )
)