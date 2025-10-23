;; Tool Inventory Contract
;; Manages community tool inventory including availability tracking, reservation system, and maintenance scheduling

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-status (err u104))
(define-constant err-not-available (err u105))
(define-constant err-already-reserved (err u106))
(define-constant err-invalid-params (err u107))

;; Data Variables
(define-data-var tool-id-nonce uint u0)
(define-data-var reservation-id-nonce uint u0)
(define-data-var total-tools uint u0)
(define-data-var total-reservations uint u0)

;; Tool status types
(define-constant status-available u1)
(define-constant status-reserved u2)
(define-constant status-on-loan u3)
(define-constant status-maintenance u4)
(define-constant status-retired u5)

;; Data Maps
(define-map tools
  { tool-id: uint }
  {
    name: (string-ascii 100),
    category: (string-ascii 50),
    description: (string-ascii 500),
    status: uint,
    library-location: (string-ascii 100),
    acquisition-date: uint,
    total-loans: uint,
    condition-score: uint,
    deposit-required: uint,
    owner: principal
  }
)

(define-map reservations
  { reservation-id: uint }
  {
    tool-id: uint,
    member: principal,
    reservation-date: uint,
    start-date: uint,
    end-date: uint,
    status: (string-ascii 20),
    created-at: uint
  }
)

(define-map maintenance-records
  { tool-id: uint, maintenance-id: uint }
  {
    scheduled-date: uint,
    completed-date: uint,
    maintenance-type: (string-ascii 50),
    cost: uint,
    notes: (string-ascii 300),
    performed-by: principal
  }
)

(define-map tool-usage-stats
  { tool-id: uint }
  {
    total-requests: uint,
    total-completed-loans: uint,
    total-maintenance-costs: uint,
    last-loaned-date: uint,
    popularity-score: uint
  }
)

(define-map member-reservations
  { member: principal, tool-id: uint }
  { reservation-id: uint, active: bool }
)

;; Read-only functions
(define-read-only (get-tool (tool-id uint))
  (map-get? tools { tool-id: tool-id })
)

(define-read-only (get-reservation (reservation-id uint))
  (map-get? reservations { reservation-id: reservation-id })
)

(define-read-only (get-tool-stats (tool-id uint))
  (map-get? tool-usage-stats { tool-id: tool-id })
)

(define-read-only (get-total-tools)
  (ok (var-get total-tools))
)

(define-read-only (get-total-reservations)
  (ok (var-get total-reservations))
)

(define-read-only (is-tool-available (tool-id uint))
  (match (map-get? tools { tool-id: tool-id })
    tool (ok (is-eq (get status tool) status-available))
    (err err-not-found)
  )
)

(define-read-only (get-member-reservation (member principal) (tool-id uint))
  (map-get? member-reservations { member: member, tool-id: tool-id })
)

;; Public functions
(define-public (register-tool 
  (name (string-ascii 100))
  (category (string-ascii 50))
  (description (string-ascii 500))
  (library-location (string-ascii 100))
  (deposit-required uint)
  )
  (let
    (
      (new-tool-id (+ (var-get tool-id-nonce) u1))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (asserts! (> (len name) u0) err-invalid-params)
    
    (map-set tools
      { tool-id: new-tool-id }
      {
        name: name,
        category: category,
        description: description,
        status: status-available,
        library-location: library-location,
        acquisition-date: current-block,
        total-loans: u0,
        condition-score: u100,
        deposit-required: deposit-required,
        owner: tx-sender
      }
    )
    
    (map-set tool-usage-stats
      { tool-id: new-tool-id }
      {
        total-requests: u0,
        total-completed-loans: u0,
        total-maintenance-costs: u0,
        last-loaned-date: u0,
        popularity-score: u0
      }
    )
    
    (var-set tool-id-nonce new-tool-id)
    (var-set total-tools (+ (var-get total-tools) u1))
    (ok new-tool-id)
  )
)

(define-public (create-reservation
  (tool-id uint)
  (start-date uint)
  (end-date uint)
  )
  (let
    (
      (new-reservation-id (+ (var-get reservation-id-nonce) u1))
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
      (current-block stacks-block-height)
    )
    (asserts! (is-eq (get status tool) status-available) err-not-available)
    (asserts! (< start-date end-date) err-invalid-params)
    (asserts! (>= start-date current-block) err-invalid-params)
    
    (map-set reservations
      { reservation-id: new-reservation-id }
      {
        tool-id: tool-id,
        member: tx-sender,
        reservation-date: current-block,
        start-date: start-date,
        end-date: end-date,
        status: "active",
        created-at: current-block
      }
    )
    
    (map-set member-reservations
      { member: tx-sender, tool-id: tool-id }
      { reservation-id: new-reservation-id, active: true }
    )
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool { status: status-reserved })
    )
    
    (var-set reservation-id-nonce new-reservation-id)
    (var-set total-reservations (+ (var-get total-reservations) u1))
    
    (ok new-reservation-id)
  )
)

(define-public (update-tool-status
  (tool-id uint)
  (new-status uint)
  )
  (let
    (
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    (asserts! (<= new-status status-retired) err-invalid-status)
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool { status: new-status })
    )
    (ok true)
  )
)

(define-public (cancel-reservation
  (reservation-id uint)
  )
  (let
    (
      (reservation (unwrap! (map-get? reservations { reservation-id: reservation-id }) err-not-found))
      (tool-id (get tool-id reservation))
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get member reservation)) err-unauthorized)
    
    (map-set reservations
      { reservation-id: reservation-id }
      (merge reservation { status: "cancelled" })
    )
    
    (map-set member-reservations
      { member: tx-sender, tool-id: tool-id }
      { reservation-id: reservation-id, active: false }
    )
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool { status: status-available })
    )
    
    (ok true)
  )
)

(define-public (schedule-maintenance
  (tool-id uint)
  (maintenance-id uint)
  (scheduled-date uint)
  (maintenance-type (string-ascii 50))
  (estimated-cost uint)
  )
  (let
    (
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    
    (map-set maintenance-records
      { tool-id: tool-id, maintenance-id: maintenance-id }
      {
        scheduled-date: scheduled-date,
        completed-date: u0,
        maintenance-type: maintenance-type,
        cost: estimated-cost,
        notes: "",
        performed-by: tx-sender
      }
    )
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool { status: status-maintenance })
    )
    
    (ok true)
  )
)

(define-public (complete-maintenance
  (tool-id uint)
  (maintenance-id uint)
  (actual-cost uint)
  (notes (string-ascii 300))
  (new-condition-score uint)
  )
  (let
    (
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
      (maintenance (unwrap! (map-get? maintenance-records { tool-id: tool-id, maintenance-id: maintenance-id }) err-not-found))
      (stats (unwrap! (map-get? tool-usage-stats { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    
    (map-set maintenance-records
      { tool-id: tool-id, maintenance-id: maintenance-id }
      (merge maintenance {
        completed-date: stacks-block-height,
        cost: actual-cost,
        notes: notes
      })
    )
    
    (map-set tool-usage-stats
      { tool-id: tool-id }
      (merge stats {
        total-maintenance-costs: (+ (get total-maintenance-costs stats) actual-cost)
      })
    )
    
    (map-set tools
      { tool-id: tool-id }
      (merge tool {
        status: status-available,
        condition-score: new-condition-score
      })
    )
    
    (ok true)
  )
)

(define-public (increment-usage-stats
  (tool-id uint)
  )
  (let
    (
      (stats (unwrap! (map-get? tool-usage-stats { tool-id: tool-id }) err-not-found))
      (tool (unwrap! (map-get? tools { tool-id: tool-id }) err-not-found))
    )
    (asserts! (is-eq tx-sender (get owner tool)) err-unauthorized)
    
    (map-set tool-usage-stats
      { tool-id: tool-id }
      (merge stats {
        total-requests: (+ (get total-requests stats) u1),
        popularity-score: (+ (get popularity-score stats) u1)
      })
    )
    
    (ok true)
  )
)

;; title: tool-inventory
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

