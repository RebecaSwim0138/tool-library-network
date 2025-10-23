;; Lending System Contract
;; Automates tool lending process with member verification, lending period management, and late return handling

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u200))
(define-constant err-not-found (err u201))
(define-constant err-unauthorized (err u202))
(define-constant err-already-exists (err u203))
(define-constant err-invalid-status (err u204))
(define-constant err-insufficient-deposit (err u205))
(define-constant err-loan-active (err u206))
(define-constant err-invalid-member (err u207))
(define-constant err-late-return (err u208))
(define-constant err-invalid-condition (err u209))
(define-constant err-invalid-params (err u210))

;; Data Variables
(define-data-var loan-id-nonce uint u0)
(define-data-var member-id-nonce uint u0)
(define-data-var total-loans uint u0)
(define-data-var total-active-loans uint u0)
(define-data-var total-members uint u0)

;; Loan status
(define-constant loan-status-active u1)
(define-constant loan-status-completed u2)
(define-constant loan-status-overdue u3)
(define-constant loan-status-maintenance-required u4)

;; Member status
(define-constant member-status-active u1)
(define-constant member-status-suspended u2)
(define-constant member-status-pending u3)

;; Tool condition ratings
(define-constant condition-excellent u5)
(define-constant condition-good u4)
(define-constant condition-fair u3)
(define-constant condition-poor u2)
(define-constant condition-broken u1)

;; Data Maps
(define-map members
  { member-id: uint }
  {
    address: principal,
    name: (string-ascii 100),
    join-date: uint,
    status: uint,
    total-loans: uint,
    active-loans: uint,
    late-returns: uint,
    reputation-score: uint
  }
)

(define-map member-lookup
  { address: principal }
  { member-id: uint }
)

(define-map loans
  { loan-id: uint }
  {
    tool-id: uint,
    member-id: uint,
    checkout-date: uint,
    due-date: uint,
    return-date: uint,
    status: uint,
    deposit-amount: uint,
    deposit-returned: bool,
    checkout-condition: uint,
    return-condition: uint,
    late-fee: uint
  }
)

(define-map security-deposits
  { loan-id: uint }
  {
    amount: uint,
    held-by: principal,
    refunded: bool,
    refund-amount: uint,
    deduction-reason: (string-ascii 200)
  }
)

(define-map maintenance-requests
  { loan-id: uint, request-id: uint }
  {
    tool-id: uint,
    reported-by: uint,
    report-date: uint,
    issue-description: (string-ascii 300),
    priority: uint,
    resolved: bool
  }
)

(define-map member-loan-history
  { member-id: uint, tool-id: uint }
  {
    total-loans: uint,
    last-loan-date: uint,
    average-condition-return: uint
  }
)

;; Read-only functions
(define-read-only (get-member (member-id uint))
  (map-get? members { member-id: member-id })
)

(define-read-only (get-member-by-address (address principal))
  (match (map-get? member-lookup { address: address })
    lookup (map-get? members { member-id: (get member-id lookup) })
    none
  )
)

(define-read-only (get-loan (loan-id uint))
  (map-get? loans { loan-id: loan-id })
)

(define-read-only (get-deposit (loan-id uint))
  (map-get? security-deposits { loan-id: loan-id })
)

(define-read-only (get-total-loans)
  (ok (var-get total-loans))
)

(define-read-only (get-total-active-loans)
  (ok (var-get total-active-loans))
)

(define-read-only (get-total-members)
  (ok (var-get total-members))
)

(define-read-only (is-member-active (member-id uint))
  (match (map-get? members { member-id: member-id })
    member (ok (is-eq (get status member) member-status-active))
    (err err-not-found)
  )
)

(define-read-only (get-member-loan-history (member-id uint) (tool-id uint))
  (map-get? member-loan-history { member-id: member-id, tool-id: tool-id })
)

;; Public functions
(define-public (register-member
  (name (string-ascii 100))
  )
  (let
    (
      (new-member-id (+ (var-get member-id-nonce) u1))
      (existing-member (map-get? member-lookup { address: tx-sender }))
    )
    (asserts! (is-none existing-member) err-already-exists)
    (asserts! (> (len name) u0) err-invalid-params)
    
    (map-set members
      { member-id: new-member-id }
      {
        address: tx-sender,
        name: name,
        join-date: stacks-block-height,
        status: member-status-active,
        total-loans: u0,
        active-loans: u0,
        late-returns: u0,
        reputation-score: u100
      }
    )
    
    (map-set member-lookup
      { address: tx-sender }
      { member-id: new-member-id }
    )
    
    (var-set member-id-nonce new-member-id)
    (var-set total-members (+ (var-get total-members) u1))
    (ok new-member-id)
  )
)

(define-public (checkout-tool
  (tool-id uint)
  (member-id uint)
  (due-date uint)
  (deposit-amount uint)
  (initial-condition uint)
  )
  (let
    (
      (new-loan-id (+ (var-get loan-id-nonce) u1))
      (member (unwrap! (map-get? members { member-id: member-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get status member) member-status-active) err-invalid-member)
    (asserts! (> due-date current-block) err-invalid-params)
    (asserts! (>= initial-condition condition-broken) err-invalid-condition)
    (asserts! (<= initial-condition condition-excellent) err-invalid-condition)
    
    (map-set loans
      { loan-id: new-loan-id }
      {
        tool-id: tool-id,
        member-id: member-id,
        checkout-date: current-block,
        due-date: due-date,
        return-date: u0,
        status: loan-status-active,
        deposit-amount: deposit-amount,
        deposit-returned: false,
        checkout-condition: initial-condition,
        return-condition: u0,
        late-fee: u0
      }
    )
    
    (map-set security-deposits
      { loan-id: new-loan-id }
      {
        amount: deposit-amount,
        held-by: contract-owner,
        refunded: false,
        refund-amount: u0,
        deduction-reason: ""
      }
    )
    
    (map-set members
      { member-id: member-id }
      (merge member {
        total-loans: (+ (get total-loans member) u1),
        active-loans: (+ (get active-loans member) u1)
      })
    )
    
    (var-set loan-id-nonce new-loan-id)
    (var-set total-loans (+ (var-get total-loans) u1))
    (var-set total-active-loans (+ (var-get total-active-loans) u1))
    
    (ok new-loan-id)
  )
)

(define-public (return-tool
  (loan-id uint)
  (return-condition uint)
  )
  (let
    (
      (loan (unwrap! (map-get? loans { loan-id: loan-id }) err-not-found))
      (member (unwrap! (map-get? members { member-id: (get member-id loan) }) err-not-found))
      (deposit (unwrap! (map-get? security-deposits { loan-id: loan-id }) err-not-found))
      (current-block stacks-block-height)
      (is-late (> current-block (get due-date loan)))
      (condition-degradation (if (>= (get checkout-condition loan) return-condition)
                              (- (get checkout-condition loan) return-condition)
                              u0))
      (late-fee (if is-late u50 u0))
      (damage-fee (* condition-degradation u25))
      (total-deduction (+ late-fee damage-fee))
      (refund-amount (if (>= (get amount deposit) total-deduction)
                        (- (get amount deposit) total-deduction)
                        u0))
    )
    (asserts! (is-eq (get status loan) loan-status-active) err-invalid-status)
    (asserts! (>= return-condition condition-broken) err-invalid-condition)
    (asserts! (<= return-condition condition-excellent) err-invalid-condition)
    
    (map-set loans
      { loan-id: loan-id }
      (merge loan {
        return-date: current-block,
        status: (if (< return-condition condition-fair)
                   loan-status-maintenance-required
                   (if is-late loan-status-overdue loan-status-completed)),
        return-condition: return-condition,
        deposit-returned: true,
        late-fee: late-fee
      })
    )
    
    (map-set security-deposits
      { loan-id: loan-id }
      (merge deposit {
        refunded: true,
        refund-amount: refund-amount,
        deduction-reason: (if is-late "Late return fee" 
                           (if (> damage-fee u0) "Condition damage fee" ""))
      })
    )
    
    (map-set members
      { member-id: (get member-id loan) }
      (merge member {
        active-loans: (- (get active-loans member) u1),
        late-returns: (if is-late (+ (get late-returns member) u1) (get late-returns member)),
        reputation-score: (if is-late 
                            (if (> (get reputation-score member) u10) 
                              (- (get reputation-score member) u10) u0)
                            (get reputation-score member))
      })
    )
    
    (match (map-get? member-loan-history { member-id: (get member-id loan), tool-id: (get tool-id loan) })
      history (map-set member-loan-history
                { member-id: (get member-id loan), tool-id: (get tool-id loan) }
                {
                  total-loans: (+ (get total-loans history) u1),
                  last-loan-date: current-block,
                  average-condition-return: return-condition
                })
      (map-set member-loan-history
        { member-id: (get member-id loan), tool-id: (get tool-id loan) }
        {
          total-loans: u1,
          last-loan-date: current-block,
          average-condition-return: return-condition
        })
    )
    
    (var-set total-active-loans (- (var-get total-active-loans) u1))
    (ok refund-amount)
  )
)

(define-public (report-maintenance-issue
  (loan-id uint)
  (request-id uint)
  (issue-description (string-ascii 300))
  (priority uint)
  )
  (let
    (
      (loan (unwrap! (map-get? loans { loan-id: loan-id }) err-not-found))
      (member (unwrap! (map-get? members { member-id: (get member-id loan) }) err-not-found))
    )
    (asserts! (is-eq (get address member) tx-sender) err-unauthorized)
    
    (map-set maintenance-requests
      { loan-id: loan-id, request-id: request-id }
      {
        tool-id: (get tool-id loan),
        reported-by: (get member-id loan),
        report-date: stacks-block-height,
        issue-description: issue-description,
        priority: priority,
        resolved: false
      }
    )
    
    (ok true)
  )
)

(define-public (update-member-status
  (member-id uint)
  (new-status uint)
  )
  (let
    (
      (member (unwrap! (map-get? members { member-id: member-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (<= new-status member-status-pending) err-invalid-status)
    
    (map-set members
      { member-id: member-id }
      (merge member { status: new-status })
    )
    (ok true)
  )
)

(define-public (extend-loan-period
  (loan-id uint)
  (new-due-date uint)
  )
  (let
    (
      (loan (unwrap! (map-get? loans { loan-id: loan-id }) err-not-found))
      (member (unwrap! (map-get? members { member-id: (get member-id loan) }) err-not-found))
    )
    (asserts! (is-eq (get address member) tx-sender) err-unauthorized)
    (asserts! (is-eq (get status loan) loan-status-active) err-invalid-status)
    (asserts! (> new-due-date (get due-date loan)) err-invalid-params)
    
    (map-set loans
      { loan-id: loan-id }
      (merge loan { due-date: new-due-date })
    )
    
    (ok true)
  )
)

(define-public (resolve-maintenance-request
  (loan-id uint)
  (request-id uint)
  )
  (let
    (
      (request (unwrap! (map-get? maintenance-requests { loan-id: loan-id, request-id: request-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    
    (map-set maintenance-requests
      { loan-id: loan-id, request-id: request-id }
      (merge request { resolved: true })
    )
    
    (ok true)
  )
)

;; title: lending-system
;; version:
;; summary:
;; description:

;; traits
;;

;; token definitions
;;

;; constants
;;

;; data vars
;;

;; data maps
;;

;; public functions
;;

;; read only functions
;;

;; private functions
;;

