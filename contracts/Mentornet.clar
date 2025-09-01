(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u1))
(define-constant err-not-found (err u2))
(define-constant err-unauthorized (err u3))
(define-constant err-already-exists (err u4))
(define-constant err-insufficient-stake (err u5))
(define-constant err-invalid-params (err u6))
(define-constant err-session-active (err u7))
(define-constant err-session-not-active (err u8))
(define-constant err-rating-invalid (err u9))
(define-constant err-cannot-rate-self (err u10))

(define-constant min-mentor-stake u1000000)
(define-constant min-mentee-stake u500000)
(define-constant session-duration u1008)
(define-constant max-rating u5)
(define-constant slash-percentage u20)

(define-data-var next-session-id uint u1)
(define-data-var total-mentors uint u0)
(define-data-var total-mentees uint u0)
(define-data-var protocol-fee-rate uint u5)

(define-map mentors principal {
    stake: uint,
    expertise: (string-ascii 50),
    availability: bool,
    rating: uint,
    total-sessions: uint,
    joined-block: uint
})

(define-map mentees principal {
    stake: uint,
    seeking: (string-ascii 50),
    in-queue: bool,
    joined-block: uint
})

(define-map sessions uint {
    mentor: principal,
    mentee: principal,
    stake-total: uint,
    start-block: uint,
    end-block: uint,
    status: (string-ascii 20),
    mentor-rated: bool,
    mentee-rated: bool
})

(define-map ratings {session-id: uint, rater: principal} {
    rating: uint,
    feedback: (string-ascii 200)
})

(define-map user-ratings principal {
    total-rating: uint,
    rating-count: uint
})

(define-map queue-position principal uint)
(define-data-var queue-length uint u0)

(define-public (register-mentor (expertise (string-ascii 50)))
    (let (
        (sender tx-sender)
        (stake-amount min-mentor-stake)
    )
    (asserts! (>= (stx-get-balance sender) stake-amount) err-insufficient-stake)
    (asserts! (is-none (map-get? mentors sender)) err-already-exists)
    (asserts! (> (len expertise) u0) err-invalid-params)
    
    (try! (stx-transfer? stake-amount sender (as-contract tx-sender)))
    
    (map-set mentors sender {
        stake: stake-amount,
        expertise: expertise,
        availability: true,
        rating: u0,
        total-sessions: u0,
        joined-block: stacks-block-height
    })
    
    (var-set total-mentors (+ (var-get total-mentors) u1))
    (ok true)
))

(define-public (register-mentee (seeking (string-ascii 50)))
    (let (
        (sender tx-sender)
        (stake-amount min-mentee-stake)
    )
    (asserts! (>= (stx-get-balance sender) stake-amount) err-insufficient-stake)
    (asserts! (is-none (map-get? mentees sender)) err-already-exists)
    (asserts! (> (len seeking) u0) err-invalid-params)
    
    (try! (stx-transfer? stake-amount sender (as-contract tx-sender)))
    
    (map-set mentees sender {
        stake: stake-amount,
        seeking: seeking,
        in-queue: true,
        joined-block: stacks-block-height
    })
    
    (let ((position (+ (var-get queue-length) u1)))
        (map-set queue-position sender position)
        (var-set queue-length position)
    )
    
    (var-set total-mentees (+ (var-get total-mentees) u1))
    (ok true)
))

(define-public (create-session (mentee principal))
    (let (
        (mentor tx-sender)
        (session-id (var-get next-session-id))
        (mentor-data (unwrap! (map-get? mentors mentor) err-not-found))
        (mentee-data (unwrap! (map-get? mentees mentee) err-not-found))
        (total-stake (+ (get stake mentor-data) (get stake mentee-data)))
    )
    (asserts! (get availability mentor-data) err-unauthorized)
    (asserts! (get in-queue mentee-data) err-unauthorized)
    
    (map-set sessions session-id {
        mentor: mentor,
        mentee: mentee,
        stake-total: total-stake,
        start-block: stacks-block-height,
        end-block: (+ stacks-block-height session-duration),
        status: "active",
        mentor-rated: false,
        mentee-rated: false
    })
    
    (map-set mentors mentor (merge mentor-data {availability: false}))
    (map-set mentees mentee (merge mentee-data {in-queue: false}))
    
    (var-set next-session-id (+ session-id u1))
    (ok session-id)
))

(define-public (complete-session (session-id uint))
    (let (
        (sender tx-sender)
        (session-data (unwrap! (map-get? sessions session-id) err-not-found))
        (mentor (get mentor session-data))
        (mentee (get mentee session-data))
    )
    (asserts! (or (is-eq sender mentor) (is-eq sender mentee)) err-unauthorized)
    (asserts! (is-eq (get status session-data) "active") err-session-not-active)
    (asserts! (>= stacks-block-height (get end-block session-data)) err-session-active)
    
    (map-set sessions session-id (merge session-data {status: "completed"}))
    
    (let (
        (mentor-data (unwrap! (map-get? mentors mentor) err-not-found))
        (mentee-data (unwrap! (map-get? mentees mentee) err-not-found))
    )
        (map-set mentors mentor (merge mentor-data {
            availability: true,
            total-sessions: (+ (get total-sessions mentor-data) u1)
        }))
        
        (map-set mentees mentee (merge mentee-data {in-queue: true}))
    )
    
    (ok true)
))

(define-public (rate-session (session-id uint) (rating uint) (feedback (string-ascii 200)))
    (let (
        (sender tx-sender)
        (session-data (unwrap! (map-get? sessions session-id) err-not-found))
        (mentor (get mentor session-data))
        (mentee (get mentee session-data))
    )
    (asserts! (or (is-eq sender mentor) (is-eq sender mentee)) err-unauthorized)
    (asserts! (is-eq (get status session-data) "completed") err-session-not-active)
    (asserts! (<= rating max-rating) err-rating-invalid)
    (asserts! (> rating u0) err-rating-invalid)
    
    (let (
        (target (if (is-eq sender mentor) mentee mentor))
        (is-mentor-rating (is-eq sender mentor))
    )
        (asserts! (not (is-eq sender target)) err-cannot-rate-self)
        
        (map-set ratings {session-id: session-id, rater: sender} {
            rating: rating,
            feedback: feedback
        })
        
        (if is-mentor-rating
            (map-set sessions session-id (merge session-data {mentor-rated: true}))
            (map-set sessions session-id (merge session-data {mentee-rated: true}))
        )
        
        (let (
            (current-ratings (default-to {total-rating: u0, rating-count: u0} 
                            (map-get? user-ratings target)))
            (new-total (+ (get total-rating current-ratings) rating))
            (new-count (+ (get rating-count current-ratings) u1))
        )
            (map-set user-ratings target {
                total-rating: new-total,
                rating-count: new-count
            })
            
            (if (is-eq target mentor)
                (let ((mentor-data (unwrap! (map-get? mentors target) err-not-found)))
                    (map-set mentors target (merge mentor-data {
                        rating: (/ new-total new-count)
                    }))
                )
                true
            )
        )
    )
    (ok true)
))

(define-public (slash-stake (session-id uint) (violator principal))
    (let (
        (sender tx-sender)
        (session-data (unwrap! (map-get? sessions session-id) err-not-found))
        (mentor (get mentor session-data))
        (mentee (get mentee session-data))
    )
    (asserts! (is-eq sender contract-owner) err-owner-only)
    (asserts! (or (is-eq violator mentor) (is-eq violator mentee)) err-not-found)
    
    (if (is-eq violator mentor)
        (let ((mentor-data (unwrap! (map-get? mentors violator) err-not-found)))
            (let (
                (slash-amount (/ (* (get stake mentor-data) slash-percentage) u100))
                (new-stake (- (get stake mentor-data) slash-amount))
            )
                (map-set mentors violator (merge mentor-data {stake: new-stake}))
                (try! (as-contract (stx-transfer? slash-amount tx-sender contract-owner)))
            )
        )
        (let ((mentee-data (unwrap! (map-get? mentees violator) err-not-found)))
            (let (
                (slash-amount (/ (* (get stake mentee-data) slash-percentage) u100))
                (new-stake (- (get stake mentee-data) slash-amount))
            )
                (map-set mentees violator (merge mentee-data {stake: new-stake}))
                (try! (as-contract (stx-transfer? slash-amount tx-sender contract-owner)))
            )
        )
    )
    (ok true)
))

(define-public (withdraw-stake)
    (let (
        (sender tx-sender)
        (mentor-data (map-get? mentors sender))
        (mentee-data (map-get? mentees sender))
    )
    (if (is-some mentor-data)
        (let ((data (unwrap-panic mentor-data)))
            (asserts! (get availability data) err-session-active)
            (try! (as-contract (stx-transfer? (get stake data) tx-sender sender)))
            (map-delete mentors sender)
            (var-set total-mentors (- (var-get total-mentors) u1))
            (ok true)
        )
        (if (is-some mentee-data)
            (let ((data (unwrap-panic mentee-data)))
                (asserts! (get in-queue data) err-session-active)
                (try! (as-contract (stx-transfer? (get stake data) tx-sender sender)))
                (map-delete mentees sender)
                (var-set total-mentees (- (var-get total-mentees) u1))
                (ok true)
            )
            err-not-found
        )
    )
))

(define-read-only (get-mentor (mentor principal))
    (map-get? mentors mentor)
)

(define-read-only (get-mentee (mentee principal))
    (map-get? mentees mentee)
)

(define-read-only (get-session (session-id uint))
    (map-get? sessions session-id)
)

(define-read-only (get-rating (session-id uint) (rater principal))
    (map-get? ratings {session-id: session-id, rater: rater})
)

(define-read-only (get-user-rating (user principal))
    (map-get? user-ratings user)
)

(define-read-only (get-protocol-stats)
    {
        total-mentors: (var-get total-mentors),
        total-mentees: (var-get total-mentees),
        queue-length: (var-get queue-length),
        next-session-id: (var-get next-session-id)
    }
)

(define-read-only (calculate-average-rating (user principal))
    (match (map-get? user-ratings user)
        user-rating (if (> (get rating-count user-rating) u0)
                       (some (/ (get total-rating user-rating) (get rating-count user-rating)))
                       none)
        none
    )
)
