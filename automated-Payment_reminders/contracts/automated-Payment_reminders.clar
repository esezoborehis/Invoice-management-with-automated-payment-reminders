;; Invoice Management System with Automated Payment Reminders
;; Built with Clarinet for Stacks blockchain

;; Constants
(define-constant CONTRACT-OWNER tx-sender)
(define-constant ERR-NOT-AUTHORIZED (err u100))
(define-constant ERR-INVOICE-NOT-FOUND (err u101))
(define-constant ERR-INVALID-AMOUNT (err u102))
(define-constant ERR-ALREADY-PAID (err u103))
(define-constant ERR-OVERDUE (err u104))
(define-constant ERR-INVALID-DATE (err u105))

;; Data Variables
(define-data-var next-invoice-id uint u1)
(define-data-var reminder-fee uint u1000000) ;; 1 STX in microSTX

;; Invoice status constants
(define-constant STATUS-PENDING u0)
(define-constant STATUS-PAID u1)
(define-constant STATUS-OVERDUE u2)
(define-constant STATUS-CANCELLED u3)

;; Data Maps
(define-map invoices
  { invoice-id: uint }
  {
    client: principal,
    amount: uint,
    description: (string-utf8 256),
    created-at: uint,
    due-date: uint,
    status: uint,
    paid-at: (optional uint),
    payment-hash: (optional (buff 32))
  }
)

(define-map client-invoices
  { client: principal }
  { invoice-ids: (list 100 uint) }
)

(define-map payment-reminders
  { invoice-id: uint }
  {
    last-reminder: uint,
    reminder-count: uint,
    next-reminder: uint
  }
)

(define-map reminder-schedule
  { reminder-type: uint }
  { days-before-due: uint, days-after-due: uint }
)

;; Initialize reminder schedule
(map-set reminder-schedule { reminder-type: u1 } { days-before-due: u7, days-after-due: u0 })  ;; 7 days before due
(map-set reminder-schedule { reminder-type: u2 } { days-before-due: u3, days-after-due: u0 })  ;; 3 days before due
(map-set reminder-schedule { reminder-type: u3 } { days-before-due: u0, days-after-due: u1 })  ;; 1 day after due
(map-set reminder-schedule { reminder-type: u4 } { days-before-due: u0, days-after-due: u7 })  ;; 7 days after due

;; Events
(define-data-var invoice-created-event (string-ascii 32) "invoice-created")
(define-data-var payment-received-event (string-ascii 32) "payment-received")
(define-data-var reminder-sent-event (string-ascii 32) "reminder-sent")

;; Private Functions
(define-private (is-authorized (sender principal))
  (is-eq sender CONTRACT-OWNER)
)

;; Manual block height tracking (alternative to block-height)
(define-data-var current-block uint u1)

(define-private (get-current-block-height)
  (var-get current-block)
)

(define-private (increment-block-height)
  (var-set current-block (+ (var-get current-block) u1))
)

(define-private (calculate-reminder-date (due-date uint) (days-offset int))
  (if (>= days-offset 0)
    (+ due-date (to-uint days-offset))
    (if (>= due-date (to-uint (* days-offset -1)))
      (- due-date (to-uint (* days-offset -1)))
      u0
    )
  )
)

(define-private (add-invoice-to-client (client principal) (invoice-id uint))
  (let (
    (current-invoices (default-to { invoice-ids: (list) } 
                      (map-get? client-invoices { client: client })))
    (new-invoice-list (as-max-len? 
                       (append (get invoice-ids current-invoices) invoice-id) 
                       u100))
  )
    (match new-invoice-list
      updated-list (begin
                     (map-set client-invoices 
                       { client: client }
                       { invoice-ids: updated-list })
                     (ok true))
      (err u999)
    )
  )
)

;; Public Functions

;; Create a new invoice
(define-public (create-invoice (client principal) (amount uint) (description (string-utf8 256)) (due-date uint))
  (let (
    (invoice-id (var-get next-invoice-id))
    (current-height (get-current-block-height))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (> amount u0) ERR-INVALID-AMOUNT)
    (asserts! (> due-date current-height) ERR-INVALID-DATE)
    
    ;; Increment block height for this transaction
    (increment-block-height)
    
    ;; Create the invoice
    (map-set invoices
      { invoice-id: invoice-id }
      {
        client: client,
        amount: amount,
        description: description,
        created-at: (get-current-block-height),
        due-date: due-date,
        status: STATUS-PENDING,
        paid-at: none,
        payment-hash: none
      }
    )
    
    ;; Initialize payment reminders
    (map-set payment-reminders
      { invoice-id: invoice-id }
      {
        last-reminder: u0,
        reminder-count: u0,
        next-reminder: (calculate-reminder-date due-date -7) ;; First reminder 7 days before due
      }
    )
    
    ;; Add to client's invoice list
    (try! (add-invoice-to-client client invoice-id))
    
    ;; Increment next invoice ID
    (var-set next-invoice-id (+ invoice-id u1))
    
    ;; Print event
    (print { event: "invoice-created", invoice-id: invoice-id, client: client, amount: amount })
    
    (ok invoice-id)
  )
)

;; Record payment for an invoice
(define-public (record-payment (invoice-id uint) (payment-hash (buff 32)))
  (let (
    (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) ERR-INVOICE-NOT-FOUND))
    (current-height (get-current-block-height))
  )
    (asserts! (is-eq tx-sender (get client invoice)) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status invoice) STATUS-PENDING) ERR-ALREADY-PAID)
    
    ;; Increment block height for this transaction
    (increment-block-height)
    
    ;; Update invoice status
    (map-set invoices
      { invoice-id: invoice-id }
      (merge invoice {
        status: STATUS-PAID,
        paid-at: (some (get-current-block-height)),
        payment-hash: (some payment-hash)
      })
    )
    
    ;; Print event
    (print { event: "payment-received", invoice-id: invoice-id, amount: (get amount invoice) })
    
    (ok true)
  )
)

;; Send payment reminder
(define-public (send-reminder (invoice-id uint))
  (let (
    (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) ERR-INVOICE-NOT-FOUND))
    (reminder-info (unwrap! (map-get? payment-reminders { invoice-id: invoice-id }) ERR-INVOICE-NOT-FOUND))
    (current-height (get-current-block-height))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status invoice) STATUS-PENDING) ERR-ALREADY-PAID)
    (asserts! (>= current-height (get next-reminder reminder-info)) (err u106))
    
    ;; Increment block height for this transaction
    (increment-block-height)
    
    (let (
      (new-reminder-count (+ (get reminder-count reminder-info) u1))
      (next-reminder-date (+ (get-current-block-height) u100)) ;; Next reminder in 100 blocks (~16 hours)
    )
      ;; Update reminder info
      (map-set payment-reminders
        { invoice-id: invoice-id }
        {
          last-reminder: (get-current-block-height),
          reminder-count: new-reminder-count,
          next-reminder: next-reminder-date
        }
      )
      
      ;; Update invoice status if overdue
      (if (> (get-current-block-height) (get due-date invoice))
        (map-set invoices
          { invoice-id: invoice-id }
          (merge invoice { status: STATUS-OVERDUE })
        )
        true
      )
      
      ;; Print event
      (print { 
        event: "reminder-sent", 
        invoice-id: invoice-id, 
        client: (get client invoice),
        reminder-count: new-reminder-count,
        overdue: (> (get-current-block-height) (get due-date invoice))
      })
      
      (ok true)
    )
  )
)

;; Batch process reminders (automated function)
(define-public (process-automated-reminders (invoice-ids (list 20 uint)))
  (let (
    (current-height (get-current-block-height))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    
    (ok (map process-single-reminder invoice-ids))
  )
)

(define-private (process-single-reminder (invoice-id uint))
  (let (
    (invoice-opt (map-get? invoices { invoice-id: invoice-id }))
    (reminder-opt (map-get? payment-reminders { invoice-id: invoice-id }))
  )
    (match invoice-opt
      invoice (match reminder-opt
        reminder (if (and 
                     (is-eq (get status invoice) STATUS-PENDING)
                     (>= (get-current-block-height) (get next-reminder reminder)))
                   (begin
                     (unwrap-panic (send-reminder invoice-id))
                     true
                   )
                   false
                 )
        false
      )
      false
    )
  )
)

;; Cancel an invoice
(define-public (cancel-invoice (invoice-id uint))
  (let (
    (invoice (unwrap! (map-get? invoices { invoice-id: invoice-id }) ERR-INVOICE-NOT-FOUND))
  )
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (is-eq (get status invoice) STATUS-PENDING) ERR-ALREADY-PAID)
    
    (map-set invoices
      { invoice-id: invoice-id }
      (merge invoice { status: STATUS-CANCELLED })
    )
    
    (print { event: "invoice-cancelled", invoice-id: invoice-id })
    
    (ok true)
  )
)

;; Read-only functions

;; Get invoice details
(define-read-only (get-invoice (invoice-id uint))
  (map-get? invoices { invoice-id: invoice-id })
)

;; Get client's invoices
(define-read-only (get-client-invoices (client principal))
  (map-get? client-invoices { client: client })
)

;; Get invoice reminder info
(define-read-only (get-reminder-info (invoice-id uint))
  (map-get? payment-reminders { invoice-id: invoice-id })
)

;; Get overdue invoices (for batch processing)
(define-read-only (get-invoice-status (invoice-id uint))
  (let (
    (invoice-opt (map-get? invoices { invoice-id: invoice-id }))
  )
    (match invoice-opt
      invoice (let (
        (current-height (get-current-block-height))
        (is-overdue (and 
                     (is-eq (get status invoice) STATUS-PENDING)
                     (> current-height (get due-date invoice))))
      )
        (some {
          invoice-id: invoice-id,
          status: (get status invoice),
          is-overdue: is-overdue,
          due-date: (get due-date invoice),
          current-height: current-height
        })
      )
      none
    )
  )
)

;; Get next invoice ID
(define-read-only (get-next-invoice-id)
  (var-get next-invoice-id)
)

;; Administrative functions

;; Update the current block height manually (for testing/simulation)
(define-public (update-block-height (new-height uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (asserts! (>= new-height (var-get current-block)) (err u107))
    (var-set current-block new-height)
    (ok true)
  )
)

;; Get current tracked block height
(define-read-only (get-tracked-block-height)
  (var-get current-block)
)

;; Update reminder fee
(define-public (set-reminder-fee (new-fee uint))
  (begin
    (asserts! (is-authorized tx-sender) ERR-NOT-AUTHORIZED)
    (var-set reminder-fee new-fee)
    (ok true)
  )
)

;; Get reminder fee
(define-read-only (get-reminder-fee)
  (var-get reminder-fee)
)

;; Utility function to check if reminders are due
(define-read-only (check-reminders-due (invoice-ids (list 50 uint)))
  (map check-single-reminder-due invoice-ids)
)

(define-private (check-single-reminder-due (invoice-id uint))
  (let (
    (invoice-opt (map-get? invoices { invoice-id: invoice-id }))
    (reminder-opt (map-get? payment-reminders { invoice-id: invoice-id }))
    (current-height (get-current-block-height))
  )
    (match invoice-opt
      invoice (match reminder-opt
        reminder {
          invoice-id: invoice-id,
          due-for-reminder: (and 
                             (is-eq (get status invoice) STATUS-PENDING)
                             (>= current-height (get next-reminder reminder))),
          next-reminder: (get next-reminder reminder),
          current-height: current-height
        }
        { invoice-id: invoice-id, due-for-reminder: false, next-reminder: u0, current-height: current-height }
      )
      { invoice-id: invoice-id, due-for-reminder: false, next-reminder: u0, current-height: current-height }
    )
  )
)