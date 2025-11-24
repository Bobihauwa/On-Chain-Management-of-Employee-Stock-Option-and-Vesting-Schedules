;; title: eso-program
;; version: 1.0.0
;; summary: Employee Stock Option Program Management Contract
;; description: This contract manages the creation and configuration of employee stock option
;;              programs. It tracks program parameters, enforces program-level rules, and
;;              provides administrative functions for program management.

;; traits
;;

;; token definitions
;;

;; constants
;;

;; Error codes
(define-constant ERR_UNAUTHORIZED (err u200))
(define-constant ERR_PROGRAM_NOT_FOUND (err u201))
(define-constant ERR_PROGRAM_ALREADY_EXISTS (err u202))
(define-constant ERR_INVALID_PARAMETERS (err u203))
(define-constant ERR_INSUFFICIENT_SHARES (err u204))
(define-constant ERR_PROGRAM_INACTIVE (err u205))
(define-constant ERR_PROGRAM_ALREADY_ACTIVE (err u206))
(define-constant ERR_INVALID_NAME (err u207))
(define-constant ERR_INVALID_SHARES (err u208))
(define-constant ERR_INVALID_PRICE (err u209))

;; Contract owner
(define-constant CONTRACT_OWNER tx-sender)

;; Program status constants
(define-constant STATUS_ACTIVE "active")
(define-constant STATUS_INACTIVE "inactive")
(define-constant STATUS_CLOSED "closed")

;; data vars
;;

;; Counter for program IDs
(define-data-var program-id-nonce uint u0)

;; data maps
;;

;; Program data structure
(define-map programs
  uint ;; program-id
  {
    name: (string-ascii 100),
    admin: principal,
    total-shares: uint,
    allocated-shares: uint,
    available-shares: uint,
    exercise-price: uint,
    creation-date: uint,
    status: (string-ascii 10),
    last-modified: uint
  }
)

;; Admin authorization map (supports multiple admins per program)
(define-map program-admins
  { program-id: uint, admin: principal }
  bool
)

;; public functions
;;

;; @desc Creates a new ESO program with specified parameters
;; @param name; program name (max 100 characters)
;; @param total-shares; total number of shares available in the program
;; @param exercise-price; price per share for option exercise
;; @returns (response uint uint) - ok program-id on success, error code on failure
(define-public (create-program (name (string-ascii 100)) (total-shares uint) (exercise-price uint))
  (let
    (
      (new-program-id (+ (var-get program-id-nonce) u1))
      (caller tx-sender)
    )
    ;; Validate inputs
    (asserts! (> (len name) u0) ERR_INVALID_NAME)
    (asserts! (> total-shares u0) ERR_INVALID_SHARES)
    (asserts! (> exercise-price u0) ERR_INVALID_PRICE)
    
    ;; Create program record
    (map-set programs new-program-id
      {
        name: name,
        admin: caller,
        total-shares: total-shares,
        allocated-shares: u0,
        available-shares: total-shares,
        exercise-price: exercise-price,
        creation-date: stacks-block-height,
        status: STATUS_ACTIVE,
        last-modified: stacks-block-height
      }
    )
    
    ;; Set caller as program admin
    (map-set program-admins { program-id: new-program-id, admin: caller } true)
    
    ;; Increment program ID counter
    (var-set program-id-nonce new-program-id)
    
    ;; Print creation event
    (print {
      type: "program-created",
      program-id: new-program-id,
      name: name,
      admin: caller,
      total-shares: total-shares,
      exercise-price: exercise-price,
      block-height: stacks-block-height
    })
    
    (ok new-program-id)
  )
)

;; @desc Updates program parameters (admin only)
;; @param program-id; ID of the program to update
;; @param new-name; new program name (optional)
;; @param new-total-shares; new total shares (must be >= allocated shares)
;; @param new-exercise-price; new exercise price
;; @returns (response bool uint) - ok true on success
(define-public (update-program (program-id uint) (new-name (optional (string-ascii 100))) (new-total-shares (optional uint)) (new-exercise-price (optional uint)))
  (let
    (
      (program (unwrap! (map-get? programs program-id) ERR_PROGRAM_NOT_FOUND))
      (caller tx-sender)
    )
    ;; Verify admin authorization
    (asserts! (is-program-admin program-id caller) ERR_UNAUTHORIZED)
    
    ;; Verify program is active
    (asserts! (is-eq (get status program) STATUS_ACTIVE) ERR_PROGRAM_INACTIVE)
    
    ;; Validate new total shares if provided
    (match new-total-shares
      shares (asserts! (>= shares (get allocated-shares program)) ERR_INSUFFICIENT_SHARES)
      true
    )
    
    ;; Update program with new values
    (map-set programs program-id
      (merge program {
        name: (default-to (get name program) new-name),
        total-shares: (default-to (get total-shares program) new-total-shares),
        available-shares: (- 
          (default-to (get total-shares program) new-total-shares)
          (get allocated-shares program)
        ),
        exercise-price: (default-to (get exercise-price program) new-exercise-price),
        last-modified: stacks-block-height
      })
    )
    
    ;; Print update event
    (print {
      type: "program-updated",
      program-id: program-id,
      updated-by: caller,
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; @desc Allocates shares from the program (called by grant contract)
;; @param program-id; ID of the program
;; @param amount; number of shares to allocate
;; @returns (response bool uint) - ok true on success
(define-public (allocate-shares (program-id uint) (amount uint))
  (let
    (
      (program (unwrap! (map-get? programs program-id) ERR_PROGRAM_NOT_FOUND))
    )
    ;; Verify sufficient available shares
    (asserts! (>= (get available-shares program) amount) ERR_INSUFFICIENT_SHARES)
    
    ;; Verify program is active
    (asserts! (is-eq (get status program) STATUS_ACTIVE) ERR_PROGRAM_INACTIVE)
    
    ;; Update program allocation
    (map-set programs program-id
      (merge program {
        allocated-shares: (+ (get allocated-shares program) amount),
        available-shares: (- (get available-shares program) amount),
        last-modified: stacks-block-height
      })
    )
    
    ;; Print allocation event
    (print {
      type: "shares-allocated",
      program-id: program-id,
      amount: amount,
      remaining: (- (get available-shares program) amount),
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; @desc Deallocates shares back to the program (e.g., when grant is cancelled)
;; @param program-id; ID of the program
;; @param amount; number of shares to deallocate
;; @returns (response bool uint) - ok true on success
(define-public (deallocate-shares (program-id uint) (amount uint))
  (let
    (
      (program (unwrap! (map-get? programs program-id) ERR_PROGRAM_NOT_FOUND))
    )
    ;; Verify sufficient allocated shares
    (asserts! (>= (get allocated-shares program) amount) ERR_INVALID_PARAMETERS)
    
    ;; Update program allocation
    (map-set programs program-id
      (merge program {
        allocated-shares: (- (get allocated-shares program) amount),
        available-shares: (+ (get available-shares program) amount),
        last-modified: stacks-block-height
      })
    )
    
    ;; Print deallocation event
    (print {
      type: "shares-deallocated",
      program-id: program-id,
      amount: amount,
      available: (+ (get available-shares program) amount),
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; @desc Adds an additional admin to the program
;; @param program-id; ID of the program
;; @param new-admin; principal to be added as admin
;; @returns (response bool uint) - ok true on success
(define-public (add-program-admin (program-id uint) (new-admin principal))
  (let
    (
      (program (unwrap! (map-get? programs program-id) ERR_PROGRAM_NOT_FOUND))
      (caller tx-sender)
    )
    ;; Verify caller is program admin
    (asserts! (is-program-admin program-id caller) ERR_UNAUTHORIZED)
    
    ;; Add new admin
    (map-set program-admins { program-id: program-id, admin: new-admin } true)
    
    ;; Print event
    (print {
      type: "admin-added",
      program-id: program-id,
      new-admin: new-admin,
      added-by: caller
    })
    
    (ok true)
  )
)

;; @desc Removes an admin from the program
;; @param program-id; ID of the program
;; @param admin-to-remove; principal to be removed as admin
;; @returns (response bool uint) - ok true on success
(define-public (remove-program-admin (program-id uint) (admin-to-remove principal))
  (let
    (
      (program (unwrap! (map-get? programs program-id) ERR_PROGRAM_NOT_FOUND))
      (caller tx-sender)
    )
    ;; Verify caller is program admin
    (asserts! (is-program-admin program-id caller) ERR_UNAUTHORIZED)
    
    ;; Cannot remove the original program admin
    (asserts! (not (is-eq admin-to-remove (get admin program))) ERR_UNAUTHORIZED)
    
    ;; Remove admin
    (map-delete program-admins { program-id: program-id, admin: admin-to-remove })
    
    ;; Print event
    (print {
      type: "admin-removed",
      program-id: program-id,
      removed-admin: admin-to-remove,
      removed-by: caller
    })
    
    (ok true)
  )
)

;; @desc Changes program status
;; @param program-id; ID of the program
;; @param new-status; new status ("active", "inactive", or "closed")
;; @returns (response bool uint) - ok true on success
(define-public (set-program-status (program-id uint) (new-status (string-ascii 10)))
  (let
    (
      (program (unwrap! (map-get? programs program-id) ERR_PROGRAM_NOT_FOUND))
      (caller tx-sender)
    )
    ;; Verify admin authorization
    (asserts! (is-program-admin program-id caller) ERR_UNAUTHORIZED)
    
    ;; Update status
    (map-set programs program-id
      (merge program {
        status: new-status,
        last-modified: stacks-block-height
      })
    )
    
    ;; Print status change event
    (print {
      type: "program-status-changed",
      program-id: program-id,
      old-status: (get status program),
      new-status: new-status,
      changed-by: caller
    })
    
    (ok true)
  )
)

;; read only functions
;;

;; @desc Retrieves program details
;; @param program-id; ID of the program to query
;; @returns (optional program-data) - program details or none
(define-read-only (get-program (program-id uint))
  (map-get? programs program-id)
)

;; @desc Gets the current program ID counter
;; @returns uint - current program ID nonce
(define-read-only (get-program-count)
  (var-get program-id-nonce)
)

;; @desc Checks if a principal is an admin for a program
;; @param program-id; ID of the program
;; @param admin; principal to check
;; @returns bool - true if admin, false otherwise
(define-read-only (is-program-admin (program-id uint) (admin principal))
  (default-to false (map-get? program-admins { program-id: program-id, admin: admin }))
)

;; @desc Gets available shares for a program
;; @param program-id; ID of the program
;; @returns (optional uint) - available shares or none
(define-read-only (get-available-shares (program-id uint))
  (match (map-get? programs program-id)
    program (some (get available-shares program))
    none
  )
)

;; @desc Gets allocated shares for a program
;; @param program-id; ID of the program
;; @returns (optional uint) - allocated shares or none
(define-read-only (get-allocated-shares (program-id uint))
  (match (map-get? programs program-id)
    program (some (get allocated-shares program))
    none
  )
)

;; @desc Checks if a program is active
;; @param program-id; ID of the program
;; @returns bool - true if active, false otherwise
(define-read-only (is-program-active (program-id uint))
  (match (map-get? programs program-id)
    program (is-eq (get status program) STATUS_ACTIVE)
    false
  )
)

;; @desc Gets exercise price for a program
;; @param program-id; ID of the program
;; @returns (optional uint) - exercise price or none
(define-read-only (get-exercise-price (program-id uint))
  (match (map-get? programs program-id)
    program (some (get exercise-price program))
    none
  )
)

;; private functions
;;

