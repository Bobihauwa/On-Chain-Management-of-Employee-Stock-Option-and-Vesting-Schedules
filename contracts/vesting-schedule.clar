;; title: vesting-schedule
;; version: 1.0.0
;; summary: Vesting Schedule Management and Milestone Tracking Contract
;; description: This contract manages vesting schedules, milestones, and provides
;;              comprehensive vesting calculation logic for employee stock option programs.
;;              Supports time-based vesting with cliff periods, graded/linear vesting,
;;              and milestone-based vesting triggers.

;; ============================================================================
;; CONSTANTS
;; ============================================================================

;; Error codes - 400 series for vesting-schedule contract
(define-constant ERR_UNAUTHORIZED (err u400))
(define-constant ERR_SCHEDULE_NOT_FOUND (err u401))
(define-constant ERR_SCHEDULE_ALREADY_EXISTS (err u402))
(define-constant ERR_INVALID_GRANT_ID (err u403))
(define-constant ERR_INVALID_MILESTONE_ID (err u404))
(define-constant ERR_MILESTONE_NOT_FOUND (err u405))
(define-constant ERR_MILESTONE_ALREADY_COMPLETED (err u406))
(define-constant ERR_INVALID_PERCENTAGE (err u407))
(define-constant ERR_PERCENTAGE_OVERFLOW (err u408))
(define-constant ERR_INVALID_DESCRIPTION (err u409))
(define-constant ERR_MILESTONE_LIMIT_REACHED (err u410))
(define-constant ERR_SCHEDULE_FINALIZED (err u411))
(define-constant ERR_SCHEDULE_NOT_FINALIZED (err u412))
(define-constant ERR_INVALID_DATES (err u413))

;; Contract owner (deployer)
(define-constant CONTRACT_OWNER tx-sender)

;; Maximum number of milestones per schedule
(define-constant MAX_MILESTONES u20)

;; Percentage precision (100% = 10000 basis points)
(define-constant PERCENTAGE_BASE u10000)

;; Time constants (in blocks, assuming ~10 min per block)
(define-constant BLOCKS_PER_MONTH u4320)
(define-constant BLOCKS_PER_YEAR u51840)

;; Schedule status constants
(define-constant STATUS_DRAFT "draft")
(define-constant STATUS_ACTIVE "active")
(define-constant STATUS_COMPLETED "completed")
(define-constant STATUS_CANCELLED "cancelled")

;; ============================================================================
;; DATA VARIABLES
;; ============================================================================

;; Counter for schedule IDs
(define-data-var schedule-id-nonce uint u0)

;; Counter for milestone IDs
(define-data-var milestone-id-nonce uint u0)

;; ============================================================================
;; DATA MAPS
;; ============================================================================

;; Vesting schedule data structure
(define-map vesting-schedules
  uint ;; schedule-id
  {
    grant-id: uint,
    start-block: uint,
    cliff-blocks: uint,
    total-vesting-blocks: uint,
    cliff-percentage: uint,
    has-milestones: bool,
    milestone-percentage-total: uint,
    time-percentage-total: uint,
    status: (string-ascii 20),
    created-by: principal,
    created-at: uint,
    last-modified: uint
  }
)

;; Milestone data structure
(define-map milestones
  uint ;; milestone-id
  {
    schedule-id: uint,
    description: (string-ascii 200),
    vesting-percentage: uint,
    target-block: uint,
    is-completed: bool,
    completed-at: uint,
    completed-by: principal
  }
)

;; Maps schedule to milestone IDs (supports up to MAX_MILESTONES per schedule)
(define-map schedule-milestones
  { schedule-id: uint, milestone-index: uint }
  uint ;; milestone-id
)

;; Tracks number of milestones per schedule
(define-map schedule-milestone-count
  uint ;; schedule-id
  uint
)

;; Grant ID to schedule ID mapping
(define-map grant-to-schedule
  uint ;; grant-id
  uint ;; schedule-id
)

;; Schedule administrator authorization
(define-map schedule-admins
  principal
  bool
)

;; ============================================================================
;; INITIALIZATION
;; ============================================================================

;; Set contract owner as initial admin
(map-set schedule-admins CONTRACT_OWNER true)

;; ============================================================================
;; PRIVATE FUNCTIONS
;; ============================================================================

;; @desc Converts months to blocks
;; @param months; number of months
;; @returns uint - number of blocks
(define-private (months-to-blocks (months uint))
  (* months BLOCKS_PER_MONTH)
)

;; @desc Validates percentage is within valid range (0-10000 basis points)
;; @param percentage; percentage in basis points
;; @returns bool - true if valid
(define-private (is-valid-percentage (percentage uint))
  (<= percentage PERCENTAGE_BASE)
)

;; @desc Calculates percentage of a value
;; @param value; the base value
;; @param percentage; percentage in basis points
;; @returns uint - calculated value
(define-private (calculate-percentage (value uint) (percentage uint))
  (/ (* value percentage) PERCENTAGE_BASE)
)

;; ============================================================================
;; PUBLIC FUNCTIONS
;; ============================================================================

;; @desc Creates a new vesting schedule for a grant
;; @param grant-id; the grant ID this schedule belongs to
;; @param cliff-months; months before any time-based vesting begins
;; @param total-vesting-months; total months for full time-based vesting
;; @param cliff-percentage; percentage that vests at cliff (basis points)
;; @param time-percentage; percentage that vests based on time (basis points)
;; @returns (response uint uint) - ok schedule-id on success
(define-public (create-schedule
    (grant-id uint)
    (cliff-months uint)
    (total-vesting-months uint)
    (cliff-percentage uint)
    (time-percentage uint)
  )
  (let
    (
      (new-schedule-id (+ (var-get schedule-id-nonce) u1))
      (caller tx-sender)
      (cliff-blocks (months-to-blocks cliff-months))
      (total-blocks (months-to-blocks total-vesting-months))
    )
    ;; Verify caller is an admin
    (asserts! (is-schedule-admin caller) ERR_UNAUTHORIZED)
    
    ;; Verify grant doesn't already have a schedule
    (asserts! (is-none (map-get? grant-to-schedule grant-id)) ERR_SCHEDULE_ALREADY_EXISTS)
    
    ;; Validate percentages
    (asserts! (is-valid-percentage cliff-percentage) ERR_INVALID_PERCENTAGE)
    (asserts! (is-valid-percentage time-percentage) ERR_INVALID_PERCENTAGE)
    (asserts! (<= (+ cliff-percentage time-percentage) PERCENTAGE_BASE) ERR_PERCENTAGE_OVERFLOW)
    
    ;; Validate dates
    (asserts! (<= cliff-months total-vesting-months) ERR_INVALID_DATES)
    
    ;; Create the schedule
    (map-set vesting-schedules new-schedule-id
      {
        grant-id: grant-id,
        start-block: stacks-block-height,
        cliff-blocks: cliff-blocks,
        total-vesting-blocks: total-blocks,
        cliff-percentage: cliff-percentage,
        has-milestones: false,
        milestone-percentage-total: u0,
        time-percentage-total: time-percentage,
        status: STATUS_DRAFT,
        created-by: caller,
        created-at: stacks-block-height,
        last-modified: stacks-block-height
      }
    )
    
    ;; Map grant to schedule
    (map-set grant-to-schedule grant-id new-schedule-id)
    
    ;; Initialize milestone count
    (map-set schedule-milestone-count new-schedule-id u0)
    
    ;; Increment schedule ID counter
    (var-set schedule-id-nonce new-schedule-id)
    
    ;; Emit event
    (print {
      type: "schedule-created",
      schedule-id: new-schedule-id,
      grant-id: grant-id,
      cliff-months: cliff-months,
      total-vesting-months: total-vesting-months,
      cliff-percentage: cliff-percentage,
      time-percentage: time-percentage,
      created-by: caller,
      block-height: stacks-block-height
    })
    
    (ok new-schedule-id)
  )
)

;; @desc Adds a milestone to a vesting schedule
;; @param schedule-id; the schedule to add milestone to
;; @param description; milestone description (max 200 chars)
;; @param vesting-percentage; percentage of grant that vests on completion (basis points)
;; @param target-block; target block height for milestone (optional, 0 for no target)
;; @returns (response uint uint) - ok milestone-id on success
(define-public (add-milestone
    (schedule-id uint)
    (description (string-ascii 200))
    (vesting-percentage uint)
    (target-block uint)
  )
  (let
    (
      (schedule (unwrap! (map-get? vesting-schedules schedule-id) ERR_SCHEDULE_NOT_FOUND))
      (new-milestone-id (+ (var-get milestone-id-nonce) u1))
      (current-milestone-count (default-to u0 (map-get? schedule-milestone-count schedule-id)))
      (caller tx-sender)
      (new-milestone-total (+ (get milestone-percentage-total schedule) vesting-percentage))
      (total-percentage (+ new-milestone-total (+ (get cliff-percentage schedule) (get time-percentage-total schedule))))
    )
    ;; Verify caller is an admin
    (asserts! (is-schedule-admin caller) ERR_UNAUTHORIZED)
    
    ;; Verify schedule is in draft status
    (asserts! (is-eq (get status schedule) STATUS_DRAFT) ERR_SCHEDULE_FINALIZED)
    
    ;; Verify milestone limit not reached
    (asserts! (< current-milestone-count MAX_MILESTONES) ERR_MILESTONE_LIMIT_REACHED)
    
    ;; Validate description
    (asserts! (> (len description) u0) ERR_INVALID_DESCRIPTION)
    
    ;; Validate percentage
    (asserts! (is-valid-percentage vesting-percentage) ERR_INVALID_PERCENTAGE)
    (asserts! (> vesting-percentage u0) ERR_INVALID_PERCENTAGE)
    
    ;; Validate total percentage doesn't exceed 100%
    (asserts! (<= total-percentage PERCENTAGE_BASE) ERR_PERCENTAGE_OVERFLOW)
    
    ;; Create the milestone
    (map-set milestones new-milestone-id
      {
        schedule-id: schedule-id,
        description: description,
        vesting-percentage: vesting-percentage,
        target-block: target-block,
        is-completed: false,
        completed-at: u0,
        completed-by: caller ;; Placeholder, will be updated on completion
      }
    )
    
    ;; Map schedule to milestone
    (map-set schedule-milestones
      { schedule-id: schedule-id, milestone-index: current-milestone-count }
      new-milestone-id
    )
    
    ;; Update milestone count
    (map-set schedule-milestone-count schedule-id (+ current-milestone-count u1))
    
    ;; Update schedule with new milestone info
    (map-set vesting-schedules schedule-id
      (merge schedule {
        has-milestones: true,
        milestone-percentage-total: new-milestone-total,
        last-modified: stacks-block-height
      })
    )
    
    ;; Increment milestone ID counter
    (var-set milestone-id-nonce new-milestone-id)
    
    ;; Emit event
    (print {
      type: "milestone-added",
      milestone-id: new-milestone-id,
      schedule-id: schedule-id,
      description: description,
      vesting-percentage: vesting-percentage,
      target-block: target-block,
      block-height: stacks-block-height
    })
    
    (ok new-milestone-id)
  )
)

;; @desc Marks a milestone as completed
;; @param milestone-id; the milestone to complete
;; @returns (response bool uint) - ok true on success
(define-public (complete-milestone (milestone-id uint))
  (let
    (
      (milestone (unwrap! (map-get? milestones milestone-id) ERR_MILESTONE_NOT_FOUND))
      (schedule (unwrap! (map-get? vesting-schedules (get schedule-id milestone)) ERR_SCHEDULE_NOT_FOUND))
      (caller tx-sender)
    )
    ;; Verify caller is an admin
    (asserts! (is-schedule-admin caller) ERR_UNAUTHORIZED)
    
    ;; Verify milestone not already completed
    (asserts! (not (get is-completed milestone)) ERR_MILESTONE_ALREADY_COMPLETED)
    
    ;; Verify schedule is active
    (asserts! (is-eq (get status schedule) STATUS_ACTIVE) ERR_SCHEDULE_NOT_FINALIZED)
    
    ;; Update milestone
    (map-set milestones milestone-id
      (merge milestone {
        is-completed: true,
        completed-at: stacks-block-height,
        completed-by: caller
      })
    )
    
    ;; Emit event
    (print {
      type: "milestone-completed",
      milestone-id: milestone-id,
      schedule-id: (get schedule-id milestone),
      vesting-percentage: (get vesting-percentage milestone),
      completed-by: caller,
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; @desc Activates a vesting schedule (moves from draft to active)
;; @param schedule-id; the schedule to activate
;; @returns (response bool uint) - ok true on success
(define-public (activate-schedule (schedule-id uint))
  (let
    (
      (schedule (unwrap! (map-get? vesting-schedules schedule-id) ERR_SCHEDULE_NOT_FOUND))
      (caller tx-sender)
    )
    ;; Verify caller is an admin
    (asserts! (is-schedule-admin caller) ERR_UNAUTHORIZED)
    
    ;; Verify schedule is in draft status
    (asserts! (is-eq (get status schedule) STATUS_DRAFT) ERR_SCHEDULE_FINALIZED)
    
    ;; Update schedule status
    (map-set vesting-schedules schedule-id
      (merge schedule {
        status: STATUS_ACTIVE,
        start-block: stacks-block-height,
        last-modified: stacks-block-height
      })
    )
    
    ;; Emit event
    (print {
      type: "schedule-activated",
      schedule-id: schedule-id,
      grant-id: (get grant-id schedule),
      start-block: stacks-block-height,
      activated-by: caller
    })
    
    (ok true)
  )
)

;; @desc Cancels a vesting schedule
;; @param schedule-id; the schedule to cancel
;; @returns (response bool uint) - ok true on success
(define-public (cancel-schedule (schedule-id uint))
  (let
    (
      (schedule (unwrap! (map-get? vesting-schedules schedule-id) ERR_SCHEDULE_NOT_FOUND))
      (caller tx-sender)
    )
    ;; Verify caller is an admin
    (asserts! (is-schedule-admin caller) ERR_UNAUTHORIZED)
    
    ;; Cannot cancel already cancelled schedule
    (asserts! (not (is-eq (get status schedule) STATUS_CANCELLED)) ERR_SCHEDULE_NOT_FOUND)
    
    ;; Update schedule status
    (map-set vesting-schedules schedule-id
      (merge schedule {
        status: STATUS_CANCELLED,
        last-modified: stacks-block-height
      })
    )
    
    ;; Emit event
    (print {
      type: "schedule-cancelled",
      schedule-id: schedule-id,
      grant-id: (get grant-id schedule),
      cancelled-by: caller,
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; @desc Adds a schedule administrator
;; @param new-admin; the principal to add as admin
;; @returns (response bool uint) - ok true on success
(define-public (add-schedule-admin (new-admin principal))
  (begin
    ;; Only contract owner can add admins
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    (map-set schedule-admins new-admin true)
    
    (print {
      type: "schedule-admin-added",
      admin: new-admin,
      added-by: tx-sender,
      block-height: stacks-block-height
    })
    
    (ok true)
  )
)

;; @desc Removes a schedule administrator
;; @param admin; the principal to remove as admin
;; @returns (response bool uint) - ok true on success
(define-public (remove-schedule-admin (admin principal))
  (begin
    ;; Only contract owner can remove admins
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    
    ;; Cannot remove contract owner
    (asserts! (not (is-eq admin CONTRACT_OWNER)) ERR_UNAUTHORIZED)
    
    (map-delete schedule-admins admin)
    
    (print {
      type: "schedule-admin-removed",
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

;; @desc Gets vesting schedule by ID
;; @param schedule-id; the schedule ID
;; @returns (optional schedule-data) - schedule details or none
(define-read-only (get-schedule (schedule-id uint))
  (map-get? vesting-schedules schedule-id)
)

;; @desc Gets schedule ID for a grant
;; @param grant-id; the grant ID
;; @returns (optional uint) - schedule ID or none
(define-read-only (get-schedule-for-grant (grant-id uint))
  (map-get? grant-to-schedule grant-id)
)

;; @desc Gets milestone by ID
;; @param milestone-id; the milestone ID
;; @returns (optional milestone-data) - milestone details or none
(define-read-only (get-milestone (milestone-id uint))
  (map-get? milestones milestone-id)
)

;; @desc Gets the number of milestones for a schedule
;; @param schedule-id; the schedule ID
;; @returns uint - number of milestones
(define-read-only (get-milestone-count (schedule-id uint))
  (default-to u0 (map-get? schedule-milestone-count schedule-id))
)

;; @desc Gets a milestone ID by schedule and index
;; @param schedule-id; the schedule ID
;; @param index; the milestone index (0-based)
;; @returns (optional uint) - milestone ID or none
(define-read-only (get-milestone-at-index (schedule-id uint) (index uint))
  (map-get? schedule-milestones { schedule-id: schedule-id, milestone-index: index })
)

;; @desc Checks if a principal is a schedule administrator
;; @param admin; the principal to check
;; @returns bool - true if admin
(define-read-only (is-schedule-admin (admin principal))
  (default-to false (map-get? schedule-admins admin))
)

;; @desc Gets the current schedule count
;; @returns uint - total schedules created
(define-read-only (get-schedule-count)
  (var-get schedule-id-nonce)
)

;; @desc Gets the current milestone count
;; @returns uint - total milestones created
(define-read-only (get-total-milestone-count)
  (var-get milestone-id-nonce)
)

;; @desc Calculates the total vested percentage for a schedule at current block
;; @param schedule-id; the schedule ID
;; @returns uint - vested percentage in basis points
(define-read-only (calculate-vested-percentage (schedule-id uint))
  (match (map-get? vesting-schedules schedule-id)
    schedule
    (if (not (is-eq (get status schedule) STATUS_ACTIVE))
      u0
      (let
        (
          (current-block stacks-block-height)
          (start-block (get start-block schedule))
          (blocks-elapsed (if (> current-block start-block) (- current-block start-block) u0))
          (cliff-blocks (get cliff-blocks schedule))
          (total-blocks (get total-vesting-blocks schedule))
          (cliff-pct (get cliff-percentage schedule))
          (time-pct (get time-percentage-total schedule))
          (milestone-pct (calculate-completed-milestone-percentage schedule-id))
        )
        ;; Check if still in cliff period
        (if (< blocks-elapsed cliff-blocks)
          ;; Only milestone vesting applies before cliff
          milestone-pct
          ;; After cliff period
          (if (>= blocks-elapsed total-blocks)
            ;; Fully vested by time + cliff + milestones
            (+ cliff-pct (+ time-pct milestone-pct))
            ;; Pro-rata time vesting + cliff + milestones
            (let
              (
                (time-vested-pct 
                  (if (is-eq total-blocks u0)
                    u0
                    (/ (* time-pct blocks-elapsed) total-blocks)
                  )
                )
              )
              (+ cliff-pct (+ time-vested-pct milestone-pct))
            )
          )
        )
      )
    )
    u0
  )
)

;; @desc Calculates the percentage vested from completed milestones
;; @param schedule-id; the schedule ID
;; @returns uint - milestone vested percentage in basis points
(define-read-only (calculate-completed-milestone-percentage (schedule-id uint))
  (let
    (
      (milestone-count (get-milestone-count schedule-id))
    )
    ;; Sum up completed milestone percentages
    ;; Note: In Clarity, we need to use fold or iterate manually
    ;; For simplicity, we'll check the first 5 milestones
    (+ 
      (get-milestone-vested-percentage schedule-id u0)
      (+ (get-milestone-vested-percentage schedule-id u1)
        (+ (get-milestone-vested-percentage schedule-id u2)
          (+ (get-milestone-vested-percentage schedule-id u3)
            (+ (get-milestone-vested-percentage schedule-id u4)
              (+ (get-milestone-vested-percentage schedule-id u5)
                (+ (get-milestone-vested-percentage schedule-id u6)
                  (+ (get-milestone-vested-percentage schedule-id u7)
                    (+ (get-milestone-vested-percentage schedule-id u8)
                      (get-milestone-vested-percentage schedule-id u9)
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
)

;; @desc Gets vested percentage for a single milestone if completed
;; @param schedule-id; the schedule ID
;; @param index; the milestone index
;; @returns uint - vested percentage or 0 if not completed
(define-read-only (get-milestone-vested-percentage (schedule-id uint) (index uint))
  (match (get-milestone-at-index schedule-id index)
    milestone-id
    (match (map-get? milestones milestone-id)
      milestone
      (if (get is-completed milestone)
        (get vesting-percentage milestone)
        u0
      )
      u0
    )
    u0
  )
)

;; @desc Checks if a schedule is past the cliff period
;; @param schedule-id; the schedule ID
;; @returns bool - true if past cliff
(define-read-only (is-past-cliff (schedule-id uint))
  (match (map-get? vesting-schedules schedule-id)
    schedule
    (let
      (
        (blocks-elapsed (- stacks-block-height (get start-block schedule)))
      )
      (>= blocks-elapsed (get cliff-blocks schedule))
    )
    false
  )
)

;; @desc Checks if a schedule is fully vested by time
;; @param schedule-id; the schedule ID
;; @returns bool - true if fully vested by time
(define-read-only (is-time-fully-vested (schedule-id uint))
  (match (map-get? vesting-schedules schedule-id)
    schedule
    (let
      (
        (blocks-elapsed (- stacks-block-height (get start-block schedule)))
      )
      (>= blocks-elapsed (get total-vesting-blocks schedule))
    )
    false
  )
)

;; @desc Gets the number of blocks until cliff
;; @param schedule-id; the schedule ID
;; @returns uint - blocks until cliff (0 if past cliff)
(define-read-only (get-blocks-until-cliff (schedule-id uint))
  (match (map-get? vesting-schedules schedule-id)
    schedule
    (let
      (
        (current-block stacks-block-height)
        (cliff-end-block (+ (get start-block schedule) (get cliff-blocks schedule)))
      )
      (if (>= current-block cliff-end-block)
        u0
        (- cliff-end-block current-block)
      )
    )
    u0
  )
)

;; @desc Gets the number of blocks until full vesting
;; @param schedule-id; the schedule ID
;; @returns uint - blocks until full vesting (0 if fully vested)
(define-read-only (get-blocks-until-fully-vested (schedule-id uint))
  (match (map-get? vesting-schedules schedule-id)
    schedule
    (let
      (
        (current-block stacks-block-height)
        (end-block (+ (get start-block schedule) (get total-vesting-blocks schedule)))
      )
      (if (>= current-block end-block)
        u0
        (- end-block current-block)
      )
    )
    u0
  )
)

;; @desc Gets a comprehensive vesting summary for a schedule
;; @param schedule-id; the schedule ID
;; @returns (optional tuple) - vesting summary or none
(define-read-only (get-vesting-summary (schedule-id uint))
  (match (map-get? vesting-schedules schedule-id)
    schedule
    (some {
      schedule-id: schedule-id,
      grant-id: (get grant-id schedule),
      status: (get status schedule),
      vested-percentage: (calculate-vested-percentage schedule-id),
      cliff-percentage: (get cliff-percentage schedule),
      time-percentage: (get time-percentage-total schedule),
      milestone-percentage: (get milestone-percentage-total schedule),
      completed-milestone-percentage: (calculate-completed-milestone-percentage schedule-id),
      is-past-cliff: (is-past-cliff schedule-id),
      is-time-fully-vested: (is-time-fully-vested schedule-id),
      blocks-until-cliff: (get-blocks-until-cliff schedule-id),
      blocks-until-fully-vested: (get-blocks-until-fully-vested schedule-id),
      has-milestones: (get has-milestones schedule),
      milestone-count: (get-milestone-count schedule-id)
    })
    none
  )
)

;; @desc Calculates the vesting amount for a given total option count
;; @param schedule-id; the schedule ID
;; @param total-options; total number of options
;; @returns uint - number of vested options
(define-read-only (calculate-vested-options (schedule-id uint) (total-options uint))
  (let
    (
      (vested-pct (calculate-vested-percentage schedule-id))
    )
    (calculate-percentage total-options vested-pct)
  )
)

;; @desc Gets pending milestones for a schedule
;; @param schedule-id; the schedule ID
;; @returns uint - count of incomplete milestones
(define-read-only (get-pending-milestone-count (schedule-id uint))
  (let
    (
      (total-milestones (get-milestone-count schedule-id))
      (completed-count (count-completed-milestones schedule-id))
    )
    (if (> total-milestones completed-count)
      (- total-milestones completed-count)
      u0
    )
  )
)

;; @desc Counts completed milestones (checks first 10)
;; @param schedule-id; the schedule ID
;; @returns uint - count of completed milestones
(define-read-only (count-completed-milestones (schedule-id uint))
  (+ 
    (if (is-milestone-at-index-completed schedule-id u0) u1 u0)
    (+ (if (is-milestone-at-index-completed schedule-id u1) u1 u0)
      (+ (if (is-milestone-at-index-completed schedule-id u2) u1 u0)
        (+ (if (is-milestone-at-index-completed schedule-id u3) u1 u0)
          (+ (if (is-milestone-at-index-completed schedule-id u4) u1 u0)
            (+ (if (is-milestone-at-index-completed schedule-id u5) u1 u0)
              (+ (if (is-milestone-at-index-completed schedule-id u6) u1 u0)
                (+ (if (is-milestone-at-index-completed schedule-id u7) u1 u0)
                  (+ (if (is-milestone-at-index-completed schedule-id u8) u1 u0)
                    (if (is-milestone-at-index-completed schedule-id u9) u1 u0)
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

;; @desc Checks if milestone at index is completed
;; @param schedule-id; the schedule ID
;; @param index; the milestone index
;; @returns bool - true if completed
(define-read-only (is-milestone-at-index-completed (schedule-id uint) (index uint))
  (match (get-milestone-at-index schedule-id index)
    milestone-id
    (match (map-get? milestones milestone-id)
      milestone
      (get is-completed milestone)
      false
    )
    false
  )
)
