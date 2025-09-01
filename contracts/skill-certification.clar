;; Skill Certification Contract
;; Allows mentors to create skill challenges and certify mentees

(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u1))
(define-constant err-not-found (err u2))
(define-constant err-unauthorized (err u3))
(define-constant err-already-exists (err u4))
(define-constant err-insufficient-stake (err u5))
(define-constant err-invalid-params (err u6))
(define-constant err-challenge-active (err u7))
(define-constant err-challenge-not-active (err u8))
(define-constant err-submission-expired (err u9))
(define-constant err-already-certified (err u10))
(define-constant err-insufficient-rating (err u11))

(define-constant min-mentor-rating u4)
(define-constant certification-fee u100000)
(define-constant challenge-duration u4032)
(define-constant min-stake-certification u250000)

(define-data-var next-challenge-id uint u1)
(define-data-var next-certification-id uint u1)
(define-data-var total-challenges uint u0)
(define-data-var total-certifications uint u0)

;; Map to store skill challenges created by mentors
(define-map skill-challenges uint {
    creator: principal,
    skill-name: (string-ascii 30),
    description: (string-ascii 200),
    requirements: (string-ascii 300),
    verification-criteria: (string-ascii 250),
    difficulty-level: uint,
    created-block: uint,
    is-active: bool,
    total-submissions: uint,
    total-certified: uint,
    stake-required: uint
})

;; Map to store challenge submissions by mentees
(define-map challenge-submissions {challenge-id: uint, submitter: principal} {
    submission-text: (string-ascii 500),
    submission-url: (string-ascii 100),
    submitted-block: uint,
    status: (string-ascii 20),
    reviewer: (optional principal),
    review-notes: (string-ascii 300)
})

;; Map to store earned certifications
(define-map certifications uint {
    challenge-id: uint,
    holder: principal,
    issued-by: principal,
    issued-block: uint,
    skill-name: (string-ascii 30),
    verification-hash: (buff 32)
})

;; Map to track user certification counts by skill
(define-map user-skill-count {user: principal, skill: (string-ascii 30)} uint)

;; Map to store challenge reviewers (mentors who can review submissions)
(define-map authorized-reviewers {challenge-id: uint, reviewer: principal} bool)

;; Map to track mentor certification creation limits
(define-map mentor-challenge-count principal uint)

(define-public (create-skill-challenge 
    (skill-name (string-ascii 30))
    (description (string-ascii 200))
    (requirements (string-ascii 300))
    (verification-criteria (string-ascii 250))
    (difficulty-level uint)
    (stake-required uint))
    (let (
        (creator tx-sender)
        (challenge-id (var-get next-challenge-id))
    )
    ;; Validate inputs
    (asserts! (> (len skill-name) u0) err-invalid-params)
    (asserts! (> (len description) u10) err-invalid-params)
    (asserts! (> (len requirements) u20) err-invalid-params)
    (asserts! (> (len verification-criteria) u15) err-invalid-params)
    (asserts! (and (<= difficulty-level u5) (> difficulty-level u0)) err-invalid-params)
    (asserts! (>= stake-required min-stake-certification) err-invalid-params)
    
    ;; Check if creator is a qualified mentor
    (let ((mentor-rating (get-mentor-average-rating creator)))
        (asserts! (>= mentor-rating min-mentor-rating) err-insufficient-rating)
    )
    
    ;; Create the challenge
    (map-set skill-challenges challenge-id {
        creator: creator,
        skill-name: skill-name,
        description: description,
        requirements: requirements,
        verification-criteria: verification-criteria,
        difficulty-level: difficulty-level,
        created-block: stacks-block-height,
        is-active: true,
        total-submissions: u0,
        total-certified: u0,
        stake-required: stake-required
    })
    
    ;; Set creator as authorized reviewer
    (map-set authorized-reviewers {challenge-id: challenge-id, reviewer: creator} true)
    
    ;; Update challenge count for mentor
    (let ((current-count (default-to u0 (map-get? mentor-challenge-count creator))))
        (map-set mentor-challenge-count creator (+ current-count u1))
    )
    
    (var-set next-challenge-id (+ challenge-id u1))
    (var-set total-challenges (+ (var-get total-challenges) u1))
    (ok challenge-id)
))

(define-public (submit-for-certification 
    (challenge-id uint)
    (submission-text (string-ascii 500))
    (submission-url (string-ascii 100)))
    (let (
        (submitter tx-sender)
        (challenge-data (unwrap! (map-get? skill-challenges challenge-id) err-not-found))
        (stake-amount (get stake-required challenge-data))
    )
    ;; Validate challenge is active
    (asserts! (get is-active challenge-data) err-challenge-not-active)
    
    ;; Validate submission inputs
    (asserts! (> (len submission-text) u10) err-invalid-params)
    
    ;; Check if already submitted
    (asserts! (is-none (map-get? challenge-submissions {challenge-id: challenge-id, submitter: submitter})) 
              err-already-exists)
    
    ;; Validate stake
    (asserts! (>= (stx-get-balance submitter) stake-amount) err-insufficient-stake)
    
    ;; Transfer stake to contract
    (try! (stx-transfer? stake-amount submitter (as-contract tx-sender)))
    
    ;; Create submission
    (map-set challenge-submissions {challenge-id: challenge-id, submitter: submitter} {
        submission-text: submission-text,
        submission-url: submission-url,
        submitted-block: stacks-block-height,
        status: "pending",
        reviewer: none,
        review-notes: ""
    })
    
    ;; Update challenge stats
    (map-set skill-challenges challenge-id 
        (merge challenge-data {total-submissions: (+ (get total-submissions challenge-data) u1)}))
    
    (ok true)
))

(define-public (review-submission 
    (challenge-id uint)
    (submitter principal)
    (approved bool)
    (review-notes (string-ascii 300)))
    (let (
        (reviewer tx-sender)
        (challenge-data (unwrap! (map-get? skill-challenges challenge-id) err-not-found))
        (submission-data (unwrap! (map-get? challenge-submissions {challenge-id: challenge-id, submitter: submitter}) err-not-found))
    )
    ;; Check reviewer authorization
    (asserts! (default-to false (map-get? authorized-reviewers {challenge-id: challenge-id, reviewer: reviewer})) 
              err-unauthorized)
    
    ;; Check submission is pending
    (asserts! (is-eq (get status submission-data) "pending") err-invalid-params)
    
    ;; Check submission hasn't expired
    (asserts! (<= (- stacks-block-height (get submitted-block submission-data)) challenge-duration) 
              err-submission-expired)
    
    ;; Update submission status
    (let ((new-status (if approved "approved" "rejected")))
        (map-set challenge-submissions {challenge-id: challenge-id, submitter: submitter}
            (merge submission-data {
                status: new-status,
                reviewer: (some reviewer),
                review-notes: review-notes
            }))
        
        ;; If approved, issue certification
        (if approved
            (begin
                (let ((cert-id (var-get next-certification-id))
                      (verification-hash (sha256 (concat 
                          (concat (unwrap-panic (to-consensus-buff? challenge-id)) 
                                  (unwrap-panic (to-consensus-buff? submitter)))
                          (unwrap-panic (to-consensus-buff? stacks-block-height))))))
                    
                    ;; Create certification
                    (map-set certifications cert-id {
                        challenge-id: challenge-id,
                        holder: submitter,
                        issued-by: reviewer,
                        issued-block: stacks-block-height,
                        skill-name: (get skill-name challenge-data),
                        verification-hash: verification-hash
                    })
                    
                    ;; Update skill count for user
                    (let ((current-skill-count (default-to u0 
                            (map-get? user-skill-count {user: submitter, skill: (get skill-name challenge-data)}))))
                        (map-set user-skill-count {user: submitter, skill: (get skill-name challenge-data)} 
                                (+ current-skill-count u1))
                    )
                    
                    ;; Update challenge stats
                    (map-set skill-challenges challenge-id 
                        (merge challenge-data {total-certified: (+ (get total-certified challenge-data) u1)}))
                    
                    ;; Return stake to submitter
                    (try! (as-contract (stx-transfer? (get stake-required challenge-data) tx-sender submitter)))
                    
                    ;; Increment certification counter
                    (var-set next-certification-id (+ cert-id u1))
                    (var-set total-certifications (+ (var-get total-certifications) u1))
                )
            )
            ;; If rejected, forfeit stake to challenge creator
            (try! (as-contract (stx-transfer? (get stake-required challenge-data) tx-sender (get creator challenge-data))))
        )
    )
    (ok approved)
))

(define-public (add-authorized-reviewer (challenge-id uint) (reviewer principal))
    (let (
        (challenge-data (unwrap! (map-get? skill-challenges challenge-id) err-not-found))
        (sender tx-sender)
    )
    ;; Only challenge creator can add reviewers
    (asserts! (is-eq sender (get creator challenge-data)) err-unauthorized)
    
    ;; Check reviewer is qualified mentor
    (let ((reviewer-rating (get-mentor-average-rating reviewer)))
        (asserts! (>= reviewer-rating min-mentor-rating) err-insufficient-rating)
    )
    
    (map-set authorized-reviewers {challenge-id: challenge-id, reviewer: reviewer} true)
    (ok true)
))

(define-public (deactivate-challenge (challenge-id uint))
    (let (
        (challenge-data (unwrap! (map-get? skill-challenges challenge-id) err-not-found))
        (sender tx-sender)
    )
    ;; Only creator or contract owner can deactivate
    (asserts! (or (is-eq sender (get creator challenge-data)) (is-eq sender contract-owner)) err-unauthorized)
    
    (map-set skill-challenges challenge-id (merge challenge-data {is-active: false}))
    (ok true)
))

(define-public (update-certification-fee (new-fee uint))
    (begin
        (asserts! (is-eq tx-sender contract-owner) err-owner-only)
        ;; This would require a data-var for certification-fee if implemented
        (ok true)
    )
)

;; Helper function to get mentor rating from main contract
(define-private (get-mentor-average-rating (mentor principal))
    (default-to u0 (contract-call? .Mentornet calculate-average-rating mentor))
)

;; Read-only functions
(define-read-only (get-challenge (challenge-id uint))
    (map-get? skill-challenges challenge-id)
)

(define-read-only (get-submission (challenge-id uint) (submitter principal))
    (map-get? challenge-submissions {challenge-id: challenge-id, submitter: submitter})
)

(define-read-only (get-certification (cert-id uint))
    (map-get? certifications cert-id)
)

(define-read-only (get-user-skill-certifications (user principal) (skill (string-ascii 30)))
    (default-to u0 (map-get? user-skill-count {user: user, skill: skill}))
)

(define-read-only (is-authorized-reviewer (challenge-id uint) (reviewer principal))
    (default-to false (map-get? authorized-reviewers {challenge-id: challenge-id, reviewer: reviewer}))
)

(define-read-only (get-challenges-by-creator (creator principal))
    (default-to u0 (map-get? mentor-challenge-count creator))
)

(define-read-only (get-certification-stats)
    {
        total-challenges: (var-get total-challenges),
        total-certifications: (var-get total-certifications),
        next-challenge-id: (var-get next-challenge-id),
        next-certification-id: (var-get next-certification-id)
    }
)

(define-read-only (verify-certification (cert-id uint))
    (match (map-get? certifications cert-id)
        cert-data (let (
            (expected-hash (sha256 (concat 
                (concat (unwrap-panic (to-consensus-buff? (get challenge-id cert-data))) 
                        (unwrap-panic (to-consensus-buff? (get holder cert-data))))
                (unwrap-panic (to-consensus-buff? (get issued-block cert-data))))))
        )
        {
            is-valid: (is-eq expected-hash (get verification-hash cert-data)),
            certification: (some cert-data)
        })
        {is-valid: false, certification: none}
    )
)

(define-read-only (get-active-challenges)
    (filter get-active-challenge-filter (list 
        u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19 u20
        u21 u22 u23 u24 u25 u26 u27 u28 u29 u30 u31 u32 u33 u34 u35 u36 u37 u38 u39 u40
        u41 u42 u43 u44 u45 u46 u47 u48 u49 u50
    ))
)

(define-private (get-active-challenge-filter (challenge-id uint))
    (match (map-get? skill-challenges challenge-id)
        challenge-data (get is-active challenge-data)
        false
    )
)

(define-read-only (get-user-certifications-count (user principal))
    (fold check-user-certifications (list 
        u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19 u20
        u21 u22 u23 u24 u25 u26 u27 u28 u29 u30 u31 u32 u33 u34 u35 u36 u37 u38 u39 u40
        u41 u42 u43 u44 u45 u46 u47 u48 u49 u50 u51 u52 u53 u54 u55 u56 u57 u58 u59 u60
        u61 u62 u63 u64 u65 u66 u67 u68 u69 u70 u71 u72 u73 u74 u75 u76 u77 u78 u79 u80
        u81 u82 u83 u84 u85 u86 u87 u88 u89 u90 u91 u92 u93 u94 u95 u96 u97 u98 u99 u100
    ) {user: user, count: u0})
)

(define-private (check-user-certifications (cert-id uint) (acc {user: principal, count: uint}))
    (let ((user (get user acc)))
        (match (map-get? certifications cert-id)
            cert-data (if (is-eq (get holder cert-data) user)
                        {user: user, count: (+ (get count acc) u1)}
                        acc)
            acc
        )
    )
)

(define-read-only (get-pending-submissions-count (challenge-id uint))
    (match (map-get? skill-challenges challenge-id)
        challenge-data (get count (fold count-pending-submissions (list 
            u1 u2 u3 u4 u5 u6 u7 u8 u9 u10 u11 u12 u13 u14 u15 u16 u17 u18 u19 u20
        ) {challenge-id: challenge-id, count: u0}))
        u0
    )
)

(define-private (count-pending-submissions (index uint) (acc {challenge-id: uint, count: uint}))
    ;; Simplified counting function - in practice would iterate through actual submissions
    acc
)
