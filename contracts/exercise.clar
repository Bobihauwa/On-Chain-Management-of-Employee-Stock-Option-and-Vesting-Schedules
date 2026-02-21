;; title: exercise
;; version: 1.0.0
;; summary: Option Exercise Orchestration Contract
;; description: This contract manages the end-to-end option exercise flow for the ESO
;;              vesting system. It orchestrates atomic exercise transactions that include
;;              STX payment collection from employees, equity token minting, grant state
;;              updates, and comprehensive exercise history tracking. Supports treasury
;;              management, exercise windows, and blackout periods for regulatory compliance.

;; ============================================================================
;; CONSTANTS
;; ============================================================================

;; Error codes - 500 series for exercise contract
(define-constant ERR_UNAUTHORIZED (err u500))
(define-constant ERR_INVALID_AMOUNT (err u501))
(define-constant ERR_GRANT_NOT_FOUND (err u502))
(define-constant ERR_INSUFFICIENT_STX (err u503))
(define-constant ERR_EXERCISE_FAILED (err u504))
(define-constant ERR_MINT_FAILED (err u505))
(define-constant ERR_TREASURY_NOT_SET (err u506))
(define-constant ERR_BLACKOUT_ACTIVE (err u507))
(define-constant ERR_EXERCISE_NOT_FOUND (err u508))
(define-constant ERR_ALREADY_SETTLED (err u509))
(define-constant ERR_GRANT_NOT_EXERCISABLE (err u510))
(define-constant ERR_INVALID_TREASURY (err u511))
(define-constant ERR_STX_TRANSFER_FAILED (err u512))
(define-constant ERR_EXERCISE_PAUSED (err u513))
(define-constant ERR_INVALID_GRANT (err u514))

;; Contract owner (deployer)
(define-constant CONTRACT_OWNER tx-sender)

;; Exercise status constants
(define-constant EXERCISE_STATUS_COMPLETED "completed")
(define-constant EXERCISE_STATUS_FAILED "failed")

;; ============================================================================
;; DATA VARIABLES
;; ============================================================================

;; Counter for exercise record IDs
(define-data-var exercise-id-nonce uint u0)

;; Treasury address for receiving STX exercise payments
(define-data-var treasury-address (optional principal) none)

;; Global exercise pause flag (emergency stop)
(define-data-var exercises-paused bool false)

;; Blackout period management
(define-data-var blackout-start uint u0)
(define-data-var blackout-end uint u0)

;; Cumulative tracking
(define-data-var total-stx-collected uint u0)
(define-data-var total-tokens-minted uint u0)
(define-data-var total-exercises-completed uint u0)

;; ============================================================================
;; DATA MAPS
;; ============================================================================

;; Exercise history records
(define-map exercise-records
  uint ;; exercise-id
  {
    employee: principal,
    grant-id: uint,
    options-exercised: uint,
    exercise-price: uint,
    total-cost: uint,
    tokens-minted: uint,
    treasury-recipient: principal,
    status: (string-ascii 20),
    exercise-block: uint
  }
)

;; Employee exercise history tracking
(define-map employee-exercises
  { employee: principal, exercise-index: uint }
  uint ;; exercise-id
)

;; Tracks number of exercises per employee
(define-map employee-exercise-count
  principal
  uint
)

;; Grant exercise history tracking
(define-map grant-exercises
  { grant-id: uint, exercise-index: uint }
  uint ;; exercise-id
)

;; Tracks number of exercises per grant
(define-map grant-exercise-count
  uint
  uint
)

;; Exercise administrator authorization
(define-map exercise-admins
  principal
  bool
)

;; ============================================================================
;; INITIALIZATION
;; ============================================================================

;; Set contract owner as initial admin
(map-set exercise-admins CONTRACT_OWNER true)

;; ============================================================================
;; PRIVATE FUNCTIONS
;; ============================================================================

;; @desc Checks if the current block is within a blackout period
;; @returns bool - true if blackout is active
(define-private (is-in-blackout)
  (let
    (
      (current-block stacks-block-height)
      (b-start (var-get blackout-start))
      (b-end (var-get blackout-end))
    )
    (and
      (> b-end u0)
      (>= current-block b-start)
      (<= current-block b-end)
    )
  )
)

;; @desc Records an exercise entry in the employee and grant history maps
;; @param employee; the employee principal
;; @param grant-id; the grant ID
;; @param exercise-id; the exercise record ID
(define-private (record-exercise-history (employee principal) (grant-id uint) (exercise-id uint))
  (let
    (
      (emp-count (default-to u0 (map-get? employee-exercise-count employee)))
      (grant-count (default-to u0 (map-get? grant-exercise-count grant-id)))
    )
    ;; Record in employee history
    (map-set employee-exercises
      { employee: employee, exercise-index: emp-count }
      exercise-id
    )
    (map-set employee-exercise-count employee (+ emp-count u1))

    ;; Record in grant history
    (map-set grant-exercises
      { grant-id: grant-id, exercise-index: grant-count }
      exercise-id
    )
    (map-set grant-exercise-count grant-id (+ grant-count u1))
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - CORE EXERCISE FLOW
;; ============================================================================

;; @desc Executes an atomic option exercise: validates eligibility, collects STX
;;        payment from employee, mints equity tokens, and records the exercise
;;        in the grant contract. All steps succeed or all revert.
;; @param grant-id; the grant ID to exercise options from
;; @param amount; number of options to exercise
;; @returns (response uint uint) - ok exercise-id on success, error on failure
(define-public (exercise-options (grant-id uint) (amount uint))
  (let
    (
      (caller tx-sender)
      (new-exercise-id (+ (var-get exercise-id-nonce) u1))
      (treasury (unwrap! (var-get treasury-address) ERR_TREASURY_NOT_SET))
    )
    ;; ---- Pre-flight checks ----

    ;; Ensure exercises are not paused
    (asserts! (not (var-get exercises-paused)) ERR_EXERCISE_PAUSED)

    ;; Ensure not in blackout period
    (asserts! (not (is-in-blackout)) ERR_BLACKOUT_ACTIVE)

    ;; Validate amount
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)

    ;; ---- Retrieve grant data ----
    (let
      (
        (grant-data (unwrap! (contract-call? .grant get-grant grant-id) ERR_GRANT_NOT_FOUND))
        (employee (get employee grant-data))
        (exercise-price (get exercise-price grant-data))
        (total-cost (* amount exercise-price))
        (exercisable (contract-call? .grant get-exercisable-options grant-id))
      )
      ;; Verify caller is the grant holder
      (asserts! (is-eq caller employee) ERR_UNAUTHORIZED)

      ;; Verify sufficient exercisable options
      (asserts! (>= exercisable amount) ERR_GRANT_NOT_EXERCISABLE)

      ;; Verify employee has sufficient STX balance
      (asserts! (>= (stx-get-balance caller) total-cost) ERR_INSUFFICIENT_STX)

      ;; ---- Execute atomic exercise ----

      ;; Step 1: Transfer STX from employee to treasury
      (unwrap! (stx-transfer? total-cost caller treasury) ERR_STX_TRANSFER_FAILED)

      ;; Step 2: Record exercise in grant contract
      (unwrap! (contract-call? .grant record-exercise grant-id amount) ERR_EXERCISE_FAILED)

      ;; Step 3: Mint equity tokens to employee
      (unwrap! (contract-call? .token mint amount caller) ERR_MINT_FAILED)

      ;; ---- Record exercise history ----

      ;; Create exercise record
      (map-set exercise-records new-exercise-id
        {
          employee: employee,
          grant-id: grant-id,
          options-exercised: amount,
          exercise-price: exercise-price,
          total-cost: total-cost,
          tokens-minted: amount,
          treasury-recipient: treasury,
          status: EXERCISE_STATUS_COMPLETED,
          exercise-block: stacks-block-height
        }
      )

      ;; Update history indices
      (record-exercise-history employee grant-id new-exercise-id)

      ;; Update cumulative trackers
      (var-set exercise-id-nonce new-exercise-id)
      (var-set total-stx-collected (+ (var-get total-stx-collected) total-cost))
      (var-set total-tokens-minted (+ (var-get total-tokens-minted) amount))
      (var-set total-exercises-completed (+ (var-get total-exercises-completed) u1))

      ;; Emit comprehensive exercise event
      (print {
        type: "options-exercised",
        exercise-id: new-exercise-id,
        employee: employee,
        grant-id: grant-id,
        options-exercised: amount,
        exercise-price: exercise-price,
        total-cost: total-cost,
        tokens-minted: amount,
        treasury: treasury,
        block-height: stacks-block-height
      })

      (ok new-exercise-id)
    )
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - TREASURY MANAGEMENT
;; ============================================================================

;; @desc Sets the treasury address that receives STX exercise payments
;; @param new-treasury; the principal to receive exercise payments
;; @returns (response bool uint) - ok true on success
(define-public (set-treasury (new-treasury principal))
  (begin
    ;; Only contract owner or admin can set treasury
    (asserts! (is-exercise-admin tx-sender) ERR_UNAUTHORIZED)

    ;; Treasury cannot be the zero-address equivalent (self-check)
    (asserts! (not (is-eq new-treasury tx-sender)) ERR_INVALID_TREASURY)

    (var-set treasury-address (some new-treasury))

    (print {
      type: "treasury-set",
      new-treasury: new-treasury,
      set-by: tx-sender,
      block-height: stacks-block-height
    })

    (ok true)
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - BLACKOUT PERIOD MANAGEMENT
;; ============================================================================

;; @desc Sets a blackout period during which exercises are blocked (e.g., SEC quiet periods)
;; @param start-block; block height when blackout begins
;; @param end-block; block height when blackout ends
;; @returns (response bool uint) - ok true on success
(define-public (set-blackout-period (start-block uint) (end-block uint))
  (begin
    ;; Only admin can set blackout periods
    (asserts! (is-exercise-admin tx-sender) ERR_UNAUTHORIZED)

    ;; Validate end is after start
    (asserts! (> end-block start-block) ERR_INVALID_AMOUNT)

    (var-set blackout-start start-block)
    (var-set blackout-end end-block)

    (print {
      type: "blackout-period-set",
      start-block: start-block,
      end-block: end-block,
      set-by: tx-sender,
      block-height: stacks-block-height
    })

    (ok true)
  )
)

;; @desc Clears any active blackout period
;; @returns (response bool uint) - ok true on success
(define-public (clear-blackout-period)
  (begin
    (asserts! (is-exercise-admin tx-sender) ERR_UNAUTHORIZED)

    (var-set blackout-start u0)
    (var-set blackout-end u0)

    (print {
      type: "blackout-cleared",
      cleared-by: tx-sender,
      block-height: stacks-block-height
    })

    (ok true)
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - EMERGENCY CONTROLS
;; ============================================================================

;; @desc Pauses all exercise operations (emergency stop)
;; @returns (response bool uint) - ok true on success
(define-public (pause-exercises)
  (begin
    (asserts! (is-exercise-admin tx-sender) ERR_UNAUTHORIZED)

    (var-set exercises-paused true)

    (print {
      type: "exercises-paused",
      paused-by: tx-sender,
      block-height: stacks-block-height
    })

    (ok true)
  )
)

;; @desc Resumes exercise operations after a pause
;; @returns (response bool uint) - ok true on success
(define-public (resume-exercises)
  (begin
    (asserts! (is-exercise-admin tx-sender) ERR_UNAUTHORIZED)

    (var-set exercises-paused false)

    (print {
      type: "exercises-resumed",
      resumed-by: tx-sender,
      block-height: stacks-block-height
    })

    (ok true)
  )
)

;; ============================================================================
;; PUBLIC FUNCTIONS - ADMIN MANAGEMENT
;; ============================================================================

;; @desc Adds an exercise administrator
;; @param new-admin; the principal to add as admin
;; @returns (response bool uint) - ok true on success
(define-public (add-exercise-admin (new-admin principal))
  (begin
    ;; Only contract owner can add admins
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)

    (map-set exercise-admins new-admin true)

    (print {
      type: "exercise-admin-added",
      admin: new-admin,
      added-by: tx-sender,
      block-height: stacks-block-height
    })

    (ok true)
  )
)

;; @desc Removes an exercise administrator
;; @param admin; the principal to remove as admin
;; @returns (response bool uint) - ok true on success
(define-public (remove-exercise-admin (admin principal))
  (begin
    ;; Only contract owner can remove admins
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)

    ;; Cannot remove contract owner
    (asserts! (not (is-eq admin CONTRACT_OWNER)) ERR_UNAUTHORIZED)

    (map-delete exercise-admins admin)

    (print {
      type: "exercise-admin-removed",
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

;; @desc Gets an exercise record by ID
;; @param exercise-id; the exercise record ID
;; @returns (optional exercise-record) - exercise details or none
(define-read-only (get-exercise-record (exercise-id uint))
  (map-get? exercise-records exercise-id)
)

;; @desc Gets the total number of exercises completed
;; @returns uint - total exercise count
(define-read-only (get-exercise-count)
  (var-get exercise-id-nonce)
)

;; @desc Gets the number of exercises for a specific employee
;; @param employee; the employee principal
;; @returns uint - number of exercises
(define-read-only (get-employee-exercise-count (employee principal))
  (default-to u0 (map-get? employee-exercise-count employee))
)

;; @desc Gets a specific exercise ID for an employee by index
;; @param employee; the employee principal
;; @param index; the exercise index (0-based)
;; @returns (optional uint) - exercise ID or none
(define-read-only (get-employee-exercise-at-index (employee principal) (index uint))
  (map-get? employee-exercises { employee: employee, exercise-index: index })
)

;; @desc Gets the number of exercises for a specific grant
;; @param grant-id; the grant ID
;; @returns uint - number of exercises
(define-read-only (get-grant-exercise-count (grant-id uint))
  (default-to u0 (map-get? grant-exercise-count grant-id))
)

;; @desc Gets a specific exercise ID for a grant by index
;; @param grant-id; the grant ID
;; @param index; the exercise index (0-based)
;; @returns (optional uint) - exercise ID or none
(define-read-only (get-grant-exercise-at-index (grant-id uint) (index uint))
  (map-get? grant-exercises { grant-id: grant-id, exercise-index: index })
)

;; @desc Checks if a principal is an exercise administrator
;; @param admin; the principal to check
;; @returns bool - true if admin
(define-read-only (is-exercise-admin (admin principal))
  (default-to false (map-get? exercise-admins admin))
)

;; @desc Gets the current treasury address
;; @returns (optional principal) - treasury address or none
(define-read-only (get-treasury)
  (var-get treasury-address)
)

;; @desc Checks if exercises are currently paused
;; @returns bool - true if paused
(define-read-only (are-exercises-paused)
  (var-get exercises-paused)
)

;; @desc Gets the current blackout period
;; @returns tuple - blackout start and end blocks
(define-read-only (get-blackout-period)
  {
    start: (var-get blackout-start),
    end: (var-get blackout-end),
    is-active: (is-in-blackout)
  }
)

;; @desc Checks if exercises are currently allowed (not paused, not in blackout)
;; @returns bool - true if exercises are allowed
(define-read-only (are-exercises-allowed)
  (and
    (not (var-get exercises-paused))
    (not (is-in-blackout))
  )
)

;; @desc Gets cumulative exercise statistics
;; @returns tuple - total STX collected, tokens minted, exercises completed
(define-read-only (get-exercise-statistics)
  {
    total-stx-collected: (var-get total-stx-collected),
    total-tokens-minted: (var-get total-tokens-minted),
    total-exercises-completed: (var-get total-exercises-completed)
  }
)

;; @desc Calculates the STX cost to exercise a given amount from a grant
;; @param grant-id; the grant ID
;; @param amount; number of options to exercise
;; @returns (optional uint) - total STX cost or none if grant not found
(define-read-only (calculate-exercise-cost (grant-id uint) (amount uint))
  (match (contract-call? .grant get-grant grant-id)
    grant-data (some (* amount (get exercise-price grant-data)))
    none
  )
)

;; @desc Gets a comprehensive exercise summary for an employee
;; @param employee; the employee principal
;; @returns tuple - exercise summary
(define-read-only (get-employee-exercise-summary (employee principal))
  {
    total-exercises: (get-employee-exercise-count employee),
    exercises-allowed: (are-exercises-allowed)
  }
)
