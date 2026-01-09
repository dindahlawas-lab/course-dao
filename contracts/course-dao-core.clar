;; CourseDAO - Blockchain Curriculum DAO Core Contract
;; A decentralized platform for community-driven course management and governance

;; Constants
(define-constant contract-owner tx-sender)
(define-constant err-owner-only (err u100))
(define-constant err-not-found (err u101))
(define-constant err-unauthorized (err u102))
(define-constant err-already-exists (err u103))
(define-constant err-invalid-input (err u104))
(define-constant err-insufficient-balance (err u105))
(define-constant err-voting-ended (err u106))
(define-constant err-voting-active (err u107))
(define-constant err-already-voted (err u108))
(define-constant err-not-instructor (err u109))
(define-constant err-already-enrolled (err u110))
(define-constant err-not-enrolled (err u111))
(define-constant err-course-not-active (err u112))
(define-constant err-insufficient-tokens (err u113))
(define-constant err-proposal-not-passed (err u114))

;; Governance parameters
(define-constant proposal-threshold u1000) ;; Minimum tokens to create proposal
(define-constant voting-period u1440) ;; ~10 days in blocks
(define-constant quorum-percentage u20) ;; 20% participation required
(define-constant approval-threshold u51) ;; 51% approval required

;; Data Variables
(define-data-var course-id-nonce uint u0)
(define-data-var proposal-id-nonce uint u0)
(define-data-var total-supply uint u1000000)
(define-data-var contract-paused bool false)

;; Data Maps

;; Course storage
(define-map courses
  uint
  {
    title: (string-ascii 100),
    description: (string-ascii 500),
    instructor: principal,
    content-hash: (string-ascii 64),
    created-at: uint,
    updated-at: uint,
    version: uint,
    active: bool,
    enrollment-count: uint,
    completion-count: uint
  }
)

;; Proposal storage
(define-map proposals
  uint
  {
    proposal-type: (string-ascii 20),
    proposer: principal,
    course-id: uint,
    title: (string-ascii 100),
    description: (string-ascii 500),
    content-hash: (string-ascii 64),
    created-at: uint,
    end-block: uint,
    executed: bool,
    yes-votes: uint,
    no-votes: uint,
    total-voters: uint
  }
)

;; Vote tracking
(define-map votes
  { proposal-id: uint, voter: principal }
  { vote: bool, weight: uint }
)

;; Instructor registry
(define-map instructors
  principal
  {
    registered-at: uint,
    verified: bool,
    reputation: uint,
    courses-created: uint,
    total-students: uint
  }
)

;; Student enrollments
(define-map enrollments
  { student: principal, course-id: uint }
  {
    enrolled-at: uint,
    completed: bool,
    completed-at: uint,
    progress: uint
  }
)

;; DAO token balances
(define-map balances
  principal
  uint
)

;; Student progress tracking
(define-map student-stats
  principal
  {
    courses-enrolled: uint,
    courses-completed: uint,
    reputation: uint
  }
)

;; Treasury tracking
(define-map treasury-records
  uint
  {
    amount: uint,
    action: (string-ascii 20),
    timestamp: uint,
    initiated-by: principal
  }
)

(define-data-var treasury-nonce uint u0)

;; Read-only functions

(define-read-only (get-course (course-id uint))
  (map-get? courses course-id)
)

(define-read-only (get-proposal (proposal-id uint))
  (map-get? proposals proposal-id)
)

(define-read-only (get-instructor (instructor principal))
  (map-get? instructors instructor)
)

(define-read-only (get-enrollment (student principal) (course-id uint))
  (map-get? enrollments { student: student, course-id: course-id })
)

(define-read-only (get-balance (account principal))
  (default-to u0 (map-get? balances account))
)

(define-read-only (get-vote (proposal-id uint) (voter principal))
  (map-get? votes { proposal-id: proposal-id, voter: voter })
)

(define-read-only (get-student-stats (student principal))
  (map-get? student-stats student)
)

(define-read-only (get-total-supply)
  (ok (var-get total-supply))
)

(define-read-only (is-contract-paused)
  (ok (var-get contract-paused))
)

(define-read-only (get-course-count)
  (ok (var-get course-id-nonce))
)

(define-read-only (get-proposal-count)
  (ok (var-get proposal-id-nonce))
)

(define-read-only (is-instructor (account principal))
  (match (map-get? instructors account)
    instructor (ok (get verified instructor))
    (ok false)
  )
)

(define-read-only (calculate-voting-power (account principal))
  (ok (get-balance account))
)

(define-read-only (get-proposal-status (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
    (let
      (
        (total-votes (+ (get yes-votes proposal) (get no-votes proposal)))
        (total-supply-val (var-get total-supply))
        (quorum-required (/ (* total-supply-val quorum-percentage) u100))
        (approval-required (/ (* total-votes approval-threshold) u100))
      )
      (ok {
        passed: (and 
          (>= total-votes quorum-required)
          (>= (get yes-votes proposal) approval-required)
        ),
        end-block: (get end-block proposal),
        yes-votes: (get yes-votes proposal),
        no-votes: (get no-votes proposal),
        quorum-met: (>= total-votes quorum-required)
      })
    )
    err-not-found
  )
)

;; Public functions

;; Initialize DAO tokens for an account
(define-public (initialize-balance (amount uint))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (map-set balances tx-sender amount)
    (ok true)
  )
)

;; Transfer DAO tokens
(define-public (transfer (amount uint) (recipient principal))
  (let
    (
      (sender-balance (get-balance tx-sender))
    )
    (asserts! (>= sender-balance amount) err-insufficient-balance)
    (map-set balances tx-sender (- sender-balance amount))
    (map-set balances recipient (+ (get-balance recipient) amount))
    (ok true)
  )
)

;; Register as an instructor
(define-public (register-instructor)
  (begin
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (is-none (map-get? instructors tx-sender)) err-already-exists)
    (map-set instructors tx-sender {
      registered-at: stacks-block-height,
      verified: false,
      reputation: u0,
      courses-created: u0,
      total-students: u0
    })
    (ok true)
  )
)

;; Verify an instructor (owner only)
(define-public (verify-instructor (instructor principal))
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (match (map-get? instructors instructor)
      instructor-data
      (begin
        (map-set instructors instructor (merge instructor-data { verified: true }))
        (ok true)
      )
      err-not-found
    )
  )
)

;; Create a proposal for a new course
(define-public (create-course-proposal 
  (title (string-ascii 100))
  (description (string-ascii 500))
  (content-hash (string-ascii 64))
)
  (let
    (
      (proposer-balance (get-balance tx-sender))
      (proposal-id (var-get proposal-id-nonce))
    )
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (>= proposer-balance proposal-threshold) err-insufficient-tokens)
    (asserts! (is-some (map-get? instructors tx-sender)) err-not-instructor)
    
    (map-set proposals proposal-id {
      proposal-type: "new-course",
      proposer: tx-sender,
      course-id: u0,
      title: title,
      description: description,
      content-hash: content-hash,
      created-at: stacks-block-height,
      end-block: (+ stacks-block-height voting-period),
      executed: false,
      yes-votes: u0,
      no-votes: u0,
      total-voters: u0
    })
    
    (var-set proposal-id-nonce (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Create a proposal to update an existing course
(define-public (create-update-proposal
  (course-id uint)
  (new-title (string-ascii 100))
  (new-description (string-ascii 500))
  (new-content-hash (string-ascii 64))
)
  (let
    (
      (proposer-balance (get-balance tx-sender))
      (proposal-id (var-get proposal-id-nonce))
    )
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (>= proposer-balance proposal-threshold) err-insufficient-tokens)
    (asserts! (is-some (map-get? courses course-id)) err-not-found)
    
    (map-set proposals proposal-id {
      proposal-type: "update-course",
      proposer: tx-sender,
      course-id: course-id,
      title: new-title,
      description: new-description,
      content-hash: new-content-hash,
      created-at: stacks-block-height,
      end-block: (+ stacks-block-height voting-period),
      executed: false,
      yes-votes: u0,
      no-votes: u0,
      total-voters: u0
    })
    
    (var-set proposal-id-nonce (+ proposal-id u1))
    (ok proposal-id)
  )
)

;; Vote on a proposal
(define-public (vote-on-proposal (proposal-id uint) (vote-yes bool))
  (let
    (
      (voter-balance (get-balance tx-sender))
    )
    (asserts! (not (var-get contract-paused)) err-unauthorized)
    (asserts! (> voter-balance u0) err-insufficient-tokens)
    (asserts! (is-none (map-get? votes { proposal-id: proposal-id, voter: tx-sender })) err-already-voted)
    
    (match (map-get? proposals proposal-id)
      proposal
      (begin
        (asserts! (< stacks-block-height (get end-block proposal)) err-voting-ended)
        
        (map-set votes 
          { proposal-id: proposal-id, voter: tx-sender }
          { vote: vote-yes, weight: voter-balance }
        )
        
        (map-set proposals proposal-id
          (merge proposal {
            yes-votes: (if vote-yes (+ (get yes-votes proposal) voter-balance) (get yes-votes proposal)),
            no-votes: (if vote-yes (get no-votes proposal) (+ (get no-votes proposal) voter-balance)),
            total-voters: (+ (get total-voters proposal) u1)
          })
        )
        
        (ok true)
      )
      err-not-found
    )
  )
)

;; Execute a passed proposal
(define-public (execute-proposal (proposal-id uint))
  (match (map-get? proposals proposal-id)
    proposal
    (let
      (
        (total-votes (+ (get yes-votes proposal) (get no-votes proposal)))
        (total-supply-val (var-get total-supply))
        (quorum-required (/ (* total-supply-val quorum-percentage) u100))
        (approval-required (/ (* total-votes approval-threshold) u100))
        (course-id (var-get course-id-nonce))
      )
      (asserts! (not (var-get contract-paused)) err-unauthorized)
      (asserts! (>= stacks-block-height (get end-block proposal)) err-voting-active)
      (asserts! (not (get executed proposal)) err-already-exists)
      (asserts! (>= total-votes quorum-required) err-proposal-not-passed)
      (asserts! (>= (get yes-votes proposal) approval-required) err-proposal-not-passed)
      
      (if (is-eq (get proposal-type proposal) "new-course")
        (begin
          (map-set courses course-id {
            title: (get title proposal),
            description: (get description proposal),
            instructor: (get proposer proposal),
            content-hash: (get content-hash proposal),
            created-at: stacks-block-height,
            updated-at: stacks-block-height,
            version: u1,
            active: true,
            enrollment-count: u0,
            completion-count: u0
          })
          (var-set course-id-nonce (+ course-id u1))
          
          ;; Update instructor stats
          (match (map-get? instructors (get proposer proposal))
            instructor-data
            (map-set instructors (get proposer proposal)
              (merge instructor-data { courses-created: (+ (get courses-created instructor-data) u1) })
            )
            false
          )
        )
        (begin
          ;; Update existing course
          (match (map-get? courses (get course-id proposal))
            course-data
            (map-set courses (get course-id proposal)
              (merge course-data {
                title: (get title proposal),
                description: (get description proposal),
                content-hash: (get content-hash proposal),
                updated-at: stacks-block-height,
                version: (+ (get version course-data) u1)
              })
            )
            false
          )
        )
      )
      
      (map-set proposals proposal-id (merge proposal { executed: true }))
      (ok true)
    )
    err-not-found
  )
)

;; Enroll in a course
(define-public (enroll-in-course (course-id uint))
  (match (map-get? courses course-id)
    course
    (begin
      (asserts! (not (var-get contract-paused)) err-unauthorized)
      (asserts! (get active course) err-course-not-active)
      (asserts! (is-none (map-get? enrollments { student: tx-sender, course-id: course-id })) err-already-enrolled)
      
      (map-set enrollments
        { student: tx-sender, course-id: course-id }
        {
          enrolled-at: stacks-block-height,
          completed: false,
          completed-at: u0,
          progress: u0
        }
      )
      
      ;; Update course enrollment count
      (map-set courses course-id
        (merge course { enrollment-count: (+ (get enrollment-count course) u1) })
      )
      
      ;; Update student stats
      (match (map-get? student-stats tx-sender)
        stats
        (map-set student-stats tx-sender
          (merge stats { courses-enrolled: (+ (get courses-enrolled stats) u1) })
        )
        (map-set student-stats tx-sender {
          courses-enrolled: u1,
          courses-completed: u0,
          reputation: u0
        })
      )
      
      ;; Update instructor stats
      (match (map-get? instructors (get instructor course))
        instructor-data
        (map-set instructors (get instructor course)
          (merge instructor-data { total-students: (+ (get total-students instructor-data) u1) })
        )
        false
      )
      
      (ok true)
    )
    err-not-found
  )
)

;; Update course progress
(define-public (update-progress (course-id uint) (progress uint))
  (match (map-get? enrollments { student: tx-sender, course-id: course-id })
    enrollment
    (begin
      (asserts! (not (var-get contract-paused)) err-unauthorized)
      (asserts! (<= progress u100) err-invalid-input)
      (map-set enrollments
        { student: tx-sender, course-id: course-id }
        (merge enrollment { progress: progress })
      )
      (ok true)
    )
    err-not-enrolled
  )
)

;; Mark course as completed
(define-public (complete-course (course-id uint))
  (match (map-get? enrollments { student: tx-sender, course-id: course-id })
    enrollment
    (begin
      (asserts! (not (var-get contract-paused)) err-unauthorized)
      (asserts! (not (get completed enrollment)) err-already-exists)
      
      (map-set enrollments
        { student: tx-sender, course-id: course-id }
        (merge enrollment { 
          completed: true, 
          completed-at: stacks-block-height,
          progress: u100 
        })
      )
      
      ;; Update course completion count
      (match (map-get? courses course-id)
        course
        (map-set courses course-id
          (merge course { completion-count: (+ (get completion-count course) u1) })
        )
        false
      )
      
      ;; Update student stats
      (match (map-get? student-stats tx-sender)
        stats
        (map-set student-stats tx-sender
          (merge stats { 
            courses-completed: (+ (get courses-completed stats) u1),
            reputation: (+ (get reputation stats) u10)
          })
        )
        false
      )
      
      (ok true)
    )
    err-not-enrolled
  )
)

;; Pause contract (emergency)
(define-public (pause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused true)
    (ok true)
  )
)

;; Unpause contract
(define-public (unpause-contract)
  (begin
    (asserts! (is-eq tx-sender contract-owner) err-owner-only)
    (var-set contract-paused false)
    (ok true)
  )
)

;; Deactivate a course
(define-public (deactivate-course (course-id uint))
  (match (map-get? courses course-id)
    course
    (begin
      (asserts! (is-eq tx-sender contract-owner) err-owner-only)
      (map-set courses course-id (merge course { active: false }))
      (ok true)
    )
    err-not-found
  )
)

;; title: course-dao-core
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

