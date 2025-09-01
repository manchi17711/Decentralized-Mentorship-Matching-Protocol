;; Mentorship Milestone Tracker Contract
;; Enables structured goal setting and achievement tracking between mentors and mentees

;; Error codes
(define-constant ERR-UNAUTHORIZED (err u401))
(define-constant ERR-NOT-FOUND (err u404))
(define-constant ERR-INVALID-PARAMS (err u400))
(define-constant ERR-MILESTONE-COMPLETED (err u405))
(define-constant ERR-INSUFFICIENT-FUNDS (err u402))
(define-constant ERR-INVALID-SESSION (err u406))
(define-constant ERR-ALREADY-EXISTS (err u407))

;; Constants
(define-constant MILESTONE-REWARD u50000) ;; 0.05 STX per milestone
(define-constant MAX-MILESTONES-PER-PLAN u10)
(define-constant ACHIEVEMENT-BONUS u100000) ;; 0.1 STX bonus for plan completion
(define-constant MIN-MILESTONE-DURATION u144) ;; ~1 day in blocks

;; Data variables
(define-data-var next-plan-id uint u1)
(define-data-var next-milestone-id uint u1)
(define-data-var total-rewards-distributed uint u0)
(define-data-var contract-owner principal tx-sender)

;; Learning plans created collaboratively by mentors and mentees
(define-map learning-plans uint
    {
        session-id: uint,
        mentor: principal,
        mentee: principal,
        plan-title: (string-utf8 100),
        plan-description: (string-utf8 300),
        total-milestones: uint,
        completed-milestones: uint,
        created-block: uint,
        target-completion-blocks: uint,
        is-active: bool,
        completion-reward-claimed: bool
    }
)

;; Individual milestones within learning plans
(define-map milestones uint
    {
        plan-id: uint,
        milestone-title: (string-utf8 80),
        milestone-description: (string-utf8 200),
        success-criteria: (string-utf8 150),
        target-completion-block: uint,
        is-completed: bool,
        completed-block: (optional uint),
        evidence-url: (optional (string-utf8 100)),
        mentor-approved: bool,
        reward-claimed: bool
    }
)

;; Progress updates and evidence submissions
(define-map milestone-progress 
    { milestone-id: uint, update-id: uint }
    {
        submitter: principal,
        progress-notes: (string-utf8 250),
        evidence-description: (string-utf8 150),
        submitted-block: uint,
        progress-percentage: uint
    }
)

(define-data-var next-progress-id uint u1)

;; Achievement badges earned by mentees
(define-map achievements 
    { mentee: principal, achievement-type: (string-utf8 30) }
    {
        earned-block: uint,
        related-plan-id: uint,
        badge-level: uint,
        reward-amount: uint
    }
)

;; Plan-to-milestone mappings for efficient queries
(define-map plan-milestones 
    { plan-id: uint, milestone-index: uint }
    uint
)

;; Create a structured learning plan with milestones


;; Helper function to create milestones for a plan
(define-private (create-plan-milestones 
    (plan-id uint)
    (titles (list 10 (string-utf8 80)))
    (descriptions (list 10 (string-utf8 200)))
    (total-target-blocks uint))
    (let
        ((milestone-duration (/ total-target-blocks (len titles)))
         (milestone-count (len titles)))
        (begin
            ;; Create milestones using fold to iterate through titles
            (fold create-milestone-from-lists
                (list u0 u1 u2 u3 u4 u5 u6 u7 u8 u9)
                { plan-id: plan-id, titles: titles, descriptions: descriptions, 
                  duration: milestone-duration, created: u0 })
            (ok true)
        )
    )
)

;; Create milestone from list iteration
(define-private (create-milestone-from-lists 
    (index uint)
    (data { plan-id: uint, titles: (list 10 (string-utf8 80)), descriptions: (list 10 (string-utf8 200)), duration: uint, created: uint }))
    (if (< index (len (get titles data)))
        (let
            ((milestone-id (var-get next-milestone-id))
             (title (default-to u"Milestone" (element-at (get titles data) index)))
             (description (default-to u"Description" (element-at (get descriptions data) index)))
             (target-block (+ stacks-block-height (* (+ index u1) (get duration data)))))
            (map-set milestones milestone-id
                {
                    plan-id: (get plan-id data),
                    milestone-title: title,
                    milestone-description: description,
                    success-criteria: u"To be defined by mentor",
                    target-completion-block: target-block,
                    is-completed: false,
                    completed-block: none,
                    evidence-url: none,
                    mentor-approved: false,
                    reward-claimed: false
                })
            (var-set next-milestone-id (+ milestone-id u1))
            (merge data { created: (+ (get created data) u1) })
        )
        data
    )
)

;; Submit progress update for a milestone
(define-public (submit-milestone-progress
    (milestone-id uint)
    (progress-notes (string-utf8 250))
    (evidence-description (string-utf8 150))
    (progress-percentage uint))
    (let
        ((submitter tx-sender)
         (milestone-data (unwrap! (map-get? milestones milestone-id) ERR-NOT-FOUND))
         (plan-data (unwrap! (map-get? learning-plans (get plan-id milestone-data)) ERR-NOT-FOUND))
         (progress-id (var-get next-progress-id)))
        
        ;; Validate submitter is the mentee
        (asserts! (is-eq submitter (get mentee plan-data)) ERR-UNAUTHORIZED)
        
        ;; Validate milestone is not completed
        (asserts! (not (get is-completed milestone-data)) ERR-MILESTONE-COMPLETED)
        
        ;; Validate progress percentage
        (asserts! (<= progress-percentage u100) ERR-INVALID-PARAMS)
        (asserts! (> (len progress-notes) u5) ERR-INVALID-PARAMS)
        
        ;; Record progress update
        (map-set milestone-progress 
            { milestone-id: milestone-id, update-id: progress-id }
            {
                submitter: submitter,
                progress-notes: progress-notes,
                evidence-description: evidence-description,
                submitted-block: stacks-block-height,
                progress-percentage: progress-percentage
            })
        
        (var-set next-progress-id (+ progress-id u1))
        (ok progress-id)
    )
)

;; Mentor approves milestone completion
(define-public (approve-milestone-completion
    (milestone-id uint)
    (evidence-url (string-utf8 100)))
    (let
        ((mentor tx-sender)
         (milestone-data (unwrap! (map-get? milestones milestone-id) ERR-NOT-FOUND))
         (plan-data (unwrap! (map-get? learning-plans (get plan-id milestone-data)) ERR-NOT-FOUND)))
        
        ;; Validate mentor authorization
        (asserts! (is-eq mentor (get mentor plan-data)) ERR-UNAUTHORIZED)
        
        ;; Validate milestone is not already completed
        (asserts! (not (get is-completed milestone-data)) ERR-MILESTONE-COMPLETED)
        
        ;; Mark milestone as completed
        (map-set milestones milestone-id
            (merge milestone-data {
                is-completed: true,
                completed-block: (some stacks-block-height),
                evidence-url: (some evidence-url),
                mentor-approved: true
            }))
        
        ;; Update plan completion count
        (let ((updated-plan (merge plan-data { 
                completed-milestones: (+ (get completed-milestones plan-data) u1) })))
            (map-set learning-plans (get plan-id milestone-data) updated-plan)
            
            ;; Check if plan is fully completed
            (if (is-eq (get completed-milestones updated-plan) (get total-milestones updated-plan))
                (begin
                    (map-set learning-plans (get plan-id milestone-data) 
                        (merge updated-plan { is-active: false }))
                    ;; Award completion achievement
                    (try! (award-completion-achievement (get mentee plan-data) (get plan-id milestone-data)))
                )
                true
            )
        )
        
        ;; Distribute milestone reward to mentee
        (try! (distribute-milestone-reward (get mentee plan-data)))
        
        (ok true)
    )
)

;; Distribute milestone completion reward
(define-private (distribute-milestone-reward (mentee principal))
    (begin
        (try! (as-contract (stx-transfer? MILESTONE-REWARD tx-sender mentee)))
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) MILESTONE-REWARD))
        (ok true)
    )
)

;; Award achievement badge for plan completion
(define-private (award-completion-achievement (mentee principal) (plan-id uint))
    (begin
        (map-set achievements 
            { mentee: mentee, achievement-type: u"plan-completion" }
            {
                earned-block: stacks-block-height,
                related-plan-id: plan-id,
                badge-level: u1,
                reward-amount: ACHIEVEMENT-BONUS
            })
        (try! (as-contract (stx-transfer? ACHIEVEMENT-BONUS tx-sender mentee)))
        (var-set total-rewards-distributed (+ (var-get total-rewards-distributed) ACHIEVEMENT-BONUS))
        (ok true)
    )
)

;; Claim milestone reward (if not auto-distributed)
(define-public (claim-milestone-reward (milestone-id uint))
    (let
        ((mentee tx-sender)
         (milestone-data (unwrap! (map-get? milestones milestone-id) ERR-NOT-FOUND))
         (plan-data (unwrap! (map-get? learning-plans (get plan-id milestone-data)) ERR-NOT-FOUND)))
        
        ;; Validate claimer is the mentee
        (asserts! (is-eq mentee (get mentee plan-data)) ERR-UNAUTHORIZED)
        
        ;; Validate milestone is completed and approved
        (asserts! (get is-completed milestone-data) ERR-INVALID-PARAMS)
        (asserts! (get mentor-approved milestone-data) ERR-INVALID-PARAMS)
        (asserts! (not (get reward-claimed milestone-data)) ERR-ALREADY-EXISTS)
        
        ;; Mark reward as claimed
        (map-set milestones milestone-id (merge milestone-data { reward-claimed: true }))
        
        ;; Distribute reward
        (try! (distribute-milestone-reward mentee))
        
        (ok MILESTONE-REWARD)
    )
)

;; Read-only functions

;; Get learning plan details
(define-read-only (get-learning-plan (plan-id uint))
    (map-get? learning-plans plan-id)
)

;; Get milestone details
(define-read-only (get-milestone (milestone-id uint))
    (map-get? milestones milestone-id)
)

;; Get progress update for a milestone
(define-read-only (get-milestone-progress (milestone-id uint) (update-id uint))
    (map-get? milestone-progress { milestone-id: milestone-id, update-id: update-id })
)

;; Get user achievements
(define-read-only (get-user-achievements (mentee principal) (achievement-type (string-utf8 30)))
    (map-get? achievements { mentee: mentee, achievement-type: achievement-type })
)

;; Get plans for a mentee
(define-read-only (get-mentee-active-plans (mentee principal))
    (ok {
        mentee: mentee,
        total-plans: (var-get next-plan-id),
        current-block: stacks-block-height
    })
)

;; Get mentor's created plans count
(define-read-only (get-mentor-plan-stats (mentor principal))
    (ok {
        mentor: mentor,
        total-plans-created: (var-get next-plan-id),
        total-milestones: (var-get next-milestone-id)
    })
)

;; Get overall system statistics
(define-read-only (get-system-stats)
    {
        total-plans: (- (var-get next-plan-id) u1),
        total-milestones: (- (var-get next-milestone-id) u1),
        total-rewards-distributed: (var-get total-rewards-distributed),
        milestone-reward-amount: MILESTONE-REWARD,
        achievement-bonus: ACHIEVEMENT-BONUS
    }
)
