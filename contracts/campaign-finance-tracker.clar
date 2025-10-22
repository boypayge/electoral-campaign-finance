;; campaign-finance-tracker
;; Tracks campaign contributions and expenditures with automated compliance reporting

(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-exceeds-limit (err u102))

(define-data-var next-campaign-id uint u1)
(define-data-var next-transaction-id uint u1)

(define-map campaigns
  { campaign-id: uint }
  {
    candidate: principal,
    candidate-name: (string-utf8 100),
    office: (string-ascii 100),
    total-contributions: uint,
    total-expenditures: uint,
    active: bool
  }
)

(define-map transactions
  { transaction-id: uint }
  {
    campaign-id: uint,
    transaction-type: (string-ascii 20),
    amount: uint,
    contributor-name: (optional (string-utf8 100)),
    vendor-name: (optional (string-utf8 100)),
    description: (string-utf8 200),
    transaction-date: uint
  }
)

(define-map contribution-limits
  { limit-type: (string-ascii 50) }
  { max-amount: uint }
)

(define-read-only (get-campaign (campaign-id uint))
  (map-get? campaigns { campaign-id: campaign-id })
)

(define-read-only (get-transaction (transaction-id uint))
  (map-get? transactions { transaction-id: transaction-id })
)

(define-read-only (get-contribution-limit (limit-type (string-ascii 50)))
  (map-get? contribution-limits { limit-type: limit-type })
)

(define-public (register-campaign
    (candidate principal)
    (candidate-name (string-utf8 100))
    (office (string-ascii 100))
  )
  (let ((campaign-id (var-get next-campaign-id)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set campaigns
      { campaign-id: campaign-id }
      {
        candidate: candidate,
        candidate-name: candidate-name,
        office: office,
        total-contributions: u0,
        total-expenditures: u0,
        active: true
      })
    (var-set next-campaign-id (+ campaign-id u1))
    (ok campaign-id))
)

(define-public (record-contribution
    (campaign-id uint)
    (amount uint)
    (contributor-name (string-utf8 100))
  )
  (let 
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (transaction-id (var-get next-transaction-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set transactions
      { transaction-id: transaction-id }
      {
        campaign-id: campaign-id,
        transaction-type: "contribution",
        amount: amount,
        contributor-name: (some contributor-name),
        vendor-name: none,
        description: u"Campaign contribution",
        transaction-date: stacks-block-height
      })
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { total-contributions: (+ (get total-contributions campaign) amount) }))
    (var-set next-transaction-id (+ transaction-id u1))
    (ok transaction-id))
)

(define-public (record-expenditure
    (campaign-id uint)
    (amount uint)
    (vendor-name (string-utf8 100))
    (description (string-utf8 200))
  )
  (let 
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (transaction-id (var-get next-transaction-id))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set transactions
      { transaction-id: transaction-id }
      {
        campaign-id: campaign-id,
        transaction-type: "expenditure",
        amount: amount,
        contributor-name: none,
        vendor-name: (some vendor-name),
        description: description,
        transaction-date: stacks-block-height
      })
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { total-expenditures: (+ (get total-expenditures campaign) amount) }))
    (var-set next-transaction-id (+ transaction-id u1))
    (ok transaction-id))
)

(define-public (set-contribution-limit
    (limit-type (string-ascii 50))
    (max-amount uint)
  )
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set contribution-limits
      { limit-type: limit-type }
      { max-amount: max-amount })
    (ok true))
)

(define-public (close-campaign (campaign-id uint))
  (let ((campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { active: false }))
    (ok true))
)
