;; CloudVault - Decentralized Cloud Storage Service
;; Manage cloud storage subscriptions and data hosting on Stacks

;; Constants
(define-constant platform-administrator tx-sender)
(define-constant err-administrator-only (err u100))
(define-constant err-record-not-found (err u101))
(define-constant err-duplicate-entry (err u102))
(define-constant err-permission-denied (err u103))
(define-constant err-lease-expired (err u104))
(define-constant err-balance-insufficient (err u105))
(define-constant err-invalid-term (err u106))
(define-constant err-service-suspended (err u107))

;; Data Variables
(define-data-var platform-percentage uint u250) ;; 2.5% platform cut (basis points)
(define-data-var lease-counter uint u0)

;; Data Maps
(define-map storage-leases
    uint
    {
        host: principal,
        client: principal,
        cost: uint,
        start-height: uint,
        end-height: uint,
        term: uint,
        auto-extend: bool,
        enabled: bool
    }
)

(define-map host-packages
    principal
    {
        monthly-cost: uint,
        yearly-cost: uint,
        package-title: (string-ascii 50),
        max-clients: uint,
        operational: bool
    }
)

(define-map client-tally
    principal
    uint
)

(define-map client-leases
    {client: principal, host: principal}
    uint
)

;; Private Functions
(define-private (calculate-platform-cut (cost uint))
    (/ (* cost (var-get platform-percentage)) u10000)
)

;; Read-Only Functions
(define-read-only (get-storage-lease (lease-id uint))
    (map-get? storage-leases lease-id)
)

(define-read-only (get-host-package (host principal))
    (map-get? host-packages host)
)

(define-read-only (get-client-tally (host principal))
    (default-to u0 (map-get? client-tally host))
)

(define-read-only (get-platform-percentage)
    (ok (var-get platform-percentage))
)

(define-read-only (get-client-lease (client principal) (host principal))
    (map-get? client-leases {client: client, host: host})
)

(define-read-only (is-lease-enabled (lease-id uint))
    (match (map-get? storage-leases lease-id)
        lease
            (and 
                (get enabled lease)
                (>= stacks-block-height (get start-height lease))
                (<= stacks-block-height (get end-height lease))
            )
        false
    )
)

;; Public Functions

;; Create a host package
(define-public (create-host-package 
    (monthly-cost uint)
    (yearly-cost uint)
    (package-title (string-ascii 50))
    (max-clients uint))
    (begin
        (asserts! (is-none (map-get? host-packages tx-sender)) err-duplicate-entry)
        (asserts! (> monthly-cost u0) err-invalid-term)
        (ok (map-set host-packages tx-sender {
            monthly-cost: monthly-cost,
            yearly-cost: yearly-cost,
            package-title: package-title,
            max-clients: max-clients,
            operational: true
        }))
    )
)

;; Update host package
(define-public (update-host-package
    (monthly-cost uint)
    (yearly-cost uint)
    (package-title (string-ascii 50))
    (max-clients uint)
    (operational bool))
    (begin
        (asserts! (is-some (map-get? host-packages tx-sender)) err-record-not-found)
        (ok (map-set host-packages tx-sender {
            monthly-cost: monthly-cost,
            yearly-cost: yearly-cost,
            package-title: package-title,
            max-clients: max-clients,
            operational: operational
        }))
    )
)

;; Purchase storage
(define-public (purchase-storage (host principal) (term uint) (auto-extend bool))
    (let
        (
            (package (unwrap! (map-get? host-packages host) err-record-not-found))
            (cost (if (is-eq term u12) (get yearly-cost package) (get monthly-cost package)))
            (platform-cut (calculate-platform-cut cost))
            (host-payout (- cost platform-cut))
            (lease-id (+ (var-get lease-counter) u1))
            (active-clients (get-client-tally host))
            (end-height (+ stacks-block-height (* term u1440)))
        )
        (asserts! (get operational package) err-service-suspended)
        (asserts! (< active-clients (get max-clients package)) err-permission-denied)
        (asserts! (or (is-eq term u1) (is-eq term u12)) err-invalid-term)
        
        ;; Execute payment
        (try! (stx-transfer? cost tx-sender (as-contract tx-sender)))
        (try! (as-contract (stx-transfer? host-payout tx-sender host)))
        (try! (as-contract (stx-transfer? platform-cut tx-sender platform-administrator)))
        
        ;; Initialize lease
        (map-set storage-leases lease-id {
            host: host,
            client: tx-sender,
            cost: cost,
            start-height: stacks-block-height,
            end-height: end-height,
            term: term,
            auto-extend: auto-extend,
            enabled: true
        })
        
        ;; Update records
        (map-set client-leases {client: tx-sender, host: host} lease-id)
        (map-set client-tally host (+ active-clients u1))
        (var-set lease-counter lease-id)
        
        (ok lease-id)
    )
)

;; Extend lease
(define-public (extend-lease (lease-id uint))
    (let
        (
            (lease (unwrap! (map-get? storage-leases lease-id) err-record-not-found))
            (package (unwrap! (map-get? host-packages (get host lease)) err-record-not-found))
            (term (get term lease))
            (cost (if (is-eq term u12) (get yearly-cost package) (get monthly-cost package)))
            (platform-cut (calculate-platform-cut cost))
            (host-payout (- cost platform-cut))
            (new-end-height (+ (get end-height lease) (* term u144)))
        )
        (asserts! (is-eq tx-sender (get client lease)) err-permission-denied)
        (asserts! (get enabled lease) err-service-suspended)
        
        ;; Execute payment
        (try! (stx-transfer? cost tx-sender (as-contract tx-sender)))
        (try! (as-contract (stx-transfer? host-payout tx-sender (get host lease))))
        (try! (as-contract (stx-transfer? platform-cut tx-sender platform-administrator)))
        
        ;; Update lease
        (ok (map-set storage-leases lease-id
            (merge lease {end-height: new-end-height})
        ))
    )
)

;; Terminate lease
(define-public (terminate-lease (lease-id uint))
    (let
        (
            (lease (unwrap! (map-get? storage-leases lease-id) err-record-not-found))
        )
        (asserts! (is-eq tx-sender (get client lease)) err-permission-denied)
        (asserts! (get enabled lease) err-service-suspended)
        
        (ok (map-set storage-leases lease-id
            (merge lease {enabled: false, auto-extend: false})
        ))
    )
)

;; Adjust platform percentage (administrator only)
(define-public (adjust-platform-percentage (new-percentage uint))
    (begin
        (asserts! (is-eq tx-sender platform-administrator) err-administrator-only)
        (ok (var-set platform-percentage new-percentage))
    )
)