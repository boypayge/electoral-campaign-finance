;; campaign-finance-tracker
;; Tracks campaign contributions and expenditures with automated compliance reporting

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-exceeds-limit (err u102))
(define-constant err-campaign-inactive (err u103))
(define-constant err-insufficient-funds (err u104))
(define-constant err-unauthorized (err u105))
(define-constant err-invalid-amount (err u106))
(define-constant err-duplicate-contributor (err u107))

;; Data variables
(define-data-var next-campaign-id uint u1)
(define-data-var next-transaction-id uint u1)
(define-data-var next-violation-id uint u1)
(define-data-var total-campaigns uint u0)
(define-data-var total-contributions uint u0)
(define-data-var total-expenditures uint u0)

;; Data maps
(define-map campaigns
  { campaign-id: uint }
  {
    candidate: principal,
    candidate-name: (string-utf8 100),
    office: (string-ascii 100),
    party: (string-ascii 50),
    election-cycle: (string-ascii 20),
    total-contributions: uint,
    total-expenditures: uint,
    contribution-count: uint,
    expenditure-count: uint,
    active: bool,
    registered-date: uint
  }
)

(define-map transactions
  { transaction-id: uint }
  {
    campaign-id: uint,
    transaction-type: (string-ascii 20),
    amount: uint,
    contributor: (optional principal),
    contributor-name: (optional (string-utf8 100)),
    vendor-name: (optional (string-utf8 100)),
    category: (string-ascii 50),
    description: (string-utf8 200),
    transaction-date: uint,
    verified: bool
  }
)

(define-map contribution-limits
  { limit-type: (string-ascii 50) }
  { max-amount: uint }
)

(define-map contributor-totals
  { campaign-id: uint, contributor: principal }
  { total-contributed: uint, contribution-count: uint }
)

(define-map expenditure-categories
  { campaign-id: uint, category: (string-ascii 50) }
  { total-spent: uint, transaction-count: uint }
)

(define-map compliance-violations
  { violation-id: uint }
  {
    campaign-id: uint,
    violation-type: (string-ascii 100),
    description: (string-utf8 300),
    amount: uint,
    reported-date: uint,
    resolved: bool
  }
)

;; Read-only functions
(define-read-only (get-campaign (campaign-id uint))
  (map-get? campaigns { campaign-id: campaign-id })
)

(define-read-only (get-transaction (transaction-id uint))
  (map-get? transactions { transaction-id: transaction-id })
)

(define-read-only (get-contribution-limit (limit-type (string-ascii 50)))
  (map-get? contribution-limits { limit-type: limit-type })
)

(define-read-only (get-contributor-total (campaign-id uint) (contributor principal))
  (map-get? contributor-totals { campaign-id: campaign-id, contributor: contributor })
)

(define-read-only (get-category-spending (campaign-id uint) (category (string-ascii 50)))
  (map-get? expenditure-categories { campaign-id: campaign-id, category: category })
)

(define-read-only (get-violation (violation-id uint))
  (map-get? compliance-violations { violation-id: violation-id })
)

(define-read-only (get-campaign-balance (campaign-id uint))
  (match (map-get? campaigns { campaign-id: campaign-id })
    campaign (ok (- (get total-contributions campaign) (get total-expenditures campaign)))
    err-not-found
  )
)

(define-read-only (get-total-campaigns)
  (ok (var-get total-campaigns))
)

(define-read-only (get-total-contributions)
  (ok (var-get total-contributions))
)

(define-read-only (get-total-expenditures)
  (ok (var-get total-expenditures))
)

;; Public functions
(define-public (register-campaign
    (candidate principal)
    (candidate-name (string-utf8 100))
    (office (string-ascii 100))
    (party (string-ascii 50))
    (election-cycle (string-ascii 20))
  )
  (let ((campaign-id (var-get next-campaign-id)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set campaigns
      { campaign-id: campaign-id }
      {
        candidate: candidate,
        candidate-name: candidate-name,
        office: office,
        party: party,
        election-cycle: election-cycle,
        total-contributions: u0,
        total-expenditures: u0,
        contribution-count: u0,
        expenditure-count: u0,
        active: true,
        registered-date: block-height
      })
    (var-set next-campaign-id (+ campaign-id u1))
    (var-set total-campaigns (+ (var-get total-campaigns) u1))
    (ok campaign-id))
)

(define-public (record-contribution
    (campaign-id uint)
    (amount uint)
    (contributor principal)
    (contributor-name (string-utf8 100))
    (category (string-ascii 50))
  )
  (let 
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (transaction-id (var-get next-transaction-id))
      (contributor-record (default-to 
        { total-contributed: u0, contribution-count: u0 }
        (map-get? contributor-totals { campaign-id: campaign-id, contributor: contributor })
      ))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get active campaign) err-campaign-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    
    (map-set transactions
      { transaction-id: transaction-id }
      {
        campaign-id: campaign-id,
        transaction-type: "contribution",
        amount: amount,
        contributor: (some contributor),
        contributor-name: (some contributor-name),
        vendor-name: none,
        category: category,
        description: u"Campaign contribution",
        transaction-date: block-height,
        verified: true
      })
    
    (map-set contributor-totals
      { campaign-id: campaign-id, contributor: contributor }
      {
        total-contributed: (+ (get total-contributed contributor-record) amount),
        contribution-count: (+ (get contribution-count contributor-record) u1)
      })
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { 
        total-contributions: (+ (get total-contributions campaign) amount),
        contribution-count: (+ (get contribution-count campaign) u1)
      }))
    
    (var-set next-transaction-id (+ transaction-id u1))
    (var-set total-contributions (+ (var-get total-contributions) amount))
    (ok transaction-id))
)

(define-public (record-expenditure
    (campaign-id uint)
    (amount uint)
    (vendor-name (string-utf8 100))
    (category (string-ascii 50))
    (description (string-utf8 200))
  )
  (let 
    (
      (campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found))
      (transaction-id (var-get next-transaction-id))
      (category-record (default-to
        { total-spent: u0, transaction-count: u0 }
        (map-get? expenditure-categories { campaign-id: campaign-id, category: category })
      ))
      (campaign-balance (- (get total-contributions campaign) (get total-expenditures campaign)))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (get active campaign) err-campaign-inactive)
    (asserts! (> amount u0) err-invalid-amount)
    (asserts! (>= campaign-balance amount) err-insufficient-funds)
    
    (map-set transactions
      { transaction-id: transaction-id }
      {
        campaign-id: campaign-id,
        transaction-type: "expenditure",
        amount: amount,
        contributor: none,
        contributor-name: none,
        vendor-name: (some vendor-name),
        category: category,
        description: description,
        transaction-date: block-height,
        verified: true
      })
    
    (map-set expenditure-categories
      { campaign-id: campaign-id, category: category }
      {
        total-spent: (+ (get total-spent category-record) amount),
        transaction-count: (+ (get transaction-count category-record) u1)
      })
    
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { 
        total-expenditures: (+ (get total-expenditures campaign) amount),
        expenditure-count: (+ (get expenditure-count campaign) u1)
      }))
    
    (var-set next-transaction-id (+ transaction-id u1))
    (var-set total-expenditures (+ (var-get total-expenditures) amount))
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

(define-public (report-violation
    (campaign-id uint)
    (violation-type (string-ascii 100))
    (description (string-utf8 300))
    (amount uint)
  )
  (let ((violation-id (var-get next-violation-id)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set compliance-violations
      { violation-id: violation-id }
      {
        campaign-id: campaign-id,
        violation-type: violation-type,
        description: description,
        amount: amount,
        reported-date: block-height,
        resolved: false
      })
    (var-set next-violation-id (+ violation-id u1))
    (ok violation-id))
)

(define-public (resolve-violation (violation-id uint))
  (let ((violation (unwrap! (map-get? compliance-violations { violation-id: violation-id }) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set compliance-violations
      { violation-id: violation-id }
      (merge violation { resolved: true }))
    (ok true))
)

(define-public (verify-transaction (transaction-id uint))
  (let ((transaction (unwrap! (map-get? transactions { transaction-id: transaction-id }) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set transactions
      { transaction-id: transaction-id }
      (merge transaction { verified: true }))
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

(define-public (reopen-campaign (campaign-id uint))
  (let ((campaign (unwrap! (map-get? campaigns { campaign-id: campaign-id }) err-not-found)))
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set campaigns
      { campaign-id: campaign-id }
      (merge campaign { active: true }))
    (ok true))
)
