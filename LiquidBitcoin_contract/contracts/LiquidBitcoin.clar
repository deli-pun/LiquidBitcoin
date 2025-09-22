
;; title: LiquidBitcoin
;; version: 1.0.0
;; summary: Cross-chain AMM liquidity pool for Liquid Network Bitcoin and Stacks tokens
;; description: A decentralized automated market maker enabling cross-chain liquidity
;;              between Bitcoin on Liquid Network and tokens on Stacks blockchain

;; traits
(define-trait sip-010-trait
  (
    (transfer (uint principal principal (optional (buff 34))) (response bool uint))
    (get-name () (response (string-ascii 32) uint))
    (get-symbol () (response (string-ascii 10) uint))
    (get-decimals () (response uint uint))
    (get-balance (principal) (response uint uint))
    (get-total-supply () (response uint uint))
    (get-token-uri () (response (optional (string-utf8 256)) uint))
  )
)

;; token definitions
(define-fungible-token liquid-bitcoin)
(define-fungible-token lp-token)

;; constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-OWNER-ONLY (err u100))
(define-constant ERR-NOT-TOKEN-OWNER (err u101))
(define-constant ERR-INSUFFICIENT-BALANCE (err u102))
(define-constant ERR-INSUFFICIENT-LIQUIDITY (err u103))
(define-constant ERR-INVALID-AMOUNT (err u104))
(define-constant ERR-SLIPPAGE-TOO-HIGH (err u105))
(define-constant ERR-POOL-NOT-INITIALIZED (err u106))
(define-constant ERR-POOL-ALREADY-INITIALIZED (err u107))
(define-constant ERR-INVALID-TOKEN (err u108))
(define-constant ERR-BRIDGE-NOT-AUTHORIZED (err u109))
(define-constant ERR-INVALID-BRIDGE-REQUEST (err u110))

(define-constant PRECISION u1000000) ;; 6 decimal precision
(define-constant MIN-LIQUIDITY u1000) ;; Minimum liquidity to prevent attacks
(define-constant FEE-RATE u3000) ;; 0.3% fee (3000/1000000)

;; data vars
(define-data-var pool-initialized bool false)
(define-data-var total-lp-supply uint u0)
(define-data-var reserve-bitcoin uint u0)
(define-data-var reserve-stx uint u0)
(define-data-var protocol-fee-rate uint u300) ;; 0.03% (300/1000000)
(define-data-var bridge-authorized bool false)
(define-data-var bridge-operator (optional principal) none)

;; data maps
(define-map liquidity-providers principal uint)
(define-map authorized-bridges principal bool)
(define-map bridge-requests
  uint
  {
    sender: principal,
    amount: uint,
    destination-chain: (string-ascii 20),
    destination-address: (string-ascii 64),
    status: (string-ascii 10), ;; "pending", "completed", "failed"
    created-at: uint
  }
)
(define-map user-balances principal { bitcoin: uint, stx: uint })

;; Bridge request counter
(define-data-var bridge-request-nonce uint u0)

;; public functions

;; Initialize the liquidity pool
(define-public (initialize-pool (initial-bitcoin uint) (initial-stx uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (not (var-get pool-initialized)) ERR-POOL-ALREADY-INITIALIZED)
    (asserts! (> initial-bitcoin u0) ERR-INVALID-AMOUNT)
    (asserts! (> initial-stx u0) ERR-INVALID-AMOUNT)

    ;; Transfer initial liquidity from owner
    (try! (stx-transfer? initial-stx tx-sender (as-contract tx-sender)))

    ;; Set initial reserves
    (var-set reserve-bitcoin initial-bitcoin)
    (var-set reserve-stx initial-stx)

    ;; Mint initial LP tokens (geometric mean)
    (let ((initial-liquidity (sqrt-approx (* initial-bitcoin initial-stx))))
      (try! (ft-mint? lp-token (- initial-liquidity MIN-LIQUIDITY) tx-sender))
      (try! (ft-mint? lp-token MIN-LIQUIDITY (as-contract tx-sender))) ;; Burn minimum liquidity
      (var-set total-lp-supply initial-liquidity)
      (map-set liquidity-providers tx-sender (- initial-liquidity MIN-LIQUIDITY))
    )

    (var-set pool-initialized true)
    (ok true)
  )
)

;; Add liquidity to the pool
(define-public (add-liquidity (bitcoin-amount uint) (stx-amount uint) (min-lp-tokens uint))
  (begin
    (asserts! (var-get pool-initialized) ERR-POOL-NOT-INITIALIZED)
    (asserts! (> bitcoin-amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> stx-amount u0) ERR-INVALID-AMOUNT)

    (let (
      (current-bitcoin (var-get reserve-bitcoin))
      (current-stx (var-get reserve-stx))
      (total-supply (var-get total-lp-supply))
      (lp-tokens-bitcoin (/ (* bitcoin-amount total-supply) current-bitcoin))
      (lp-tokens-stx (/ (* stx-amount total-supply) current-stx))
      (lp-tokens (if (< lp-tokens-bitcoin lp-tokens-stx) lp-tokens-bitcoin lp-tokens-stx))
    )
      (asserts! (>= lp-tokens min-lp-tokens) ERR-SLIPPAGE-TOO-HIGH)

      ;; Calculate actual amounts needed (proportional to reserves)
      (let (
        (actual-bitcoin-amount (/ (* lp-tokens current-bitcoin) total-supply))
        (actual-stx-amount (/ (* lp-tokens current-stx) total-supply))
      )
        ;; Transfer tokens from user
        (try! (stx-transfer? actual-stx-amount tx-sender (as-contract tx-sender)))

        ;; Update reserves
        (var-set reserve-bitcoin (+ current-bitcoin actual-bitcoin-amount))
        (var-set reserve-stx (+ current-stx actual-stx-amount))

        ;; Mint LP tokens
        (try! (ft-mint? lp-token lp-tokens tx-sender))
        (var-set total-lp-supply (+ total-supply lp-tokens))

        ;; Update user's liquidity position
        (map-set liquidity-providers
          tx-sender
          (+ (default-to u0 (map-get? liquidity-providers tx-sender)) lp-tokens)
        )

        (ok { lp-tokens: lp-tokens, bitcoin-used: actual-bitcoin-amount, stx-used: actual-stx-amount })
      )
    )
  )
)

;; Remove liquidity from the pool
(define-public (remove-liquidity (lp-amount uint) (min-bitcoin uint) (min-stx uint))
  (begin
    (asserts! (var-get pool-initialized) ERR-POOL-NOT-INITIALIZED)
    (asserts! (> lp-amount u0) ERR-INVALID-AMOUNT)

    (let (
      (user-lp-balance (default-to u0 (map-get? liquidity-providers tx-sender)))
      (total-supply (var-get total-lp-supply))
      (current-bitcoin (var-get reserve-bitcoin))
      (current-stx (var-get reserve-stx))
      (bitcoin-amount (/ (* lp-amount current-bitcoin) total-supply))
      (stx-amount (/ (* lp-amount current-stx) total-supply))
    )
      (asserts! (>= user-lp-balance lp-amount) ERR-INSUFFICIENT-BALANCE)
      (asserts! (>= bitcoin-amount min-bitcoin) ERR-SLIPPAGE-TOO-HIGH)
      (asserts! (>= stx-amount min-stx) ERR-SLIPPAGE-TOO-HIGH)

      ;; Burn LP tokens
      (try! (ft-burn? lp-token lp-amount tx-sender))

      ;; Transfer tokens to user
      (try! (as-contract (stx-transfer? stx-amount tx-sender tx-sender)))

      ;; Update reserves
      (var-set reserve-bitcoin (- current-bitcoin bitcoin-amount))
      (var-set reserve-stx (- current-stx stx-amount))
      (var-set total-lp-supply (- total-supply lp-amount))

      ;; Update user's liquidity position
      (map-set liquidity-providers tx-sender (- user-lp-balance lp-amount))

      (ok { bitcoin-amount: bitcoin-amount, stx-amount: stx-amount })
    )
  )
)

;; Swap STX for Bitcoin
(define-public (swap-stx-for-bitcoin (stx-in uint) (min-bitcoin-out uint))
  (begin
    (asserts! (var-get pool-initialized) ERR-POOL-NOT-INITIALIZED)
    (asserts! (> stx-in u0) ERR-INVALID-AMOUNT)

    (let (
      (current-bitcoin (var-get reserve-bitcoin))
      (current-stx (var-get reserve-stx))
      (stx-in-after-fee (- stx-in (/ (* stx-in FEE-RATE) PRECISION)))
      (bitcoin-out (/ (* stx-in-after-fee current-bitcoin) (+ current-stx stx-in-after-fee)))
    )
      (asserts! (>= bitcoin-out min-bitcoin-out) ERR-SLIPPAGE-TOO-HIGH)
      (asserts! (< bitcoin-out current-bitcoin) ERR-INSUFFICIENT-LIQUIDITY)

      ;; Transfer STX from user
      (try! (stx-transfer? stx-in tx-sender (as-contract tx-sender)))

      ;; Update reserves
      (var-set reserve-bitcoin (- current-bitcoin bitcoin-out))
      (var-set reserve-stx (+ current-stx stx-in))

      ;; Update user bitcoin balance (for bridge withdrawal)
      (let ((current-user-balance (default-to { bitcoin: u0, stx: u0 } (map-get? user-balances tx-sender))))
        (map-set user-balances tx-sender
          { bitcoin: (+ (get bitcoin current-user-balance) bitcoin-out),
            stx: (get stx current-user-balance) }
        )
      )

      (ok bitcoin-out)
    )
  )
)

;; Swap Bitcoin for STX
(define-public (swap-bitcoin-for-stx (bitcoin-in uint) (min-stx-out uint))
  (begin
    (asserts! (var-get pool-initialized) ERR-POOL-NOT-INITIALIZED)
    (asserts! (> bitcoin-in u0) ERR-INVALID-AMOUNT)

    (let ((current-user-balance (default-to { bitcoin: u0, stx: u0 } (map-get? user-balances tx-sender))))
      (asserts! (>= (get bitcoin current-user-balance) bitcoin-in) ERR-INSUFFICIENT-BALANCE)

      (let (
        (current-bitcoin (var-get reserve-bitcoin))
        (current-stx (var-get reserve-stx))
        (bitcoin-in-after-fee (- bitcoin-in (/ (* bitcoin-in FEE-RATE) PRECISION)))
        (stx-out (/ (* bitcoin-in-after-fee current-stx) (+ current-bitcoin bitcoin-in-after-fee)))
      )
        (asserts! (>= stx-out min-stx-out) ERR-SLIPPAGE-TOO-HIGH)
        (asserts! (< stx-out current-stx) ERR-INSUFFICIENT-LIQUIDITY)

        ;; Update user bitcoin balance
        (map-set user-balances tx-sender
          { bitcoin: (- (get bitcoin current-user-balance) bitcoin-in),
            stx: (get stx current-user-balance) }
        )

        ;; Transfer STX to user
        (try! (as-contract (stx-transfer? stx-out tx-sender tx-sender)))

        ;; Update reserves
        (var-set reserve-bitcoin (+ current-bitcoin bitcoin-in))
        (var-set reserve-stx (- current-stx stx-out))

        (ok stx-out)
      )
    )
  )
)

;; Bridge Bitcoin from Liquid Network (only authorized bridges)
(define-public (bridge-bitcoin-in (amount uint) (user principal) (liquid-tx-id (string-ascii 64)))
  (begin
    (asserts! (default-to false (map-get? authorized-bridges tx-sender)) ERR-BRIDGE-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)

    ;; Credit user's bitcoin balance
    (let ((current-user-balance (default-to { bitcoin: u0, stx: u0 } (map-get? user-balances user))))
      (map-set user-balances user
        { bitcoin: (+ (get bitcoin current-user-balance) amount),
          stx: (get stx current-user-balance) }
      )
    )

    (ok true)
  )
)

;; Request bridge Bitcoin to Liquid Network
(define-public (bridge-bitcoin-out (amount uint) (destination-address (string-ascii 64)))
  (begin
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)

    (let ((current-user-balance (default-to { bitcoin: u0, stx: u0 } (map-get? user-balances tx-sender))))
      (asserts! (>= (get bitcoin current-user-balance) amount) ERR-INSUFFICIENT-BALANCE)

      ;; Deduct from user balance
      (map-set user-balances tx-sender
        { bitcoin: (- (get bitcoin current-user-balance) amount),
          stx: (get stx current-user-balance) }
      )

      ;; Create bridge request
      (let ((request-id (+ (var-get bridge-request-nonce) u1)))
        (map-set bridge-requests request-id {
          sender: tx-sender,
          amount: amount,
          destination-chain: "liquid",
          destination-address: destination-address,
          status: "pending",
          created-at: block-height
        })
        (var-set bridge-request-nonce request-id)

        (ok request-id)
      )
    )
  )
)

;; Admin functions

;; Authorize a bridge operator
(define-public (authorize-bridge (bridge principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (map-set authorized-bridges bridge true)
    (ok true)
  )
)

;; Revoke bridge authorization
(define-public (revoke-bridge-authorization (bridge principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (map-delete authorized-bridges bridge)
    (ok true)
  )
)

;; Update protocol fee rate
(define-public (set-protocol-fee-rate (new-rate uint))
  (begin
    (asserts! (is-eq tx-sender CONTRACT-OWNER) ERR-OWNER-ONLY)
    (asserts! (<= new-rate u50000) ERR-INVALID-AMOUNT) ;; Max 5%
    (var-set protocol-fee-rate new-rate)
    (ok true)
  )
)

;; Complete bridge request (only authorized bridges)
(define-public (complete-bridge-request (request-id uint) (success bool))
  (begin
    (asserts! (default-to false (map-get? authorized-bridges tx-sender)) ERR-BRIDGE-NOT-AUTHORIZED)

    (match (map-get? bridge-requests request-id)
      request-data (begin
        (map-set bridge-requests request-id
          (merge request-data { status: (if success "completed" "failed") }))

        ;; If failed, refund the user
        (if (not success)
          (let ((current-user-balance (default-to { bitcoin: u0, stx: u0 }
                                        (map-get? user-balances (get sender request-data)))))
            (map-set user-balances (get sender request-data)
              { bitcoin: (+ (get bitcoin current-user-balance) (get amount request-data)),
                stx: (get stx current-user-balance) }
            )
          )
          true
        )
        (ok true)
      )
      ERR-INVALID-BRIDGE-REQUEST
    )
  )
)

;; read only functions

;; Get pool reserves
(define-read-only (get-reserves)
  {
    bitcoin: (var-get reserve-bitcoin),
    stx: (var-get reserve-stx)
  }
)

;; Get user's liquidity position
(define-read-only (get-user-liquidity (user principal))
  (default-to u0 (map-get? liquidity-providers user))
)

;; Get user's token balances
(define-read-only (get-user-balance (user principal))
  (default-to { bitcoin: u0, stx: u0 } (map-get? user-balances user))
)

;; Calculate swap output (STX to Bitcoin)
(define-read-only (get-stx-to-bitcoin-price (stx-in uint))
  (if (var-get pool-initialized)
    (let (
      (current-bitcoin (var-get reserve-bitcoin))
      (current-stx (var-get reserve-stx))
      (stx-in-after-fee (- stx-in (/ (* stx-in FEE-RATE) PRECISION)))
    )
      (some (/ (* stx-in-after-fee current-bitcoin) (+ current-stx stx-in-after-fee)))
    )
    none
  )
)

;; Calculate swap output (Bitcoin to STX)
(define-read-only (get-bitcoin-to-stx-price (bitcoin-in uint))
  (if (var-get pool-initialized)
    (let (
      (current-bitcoin (var-get reserve-bitcoin))
      (current-stx (var-get reserve-stx))
      (bitcoin-in-after-fee (- bitcoin-in (/ (* bitcoin-in FEE-RATE) PRECISION)))
    )
      (some (/ (* bitcoin-in-after-fee current-stx) (+ current-bitcoin bitcoin-in-after-fee)))
    )
    none
  )
)

;; Get bridge request details
(define-read-only (get-bridge-request (request-id uint))
  (map-get? bridge-requests request-id)
)

;; Check if bridge is authorized
(define-read-only (is-bridge-authorized (bridge principal))
  (default-to false (map-get? authorized-bridges bridge))
)

;; Get pool statistics
(define-read-only (get-pool-stats)
  {
    initialized: (var-get pool-initialized),
    total-lp-supply: (var-get total-lp-supply),
    bitcoin-reserve: (var-get reserve-bitcoin),
    stx-reserve: (var-get reserve-stx),
    protocol-fee-rate: (var-get protocol-fee-rate)
  }
)

;; private functions

;; Simple square root approximation for initial liquidity calculation
(define-private (sqrt-approx (n uint))
  (if (< n u4)
    n
    (if (< n u16)
      u4
      (if (< n u64)
        u8
        (if (< n u256)
          u16
          (if (< n u1024)
            u32
            (if (< n u4096)
              u64
              (if (< n u16384)
                u128
                (if (< n u65536)
                  u256
                  (if (< n u262144)
                    u512
                    u1024
                  )
                )
              )
            )
          )
        )
      )
    )
  )
)
