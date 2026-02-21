;; title: token
;; version: 1.0.0
;; summary: SIP-010 compliant fungible token for employee stock options
;; description: This contract implements a SIP-010 compliant fungible token that represents
;;              company equity shares for the ESO vesting system. It provides standard
;;              token functionality including transfers, approvals, and balance tracking.

;; traits
;;
;; This contract implements the SIP-010 fungible token standard
;; All required functions are present: transfer, get-name, get-symbol, 
;; get-decimals, get-balance, get-total-supply, get-token-uri

;; token definitions
;;
(define-fungible-token equity-token)

;; constants
;;
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_NOT_TOKEN_OWNER (err u101))
(define-constant ERR_INSUFFICIENT_BALANCE (err u102))
(define-constant ERR_INVALID_AMOUNT (err u103))
(define-constant ERR_INVALID_RECIPIENT (err u104))
(define-constant ERR_TRANSFER_FAILED (err u105))

;; Token metadata constants
(define-constant TOKEN_NAME "Equity Token")
(define-constant TOKEN_SYMBOL "EQT")
(define-constant TOKEN_DECIMALS u6)
(define-constant TOKEN_URI u"https://example.com/token-metadata.json")

;; data vars
;;
(define-data-var token-uri (string-utf8 256) u"https://example.com/token-metadata.json")

;; data maps
;;

;; Authorized minters map - allows designated contracts/principals to mint tokens
(define-map authorized-minters principal bool)

;; public functions
;;

;; @desc Transfers tokens from tx-sender to a specified recipient
;; @param amount; the amount of tokens to transfer (in micro-units)
;; @param sender; the principal address of the sender
;; @param recipient; the principal address of the recipient
;; @param memo; optional memo buffer for additional context
;; @returns (response bool uint) - ok true on success, error code on failure
(define-public (transfer (amount uint) (sender principal) (recipient principal) (memo (optional (buff 34))))
  (begin
    ;; Validate that tx-sender is the sender
    (asserts! (is-eq tx-sender sender) ERR_NOT_TOKEN_OWNER)
    ;; Validate amount is greater than zero
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    ;; Validate recipient is not sender
    (asserts! (not (is-eq sender recipient)) ERR_INVALID_RECIPIENT)
    ;; Execute the transfer
    (try! (ft-transfer? equity-token amount sender recipient))
    ;; Print transfer event
    (print {
      type: "transfer",
      sender: sender,
      recipient: recipient,
      amount: amount,
      memo: memo
    })
    (ok true)
  )
)

;; @desc Returns the token name
;; @returns (response (string-ascii 32) uint) - token name
(define-read-only (get-name)
  (ok TOKEN_NAME)
)

;; @desc Returns the token symbol
;; @returns (response (string-ascii 32) uint) - token symbol
(define-read-only (get-symbol)
  (ok TOKEN_SYMBOL)
)

;; @desc Returns the number of decimals used by the token
;; @returns (response uint uint) - number of decimals
(define-read-only (get-decimals)
  (ok TOKEN_DECIMALS)
)

;; @desc Returns the balance of the specified account
;; @param who; the principal address to query
;; @returns (response uint uint) - account balance
(define-read-only (get-balance (who principal))
  (ok (ft-get-balance equity-token who))
)

;; @desc Returns the total supply of tokens
;; @returns (response uint uint) - total token supply
(define-read-only (get-total-supply)
  (ok (ft-get-supply equity-token))
)

;; @desc Returns the token URI for metadata
;; @returns (response (optional (string-utf8 256)) uint) - token URI
(define-read-only (get-token-uri)
  (ok (some (var-get token-uri)))
)

;; read only functions
;;

;; @desc Checks if a principal has sufficient balance
;; @param account; the principal to check
;; @param amount; the amount to verify
;; @returns bool - true if balance is sufficient
(define-read-only (has-sufficient-balance (account principal) (amount uint))
  (>= (ft-get-balance equity-token account) amount)
)

;; private functions
;;

;; @desc Checks if a principal is authorized to mint (owner or authorized minter)
;; @param minter; the principal to check
;; @returns bool - true if authorized
(define-private (can-mint (minter principal))
  (or
    (is-eq minter CONTRACT_OWNER)
    (default-to false (map-get? authorized-minters minter))
  )
)

;; @desc Mints new tokens (restricted to contract owner or authorized minters)
;; @param amount; amount of tokens to mint
;; @param recipient; principal to receive minted tokens
;; @returns (response bool uint) - ok true on success
(define-public (mint (amount uint) (recipient principal))
  (begin
    ;; Only contract owner or authorized minters can mint
    (asserts! (can-mint tx-sender) ERR_UNAUTHORIZED)
    ;; Validate amount
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    ;; Mint tokens
    (try! (ft-mint? equity-token amount recipient))
    ;; Print mint event
    (print {
      type: "mint",
      recipient: recipient,
      amount: amount
    })
    (ok true)
  )
)

;; @desc Adds an authorized minter (restricted to contract owner)
;; @param minter; principal to authorize for minting
;; @returns (response bool uint) - ok true on success
(define-public (add-authorized-minter (minter principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-set authorized-minters minter true)
    (print {
      type: "minter-added",
      minter: minter,
      added-by: tx-sender
    })
    (ok true)
  )
)

;; @desc Removes an authorized minter (restricted to contract owner)
;; @param minter; principal to deauthorize
;; @returns (response bool uint) - ok true on success
(define-public (remove-authorized-minter (minter principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (map-delete authorized-minters minter)
    (print {
      type: "minter-removed",
      minter: minter,
      removed-by: tx-sender
    })
    (ok true)
  )
)

;; @desc Checks if a principal is an authorized minter
;; @param minter; the principal to check
;; @returns bool - true if authorized
(define-read-only (is-authorized-minter (minter principal))
  (or
    (is-eq minter CONTRACT_OWNER)
    (default-to false (map-get? authorized-minters minter))
  )
)

;; @desc Burns tokens from an account (restricted to contract owner)
;; @param amount; amount of tokens to burn
;; @param owner; principal whose tokens will be burned
;; @returns (response bool uint) - ok true on success
(define-public (burn (amount uint) (owner principal))
  (begin
    ;; Only contract owner can burn
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    ;; Validate amount
    (asserts! (> amount u0) ERR_INVALID_AMOUNT)
    ;; Burn tokens
    (try! (ft-burn? equity-token amount owner))
    ;; Print burn event
    (print {
      type: "burn",
      owner: owner,
      amount: amount
    })
    (ok true)
  )
)

;; @desc Updates the token URI (restricted to contract owner)
;; @param new-uri; new token URI string
;; @returns (response bool uint) - ok true on success
(define-public (set-token-uri (new-uri (string-utf8 256)))
  (begin
    ;; Only contract owner can update URI
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    ;; Update URI
    (var-set token-uri new-uri)
    ;; Print update event
    (print {
      type: "token-uri-update",
      new-uri: new-uri
    })
    (ok true)
  )
)

