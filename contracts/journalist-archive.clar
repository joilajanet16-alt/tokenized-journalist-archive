;; Tokenized Digital Archive for Journalists
;; A blockchain-based immutable archive system for recording and verifying journalistic content

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-ALREADY-EXISTS (err u101))
(define-constant ERR-NOT-FOUND (err u102))
(define-constant ERR-INVALID-PARAMS (err u103))
(define-constant ERR-NOT-PUBLISHER (err u104))
(define-constant ERR-NOT-OWNER (err u105))
(define-constant ERR-ALREADY-REGISTERED (err u106))
(define-constant ERR-INVALID-LICENSE (err u107))
(define-constant ERR-INVALID-CATEGORY (err u108))

;; Article category constants
(define-constant CATEGORY-INVESTIGATIVE u1)
(define-constant CATEGORY-NEWS u2)
(define-constant CATEGORY-OPINION u3)
(define-constant CATEGORY-FEATURE u4)
(define-constant CATEGORY-EDITORIAL u5)

;; License type constants
(define-constant LICENSE-CC-BY u1)
(define-constant LICENSE-CC-BY-SA u2)
(define-constant LICENSE-CC-BY-NC u3)
(define-constant LICENSE-ALL-RIGHTS u4)

;; Data Variables
(define-data-var next-article-id uint u1)
(define-data-var total-articles uint u0)
(define-data-var total-publishers uint u0)
(define-data-var contract-admin principal CONTRACT-OWNER)

;; Publisher profile structure
(define-map publishers
  principal
  {
    organization-name: (string-ascii 100),
    verified: bool,
    registration-date: uint,
    total-articles: uint,
    reputation-score: uint
  }
)

;; Article archive structure
(define-map articles
  uint
  {
    publisher: principal,
    content-hash: (buff 32),
    title: (string-utf8 200),
    author-name: (string-utf8 100),
    publication-timestamp: uint,
    category: uint,
    license-type: uint,
    endorsement-count: uint,
    correction-reference: (optional uint)
  }
)

;; Mapping from content hash to article ID for verification
(define-map content-hash-to-article
  (buff 32)
  uint
)

;; Token ownership mapping
(define-map article-ownership
  uint
  principal
)

;; Endorsement tracking
(define-map article-endorsements
  { article-id: uint, endorser: principal }
  bool
)

;; Publisher registration function
(define-public (register-publisher (organization-name (string-ascii 100)))
  (let
    (
      (caller tx-sender)
    )
    (asserts! (> (len organization-name) u0) ERR-INVALID-PARAMS)
    (asserts! (is-none (map-get? publishers caller)) ERR-ALREADY-REGISTERED)
    (map-set publishers caller {
      organization-name: organization-name,
      verified: false,
      registration-date: stacks-block-height,
      total-articles: u0,
      reputation-score: u0
    })
    (var-set total-publishers (+ (var-get total-publishers) u1))
    (ok true)
  )
)

;; Archive a new article
(define-public (archive-article
    (content-hash (buff 32))
    (title (string-utf8 200))
    (author-name (string-utf8 100))
    (category uint)
    (license-type uint)
  )
  (let
    (
      (caller tx-sender)
      (article-id (var-get next-article-id))
      (publisher-data (unwrap! (map-get? publishers caller) ERR-NOT-PUBLISHER))
    )
    ;; Validate inputs
    (asserts! (> (len title) u0) ERR-INVALID-PARAMS)
    (asserts! (> (len author-name) u0) ERR-INVALID-PARAMS)
    (asserts! (is-valid-category category) ERR-INVALID-CATEGORY)
    (asserts! (is-valid-license license-type) ERR-INVALID-LICENSE)
    (asserts! (is-none (map-get? content-hash-to-article content-hash)) ERR-ALREADY-EXISTS)
    
    ;; Store article data
    (map-set articles article-id {
      publisher: caller,
      content-hash: content-hash,
      title: title,
      author-name: author-name,
      publication-timestamp: stacks-block-height,
      category: category,
      license-type: license-type,
      endorsement-count: u0,
      correction-reference: none
    })
    
    ;; Map content hash to article ID
    (map-set content-hash-to-article content-hash article-id)
    
    ;; Set ownership
    (map-set article-ownership article-id caller)
    
    ;; Update publisher stats
    (map-set publishers caller
      (merge publisher-data {
        total-articles: (+ (get total-articles publisher-data) u1),
        reputation-score: (+ (get reputation-score publisher-data) u10)
      })
    )
    
    ;; Update global counters
    (var-set next-article-id (+ article-id u1))
    (var-set total-articles (+ (var-get total-articles) u1))
    
    (ok article-id)
  )
)

;; Transfer article ownership
(define-public (transfer-archive-token (article-id uint) (new-owner principal))
  (let
    (
      (caller tx-sender)
      (current-owner (unwrap! (map-get? article-ownership article-id) ERR-NOT-FOUND))
    )
    (asserts! (is-eq caller current-owner) ERR-NOT-OWNER)
    (map-set article-ownership article-id new-owner)
    (ok true)
  )
)

;; Endorse an article
(define-public (endorse-article (article-id uint))
  (let
    (
      (caller tx-sender)
      (article-data (unwrap! (map-get? articles article-id) ERR-NOT-FOUND))
      (endorsement-key { article-id: article-id, endorser: caller })
    )
    ;; Check if publisher is registered
    (asserts! (is-some (map-get? publishers caller)) ERR-NOT-PUBLISHER)
    ;; Check if already endorsed
    (asserts! (is-none (map-get? article-endorsements endorsement-key)) ERR-ALREADY-EXISTS)
    ;; Cannot endorse own article
    (asserts! (not (is-eq caller (get publisher article-data))) ERR-NOT-AUTHORIZED)
    
    ;; Record endorsement
    (map-set article-endorsements endorsement-key true)
    
    ;; Update endorsement count
    (map-set articles article-id
      (merge article-data {
        endorsement-count: (+ (get endorsement-count article-data) u1)
      })
    )
    
    (ok true)
  )
)

;; Add correction reference to an article
(define-public (add-correction-reference (original-article-id uint) (correction-article-id uint))
  (let
    (
      (caller tx-sender)
      (article-data (unwrap! (map-get? articles original-article-id) ERR-NOT-FOUND))
      (correction-exists (unwrap! (map-get? articles correction-article-id) ERR-NOT-FOUND))
    )
    ;; Only the publisher can add corrections
    (asserts! (is-eq caller (get publisher article-data)) ERR-NOT-AUTHORIZED)
    
    ;; Update article with correction reference
    (map-set articles original-article-id
      (merge article-data {
        correction-reference: (some correction-article-id)
      })
    )
    
    (ok true)
  )
)

;; Update publisher verification status (admin only)
(define-public (update-publisher-verification (publisher principal) (verified bool))
  (let
    (
      (publisher-data (unwrap! (map-get? publishers publisher) ERR-NOT-FOUND))
    )
    (asserts! (is-eq tx-sender (var-get contract-admin)) ERR-NOT-AUTHORIZED)
    
    (map-set publishers publisher
      (merge publisher-data { verified: verified })
    )
    
    (ok true)
  )
)

;; Read-only functions

;; Get article details
(define-read-only (get-article-details (article-id uint))
  (map-get? articles article-id)
)

;; Get publisher information
(define-read-only (get-publisher-info (publisher principal))
  (map-get? publishers publisher)
)

;; Get article by content hash
(define-read-only (get-article-by-hash (content-hash (buff 32)))
  (match (map-get? content-hash-to-article content-hash)
    article-id (map-get? articles article-id)
    none
  )
)

;; Verify article hash matches archived content
(define-read-only (verify-article-hash (article-id uint) (provided-hash (buff 32)))
  (match (map-get? articles article-id)
    article-data (ok (is-eq (get content-hash article-data) provided-hash))
    ERR-NOT-FOUND
  )
)

;; Check ownership of an article token
(define-read-only (check-ownership (article-id uint))
  (map-get? article-ownership article-id)
)

;; Get total number of archived articles
(define-read-only (get-total-archives)
  (ok (var-get total-articles))
)

;; Get total number of registered publishers
(define-read-only (get-total-publishers)
  (ok (var-get total-publishers))
)

;; Check if a publisher has endorsed an article
(define-read-only (has-endorsed (article-id uint) (publisher principal))
  (is-some (map-get? article-endorsements { article-id: article-id, endorser: publisher }))
)

;; Get contract admin
(define-read-only (get-contract-admin)
  (ok (var-get contract-admin))
)

;; Private helper functions

;; Validate category
(define-private (is-valid-category (category uint))
  (or
    (is-eq category CATEGORY-INVESTIGATIVE)
    (or
      (is-eq category CATEGORY-NEWS)
      (or
        (is-eq category CATEGORY-OPINION)
        (or
          (is-eq category CATEGORY-FEATURE)
          (is-eq category CATEGORY-EDITORIAL)
        )
      )
    )
  )
)

;; Validate license type
(define-private (is-valid-license (license uint))
  (or
    (is-eq license LICENSE-CC-BY)
    (or
      (is-eq license LICENSE-CC-BY-SA)
      (or
        (is-eq license LICENSE-CC-BY-NC)
        (is-eq license LICENSE-ALL-RIGHTS)
      )
    )
  )
)

;; title: journalist-archive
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

