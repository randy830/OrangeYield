;; OrangeYield - Bitcoin-native Yield Aggregator on Stacks
;; Aggregates yields across Stacks DeFi protocols (ALEX, Bitflow)
;; with auto-compounding and share-based accounting.

;; ============================================================
;; CONSTANTS
;; ============================================================

(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-OWNER (err u100))
(define-constant ERR-ZERO-AMOUNT (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE (err u102))
(define-constant ERR-STRATEGY-NOT-FOUND (err u103))
(define-constant ERR-STRATEGY-INACTIVE (err u104))
(define-constant ERR-STRATEGY-EXISTS (err u105))
(define-constant ERR-NO-SHARES (err u106))
(define-constant ERR-VAULT-PAUSED (err u107))
(define-constant ERR-SLIPPAGE-EXCEEDED (err u108))
(define-constant ERR-MAX-STRATEGIES (err u109))

(define-constant MAX-STRATEGIES u10)
(define-constant PRECISION u1000000)
(define-constant PERFORMANCE-FEE-BPS u1000)
(define-constant BPS-DENOMINATOR u10000)

;; ============================================================
;; DATA VARS
;; ============================================================

(define-data-var vault-paused bool false)
(define-data-var total-shares uint u0)
(define-data-var total-assets uint u0)
(define-data-var strategy-count uint u0)
(define-data-var treasury principal CONTRACT-OWNER)
(define-data-var last-harvest-block uint u0)
(define-data-var accumulated-fees uint u0)
(define-data-var harvest-count uint u0)

;; ============================================================
;; DATA MAPS
;; ============================================================

(define-map user-shares
  { user: principal }
  { shares: uint }
)

(define-map strategies
  { strategy-id: uint }
  {
    name: (string-ascii 64),
    contract-address: principal,
    allocation-bps: uint,
    deposited: uint,
    yield-earned: uint,
    active: bool,
    last-updated: uint
  }
)

(define-map harvest-log
  { harvest-id: uint }
  {
    block: uint,
    yield-collected: uint,
    fee-taken: uint,
    new-total-assets: uint
  }
)

;; ============================================================
;; READ-ONLY FUNCTIONS
;; ============================================================

(define-read-only (get-shares (user principal))
  (default-to { shares: u0 } (map-get? user-shares { user: user }))
)

(define-read-only (shares-to-assets (shares uint))
  (let (
    (ts (var-get total-shares))
    (ta (var-get total-assets))
  )
    (if (is-eq ts u0)
      u0
      (/ (* shares ta) ts)
    )
  )
)

(define-read-only (assets-to-shares (amount uint))
  (let (
    (ts (var-get total-shares))
    (ta (var-get total-assets))
  )
    (if (is-eq ts u0)
      amount
      (/ (* amount ts) ta)
    )
  )
)

(define-read-only (get-user-balance (user principal))
  (shares-to-assets (get shares (get-shares user)))
)

(define-read-only (get-vault-info)
  {
    total-assets: (var-get total-assets),
    total-shares: (var-get total-shares),
    strategy-count: (var-get strategy-count),
    paused: (var-get vault-paused),
    last-harvest: (var-get last-harvest-block),
    accumulated-fees: (var-get accumulated-fees)
  }
)

(define-read-only (get-strategy (strategy-id uint))
  (map-get? strategies { strategy-id: strategy-id })
)

(define-read-only (get-harvest (harvest-id uint))
  (map-get? harvest-log { harvest-id: harvest-id })
)

(define-read-only (preview-deposit (amount uint))
  (assets-to-shares amount)
)

(define-read-only (preview-withdraw (shares uint))
  (shares-to-assets shares)
)

;; ============================================================
;; PRIVATE HELPERS
;; ============================================================

(define-private (is-owner)
  (is-eq tx-sender CONTRACT-OWNER)
)

(define-private (assert-not-paused)
  (if (var-get vault-paused)
    ERR-VAULT-PAUSED
    (ok true)
  )
)

(define-private (calculate-fee (yield-amount uint))
  (/ (* yield-amount PERFORMANCE-FEE-BPS) BPS-DENOMINATOR)
)

;; ============================================================
;; DEPOSIT
;; ============================================================

(define-public (deposit (amount uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> amount u0) ERR-ZERO-AMOUNT)
    (let (
      (shares-to-mint (assets-to-shares amount))
      (current-shares (get shares (get-shares tx-sender)))
    )
      (try! (stx-transfer? amount tx-sender (as-contract tx-sender)))
      (map-set user-shares
        { user: tx-sender }
        { shares: (+ current-shares shares-to-mint) }
      )
      (var-set total-shares (+ (var-get total-shares) shares-to-mint))
      (var-set total-assets (+ (var-get total-assets) amount))
      (print {
        event: "deposit",
        user: tx-sender,
        amount: amount,
        shares-minted: shares-to-mint,
        block: block-height
      })
      (ok shares-to-mint)
    )
  )
)

;; ============================================================
;; WITHDRAW
;; ============================================================

(define-public (withdraw (shares uint))
  (begin
    (try! (assert-not-paused))
    (asserts! (> shares u0) ERR-ZERO-AMOUNT)
    (let (
      (current-shares (get shares (get-shares tx-sender)))
      (stx-amount (shares-to-assets shares))
    )
      (asserts! (>= current-shares shares) ERR-INSUFFICIENT-BALANCE)
      (asserts! (> stx-amount u0) ERR-NO-SHARES)
      (map-set user-shares
        { user: tx-sender }
        { shares: (- current-shares shares) }
      )
      (var-set total-shares (- (var-get total-shares) shares))
      (var-set total-assets (- (var-get total-assets) stx-amount))
      (try! (as-contract (stx-transfer? stx-amount tx-sender tx-sender)))
      (print {
        event: "withdraw",
        user: tx-sender,
        shares-burned: shares,
        stx-returned: stx-amount,
        block: block-height
      })
      (ok stx-amount)
    )
  )
)

;; ============================================================
;; HARVEST (owner only)
;; ============================================================

(define-public (harvest (simulated-yield uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (> simulated-yield u0) ERR-ZERO-AMOUNT)
    (let (
      (fee (calculate-fee simulated-yield))
      (net-yield (- simulated-yield fee))
      (harvest-id (var-get harvest-count))
    )
      (var-set accumulated-fees (+ (var-get accumulated-fees) fee))
      (var-set total-assets (+ (var-get total-assets) net-yield))
      (var-set last-harvest-block block-height)
      (map-set harvest-log
        { harvest-id: harvest-id }
        {
          block: block-height,
          yield-collected: simulated-yield,
          fee-taken: fee,
          new-total-assets: (var-get total-assets)
        }
      )
      (var-set harvest-count (+ harvest-id u1))
      (print {
        event: "harvest",
        yield: simulated-yield,
        fee: fee,
        net-compounded: net-yield,
        total-assets: (var-get total-assets),
        block: block-height
      })
      (ok net-yield)
    )
  )
)

;; ============================================================
;; STRATEGY MANAGEMENT (owner only)
;; ============================================================

(define-public (add-strategy
  (name (string-ascii 64))
  (contract-address principal)
  (allocation-bps uint)
)
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (asserts! (< (var-get strategy-count) MAX-STRATEGIES) ERR-MAX-STRATEGIES)
    (let ((sid (var-get strategy-count)))
      (map-set strategies
        { strategy-id: sid }
        {
          name: name,
          contract-address: contract-address,
          allocation-bps: allocation-bps,
          deposited: u0,
          yield-earned: u0,
          active: true,
          last-updated: block-height
        }
      )
      (var-set strategy-count (+ sid u1))
      (print {
        event: "strategy-added",
        strategy-id: sid,
        name: name,
        contract: contract-address,
        allocation-bps: allocation-bps
      })
      (ok sid)
    )
  )
)

(define-public (deactivate-strategy (strategy-id uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (let ((strategy (unwrap! (map-get? strategies { strategy-id: strategy-id }) ERR-STRATEGY-NOT-FOUND)))
      (map-set strategies
        { strategy-id: strategy-id }
        (merge strategy { active: false, last-updated: block-height })
      )
      (print { event: "strategy-deactivated", strategy-id: strategy-id })
      (ok true)
    )
  )
)

(define-public (update-allocation (strategy-id uint) (new-bps uint))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (let ((strategy (unwrap! (map-get? strategies { strategy-id: strategy-id }) ERR-STRATEGY-NOT-FOUND)))
      (asserts! (get active strategy) ERR-STRATEGY-INACTIVE)
      (map-set strategies
        { strategy-id: strategy-id }
        (merge strategy { allocation-bps: new-bps, last-updated: block-height })
      )
      (print { event: "allocation-updated", strategy-id: strategy-id, new-bps: new-bps })
      (ok true)
    )
  )
)

;; ============================================================
;; ADMIN
;; ============================================================

(define-public (set-paused (paused bool))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (var-set vault-paused paused)
    (print { event: "vault-pause-updated", paused: paused })
    (ok true)
  )
)

(define-public (claim-fees)
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (let (
      (fees (var-get accumulated-fees))
      (tsy (var-get treasury))
    )
      (asserts! (> fees u0) ERR-ZERO-AMOUNT)
      (var-set accumulated-fees u0)
      (try! (as-contract (stx-transfer? fees tx-sender tsy)))
      (print { event: "fees-claimed", amount: fees, treasury: tsy })
      (ok fees)
    )
  )
)

(define-public (set-treasury (new-treasury principal))
  (begin
    (asserts! (is-owner) ERR-NOT-OWNER)
    (var-set treasury new-treasury)
    (ok true)
  )
)