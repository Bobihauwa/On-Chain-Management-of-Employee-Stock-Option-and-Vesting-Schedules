;; title: grant
;; version: 1.0.0
;; summary: Employee Stock Option Grant Management Contract
;; description: This contract manages individual employee stock option grants including
;;              creation, status management, vesting tracking, and exercise history.
;;              Grants are issued to employees with customizable terms and track the
;;              lifecycle from issuance through vesting to exercise or cancellation.

;; ============================================================================
;; CONSTANTS
;; ============================================================================

;; Error codes - 300 series for grant contract
(define-constant ERR_UNAUTHORIZED (err u300))
(define-constant ERR_GRANT_NOT_FOUND (err u301))
(define-constant ERR_GRANT_ALREADY_EXISTS (err u302))
(define-constant ERR_INVALID_EMPLOYEE (err u303))
(define-constant ERR_INVALID_OPTIONS (err u304))
(define-constant ERR_INVALID_CLIFF (err u305))
(define-constant ERR_INVALID_VESTING_MONTHS (err u306))
(define-constant ERR_GRANT_NOT_ACTIVE (err u307))
(define-constant ERR_GRANT_ALREADY_CANCELLED (err u308))
(define-constant ERR_INSUFFICIENT_VESTED (err u309))
(define-constant ERR_EXERCISE_EXCEEDS_AVAILABLE (err u310))
(define-constant ERR_INVALID_VESTING_TYPE (err u311))
(define-constant ERR_CLIFF_EXCEEDS_VESTING (err u312))

;; Contract owner (deployer)
(define-constant CONTRACT_OWNER tx-sender)

;; Grant status constants
(define-constant STATUS_ACTIVE "active")
(define-constant STATUS_VESTING "vesting")
(define-constant STATUS_FULLY_VESTED "fully-vested")
(define-constant STATUS_EXERCISED "exercised")
(define-constant STATUS_CANCELLED "cancelled")
(define-constant STATUS_EXPIRED "expired")

;; Vesting type constants
(define-constant VESTING_TYPE_CLIFF "cliff")
(define-constant VESTING_TYPE_GRADED "graded")
(define-constant VESTING_TYPE_IMMEDIATE "immediate")

;; Time constants (in blocks, assuming ~10 min per block)
;; ~4320 blocks per month (30 days * 24 hours * 6 blocks/hour)
(define-constant BLOCKS_PER_MONTH u4320)

;; ============================================================================
;; DATA VARIABLES
;; ============================================================================

;; Counter for grant IDs
(define-data-var grant-id-nonce uint u0)

;; ============================================================================
;; DATA MAPS
;; ============================================================================

;; Grant data structure - stores all grant details
(define-map grants
  uint ;; grant-id
  {
    employee: principal,
    program-id: uint,
    grant-date: uint,
    total-options: uint,
    exercise-price: uint,
    vesting-type: (string-ascii 20),
    vesting-start: uint,
    cliff-months: uint,
    total-vesting-months: uint,
    vested-options: uint,
    exercised-options: uint,
    status: (string-ascii 20),
    last-modified: uint,
    created-by: principal
  }
)

;; Employee to grant ID mapping (supports multiple grants per employee)
(define-map employee-grants
  { employee: principal, grant-index: uint }
  uint ;; grant-id
)

;; Tracks the number of grants per employee
(define-map employee-grant-count
  principal
  uint
)

;; Grant administrator authorization
(define-map grant-admins
  principal
  bool
)

;; ============================================================================
;; INITIALIZATION
;; ============================================================================

;; Set contract owner as initial admin
(map-set grant-admins CONTRACT_OWNER true)

;; ============================================================================
;; PRIVATE FUNCTIONS
;; ============================================================================

;; @desc Validates vesting parameters are within acceptable ranges
;; @param cliff-months; number of months for cliff period
;; @param total-months; total vesting period in months
;; @returns bool - true if valid
(define-private (validate-vesting-params (cliff-months uint) (total-months uint))
  (and
    (<= cliff-months total-months)
    (<= total-months u120) ;; Max 10 years vesting
  )
)

;; @desc Calculates blocks from months
;; @param months; number of months
;; @returns uint - blocks
(define-private (months-to-blocks (months uint))
  (* months BLOCKS_PER_MONTH)
)

;; ============================================================================
;; PUBLIC FUNCTIONS
;; ============================================================================

;; @desc Creates a new stock option grant for an employee
;; @param employee; the principal receiving the grant
;; @param program-id; the ESO program ID this grant belongs to
;; @param total-options; total number of options in the grant
;; @param exercise-price; price per share for exercising options
;; @param vesting-type; type of vesting ("cliff", "graded", or "immediate")
;; @param cliff-months; number of months before any vesting (0 for immediate)
;; @param total-vesting-months; total months over which options vest
;; @returns (response uint uint) - ok grant-id on success, error code on failure
(define-public (create-grant
    (employee principal)
    (program-id uint)
    (total-options uint)
    (exercise-price uint)
    (vesting-type (string-ascii 20))
    (cliff-months uint)
    (total-vesting-months uint)
  )
  (let
    (
      (new-grant-id (+ (var-get grant-id-nonce) u1))
      (caller tx-sender)
      (employee-current-count (default-to u0 (map-get? employee-grant-count employee)))
      (initial-vested (if (is-eq vesting-type VESTING_TYPE_IMMEDIATE) total-options u0))
      (initial-status (if (is-eq vesting-type VESTING_TYPE_IMMEDIATE) STATUS_FULLY_VESTED STATUS_ACTIVE))
    )
    ;; Verify caller is an admin
    (asserts! (is-grant-admin caller) ERR_UNAUTHORIZED)
    
    ;; Validate employee principal (cannot be the caller/admin)
    (asserts! (not (is-eq employee caller)) ERR_INVALID_EMPLOYEE)
    
    ;; Validate total options
    (asserts! (> total-options u0) ERR_INVALID_OPTIONS)
    
    ;; Validate vesting type
    (asserts! 
      (or 
        (is-eq vesting-type VESTING_TYPE_CLIFF)
        (is-eq vesting-type VESTING_TYPE_GRADED)
        (is-eq vesting-type VESTING_TYPE_IMMEDIATE)
      )
      ERR_INVALID_VESTING_TYPE
    )
    
    ;; Validate vesting months (unless immediate vesting)
    (asserts! 
      (or 
        (is-eq vesting-type VESTING_TYPE_IMMEDIATE)
        (> total-vesting-months u0)
      )
      ERR_INVALID_VESTING_MONTHS
    )
    
    ;; Validate cliff doesn't exceed total vesting
    (asserts! (<= cliff-months total-vesting-months) ERR_CLIFF_EXCEEDS_VESTING)
    
    ;; Validate vesting parameters
    (asserts! (validate-vesting-params cliff-months total-vesting-months) ERR_INVALID_VESTING_MONTHS)
    
    ;; Create the grant record
    (map-set grants new-grant-id
      {
        employee: employee,
        program-id: program-id,
        grant-date: stacks-block-height,
        total-options: total-options,
        exercise-price: exercise-price,
        vesting-type: vesting-type,
        vesting-start: stacks-block-height,
        cliff-months: cliff-months,
        total-vesting-months: total-vesting-months,
        vested-options: initial-vested,
        exercised-options: u0,
        status: initial-status,
        last-modified: stacks-block-height,
        created-by: caller
      }
    )
    
    ;; Map employee to grant
    (map-set employee-grants 
      { employee: employee, grant-index: employee-current-count }
      new-grant-id
    )
    
    ;; Increment employee grant count
    (map-set employee-grant-count employee (+ employee-current-count u1))
    
    ;; Increment global grant ID counter
    (var-set grant-id-nonce new-grant-id)
    
    ;; Emit grant creation event
    (print {
      type: "grant-created",
      grant-id: new-grant-id,
      employee: employee,
      program-id: program-id,
      total-options: total-options,
      exercise-price: exercise-price,
      vesting-type: vesting-type,
      cliff-months: cliff-months,
      total-vesting-months: total-vesting-months,
      created-by: caller,
      block-height: stacks-block-height
    })
    
    (ok new-grant-id)
  )
)

;; @desc Updates the vested options for a grant based on time elapsed
;; @param grant-id; the ID of the grant to update
;; @returns (response uint uint) - ok newly-vested-options on success
(define-public (update-vesting (grant-id uint))
  (let
    (
      (grant (unwrap! (map-get? grants grant-id) ERR_GRANT_NOT_FOUND))
      (current-block stacks-block-height)
      (calculated-vested (calculate-vested-options grant-id))
      (current-vested (get vested-options grant))
      (new-vested (- calculated-vested current-vested))
    )
    ;; Only update if grant is active or vesting
    (asserts! 
      (or 
        (is-eq (get status grant) STATUS_ACTIVE)
        (is-eq (get status grant) STATUS_VESTING)
      )
      ERR_GRANT_NOT_ACTIVE
    )
    
    ;; Determine new status
    (let
      (
        (new-status 
          (if (>= calculated-vested (get total-options grant))
            STATUS_FULLY_VESTED
            (if (> calculated-vested u0)
              STATUS_VESTING
              (get status grant)
            )
          )
        )
      )
      ;; Update grant record
      (map-set grants grant-id
        (merge grant {
          vested-options: calculated-vested,
          status: new-status,
          last-modified: current-block
        })
      )
      
      ;; Emit vesting update event
      (print {
        type: "vesting-updated",
        grant-id: grant-id,
        previous-vested: current-vested,
        new-vested: calculated-vested,
        newly-vested-this-update: new-vested,
        status: new-status,
        block-height: current-block
      })
      
      (ok new-vested)
    )
  )
)

;; @desc Records the exercise of vested options
;; @param grant-id; the ID of the grant
;; @param amount; number of options to exercise
;; @returns (response bool uint) - ok true on success
(define-public (record-exercise (grant-id uint) (amount uint))
  (let
    (
      (grant (unwrap! (map-get? grants grant-id) ERR_GRANT_NOT_FOUND))
      (caller tx-sender)
      (calculated-vested (calculate-vested-options grant-id))
      (already-exercised (get exercised-options grant))
      (available-to-exercise (- calculated-vested already-exercised))
    )
    ;; Verify caller is the grant holder or an admin
    (asserts! 
      (or 
        (is-eq caller (get employee grant))
        (is-grant-admin caller)
      )
      ERR_UNAUTHORIZED
    )
    
    ;; Grant must not be cancelled
    (asserts! (not (is-eq (get status grant) STATUS_CANCELLED)) ERR_GRANT_ALREADY_CANCELLED)
    
    ;; Verify sufficient vested options available
    (asserts! (>= available-to-exercise amount) ERR_EXERCISE_EXCEEDS_AVAILABLE)
    
    ;; Update grant record
    (let
      (
        (new-exercised (+ already-exercised amount))
        (new-status 
          (if (is-eq new-exercised (get total-options grant))
            STATUS_EXERCISED
            (get status grant)
          )
        )
      )
      (map-set grants grant-id
        (merge grant {
          vested-options: calculated-vested,
          exercised-options: new-exercised,
          status: new-status,
          last-modified: stacks-block-height
        })
      )
      
      ;; Emit exercise event
      (print {
        type: "options-exercised",
        grant-id: grant-id,
        employee: (get employee grant),
        amount: amount,
        total-exercised: new-exercised,
        remaining-vested: (- calculated-vested new-exercised),
        exercise-price: (get exercise-price grant),
        total-cost: (* amount (get exercise-price grant)),
        status: new-status,
        block-height: stacks-block-height
      })
      
      (ok true)
    )
  )
)

;; @desc Cancels a grant (admin only)
;; @param grant-id; the ID of the grant to cancel
;; @returns (response bool uint) - ok true on success
(define-public (cancel-grant (grant-id uint))
  (let
    (
      (grant (unwrap! (map-get? grants grant-id) ERR_GRANT_NOT_FOUND))
      (caller tx-sender)
    )
    ;; Verify caller is an admin
    (asserts! (is-grant-admin caller) ERR_UNAUTHORIZED)
    
    ;; Grant must not already be cancelled
    (asserts! (not (is-eq (get status grant) STATUS_CANCELLED)) ERR_GRANT_ALREADY_CANCELLED)
    
    ;; Update grant status to cancelled
    (map-set grants grant-id
      (merge grant {
        status: STATUS_CANCELLED,
        last-modified: stacks-block-height
      })
    )
    
    ;; Emit cancellation event
    (print {
      type: "grant-cancelled",
      grant-id: grant-id,
      employee: (get employee grant),
      total-options: (get total-options grant),
      vested-at-cancellation: (get vested-options grant),
      exercised-at-cancellation: (get exercised-options grant),
      cancelled-by: caller,
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; @desc Adds a new grant administrator
;; @param new-admin; the principal to add as admin
;; @returns (response bool uint) - ok true on success
(define-public (add-grant-admin (new-admin principal))
  (begin
    ;; Only contract owner can add admins
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Add the admin
    (map-set grant-admins new-admin true)
    
    ;; Emit event
    (print {
      type: "grant-admin-added",
      admin: new-admin,
      added-by: tx-sender,
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; @desc Removes a grant administrator
;; @param admin; the principal to remove as admin
;; @returns (response bool uint) - ok true on success
(define-public (remove-grant-admin (admin principal))
  (begin
    ;; Only contract owner can remove admins
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Cannot remove contract owner
    (asserts! (not (is-eq admin CONTRACT_OWNER)) ERR_UNAUTHORIZED)
    
    ;; Remove the admin
    (map-delete grant-admins admin)
    
    ;; Emit event
    (print {
      type: "grant-admin-removed",
      admin: admin,
      removed-by: tx-sender,
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; ============================================================================
;; READ-ONLY FUNCTIONS
;; ============================================================================

;; @desc Retrieves grant details by ID
;; @param grant-id; the ID of the grant to query
;; @returns (optional grant-data) - grant details or none
(define-read-only (get-grant (grant-id uint))
  (map-get? grants grant-id)
)

;; @desc Gets the current grant ID counter (total grants created)
;; @returns uint - current grant count
(define-read-only (get-grant-count)
  (var-get grant-id-nonce)
)

;; @desc Checks if a principal is a grant administrator
;; @param admin; the principal to check
;; @returns bool - true if admin
(define-read-only (is-grant-admin (admin principal))
  (default-to false (map-get? grant-admins admin))
)

;; @desc Gets the number of grants for an employee
;; @param employee; the employee principal
;; @returns uint - number of grants
(define-read-only (get-employee-grant-count (employee principal))
  (default-to u0 (map-get? employee-grant-count employee))
)

;; @desc Gets a specific grant ID for an employee by index
;; @param employee; the employee principal
;; @param index; the grant index (0-based)
;; @returns (optional uint) - grant ID or none
(define-read-only (get-employee-grant-at-index (employee principal) (index uint))
  (map-get? employee-grants { employee: employee, grant-index: index })
)

;; @desc Calculates the number of vested options for a grant at current block
;; @param grant-id; the ID of the grant
;; @returns uint - number of vested options
(define-read-only (calculate-vested-options (grant-id uint))
  (match (map-get? grants grant-id)
    grant
    (let
      (
        (current-block stacks-block-height)
        (vesting-start (get vesting-start grant))
        (blocks-elapsed (- current-block vesting-start))
        (cliff-blocks (months-to-blocks (get cliff-months grant)))
        (total-vesting-blocks (months-to-blocks (get total-vesting-months grant)))
        (total-options (get total-options grant))
        (vesting-type (get vesting-type grant))
      )
      ;; Immediate vesting - all options vest immediately
      (if (is-eq vesting-type VESTING_TYPE_IMMEDIATE)
        total-options
        ;; Check if still in cliff period
        (if (< blocks-elapsed cliff-blocks)
          u0
          ;; Check if fully vested
          (if (>= blocks-elapsed total-vesting-blocks)
            total-options
            ;; Calculate pro-rata vested amount
            (if (is-eq vesting-type VESTING_TYPE_CLIFF)
              ;; Cliff vesting: all vest at cliff date
              total-options
              ;; Graded vesting: linear vesting over time
              (/ (* total-options blocks-elapsed) total-vesting-blocks)
            )
          )
        )
      )
    )
    u0 ;; Return 0 if grant not found
  )
)

;; @desc Gets the number of options available to exercise
;; @param grant-id; the ID of the grant
;; @returns uint - number of exercisable options
(define-read-only (get-exercisable-options (grant-id uint))
  (match (map-get? grants grant-id)
    grant
    (let
      (
        (vested (calculate-vested-options grant-id))
        (exercised (get exercised-options grant))
      )
      (if (> vested exercised)
        (- vested exercised)
        u0
      )
    )
    u0
  )
)

;; @desc Gets the unvested options for a grant
;; @param grant-id; the ID of the grant
;; @returns uint - number of unvested options
(define-read-only (get-unvested-options (grant-id uint))
  (match (map-get? grants grant-id)
    grant
    (let
      (
        (total (get total-options grant))
        (vested (calculate-vested-options grant-id))
      )
      (if (> total vested)
        (- total vested)
        u0
      )
    )
    u0
  )
)

;; @desc Calculates the total value of a grant based on exercise price
;; @param grant-id; the ID of the grant
;; @returns (optional uint) - total value or none
(define-read-only (get-grant-total-value (grant-id uint))
  (match (map-get? grants grant-id)
    grant
    (some (* (get total-options grant) (get exercise-price grant)))
    none
  )
)

;; @desc Gets the vesting schedule summary for a grant
;; @param grant-id; the ID of the grant
;; @returns (optional tuple) - vesting summary or none
(define-read-only (get-vesting-summary (grant-id uint))
  (match (map-get? grants grant-id)
    grant
    (some {
      grant-id: grant-id,
      total-options: (get total-options grant),
      vested-options: (calculate-vested-options grant-id),
      exercised-options: (get exercised-options grant),
      unvested-options: (get-unvested-options grant-id),
      exercisable-options: (get-exercisable-options grant-id),
      vesting-type: (get vesting-type grant),
      cliff-months: (get cliff-months grant),
      total-vesting-months: (get total-vesting-months grant),
      status: (get status grant)
    })
    none
  )
)

;; @desc Checks if a grant is currently vesting (past cliff, not fully vested)
;; @param grant-id; the ID of the grant
;; @returns bool - true if currently vesting
(define-read-only (is-grant-vesting (grant-id uint))
  (match (map-get? grants grant-id)
    grant
    (let
      (
        (vested (calculate-vested-options grant-id))
        (total (get total-options grant))
        (status (get status grant))
      )
      (and
        (> vested u0)
        (< vested total)
        (or 
          (is-eq status STATUS_ACTIVE)
          (is-eq status STATUS_VESTING)
        )
      )
    )
    false
  )
)

;; @desc Checks if a grant is fully vested
;; @param grant-id; the ID of the grant
;; @returns bool - true if fully vested
(define-read-only (is-grant-fully-vested (grant-id uint))
  (match (map-get? grants grant-id)
    grant
    (>= (calculate-vested-options grant-id) (get total-options grant))
    false
  )
)
