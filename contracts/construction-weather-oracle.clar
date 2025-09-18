;; title: construction-weather-oracle
;; version: 1.0.0
;; summary: Localized weather data oracle for construction sites with delay impact calculations
;; description: This contract provides weather data ingestion, validation, and delay impact assessment for construction insurance

;; traits

;; token definitions

;; constants
(define-constant CONTRACT_OWNER tx-sender)
(define-constant ERR_UNAUTHORIZED (err u100))
(define-constant ERR_INVALID_SITE (err u101))
(define-constant ERR_INVALID_DATA (err u102))
(define-constant ERR_DATA_TOO_OLD (err u103))
(define-constant ERR_ALREADY_EXISTS (err u104))
(define-constant ERR_NOT_FOUND (err u105))
(define-constant ERR_INVALID_THRESHOLD (err u106))

;; Weather severity levels
(define-constant SEVERITY_NONE u0)
(define-constant SEVERITY_LOW u1)
(define-constant SEVERITY_MODERATE u2)
(define-constant SEVERITY_HIGH u3)
(define-constant SEVERITY_CRITICAL u4)

;; Default weather thresholds
(define-constant DEFAULT_RAIN_THRESHOLD u25) ;; 25mm per day
(define-constant DEFAULT_WIND_THRESHOLD u50) ;; 50 mph
(define-constant DEFAULT_TEMP_MIN u5) ;; 5C minimum
(define-constant DEFAULT_TEMP_MAX u35) ;; 35C maximum
(define-constant MAX_DATA_AGE u86400) ;; 24 hours in seconds

;; data vars
(define-data-var total-sites uint u0)
(define-data-var oracle-fee uint u1000000) ;; 1 STX in microSTX
(define-data-var authorized-oracles (list 10 principal) (list))

;; data maps
;; Construction site registration
(define-map construction-sites
  { site-id: uint }
  {
    owner: principal,
    location: { latitude: int, longitude: int },
    site-type: (string-ascii 50),
    active: bool,
    created-at: uint
  }
)

;; Weather data records
(define-map weather-data
  { site-id: uint, timestamp: uint }
  {
    temperature: int, ;; Celsius * 100 for precision
    rainfall: uint, ;; mm * 100 for precision
    wind-speed: uint, ;; mph * 100 for precision
    humidity: uint, ;; percentage
    visibility: uint, ;; meters
    oracle: principal,
    block-height: uint
  }
)

;; Weather impact assessments
(define-map delay-impacts
  { site-id: uint, date: uint }
  {
    severity-level: uint,
    delay-hours: uint,
    impact-score: uint,
    affected-activities: (list 5 (string-ascii 30)),
    assessment-time: uint
  }
)

;; Site-specific weather thresholds
(define-map site-thresholds
  { site-id: uint }
  {
    rain-threshold: uint,
    wind-threshold: uint,
    temp-min: uint,
    temp-max: uint,
    custom-rules: (optional (string-ascii 200))
  }
)

;; Oracle reputation tracking
(define-map oracle-stats
  { oracle: principal }
  {
    data-points: uint,
    accuracy-score: uint,
    last-update: uint,
    status: (string-ascii 20)
  }
)

;; public functions

;; Register a new construction site
(define-public (register-site 
  (site-type (string-ascii 50))
  (latitude int)
  (longitude int))
  (let (
    (site-id (+ (var-get total-sites) u1))
  )
    (asserts! (and (>= latitude -9000000) (<= latitude 9000000)) ERR_INVALID_DATA)
    (asserts! (and (>= longitude -18000000) (<= longitude 18000000)) ERR_INVALID_DATA)
    
    (map-set construction-sites
      { site-id: site-id }
      {
        owner: tx-sender,
        location: { latitude: latitude, longitude: longitude },
        site-type: site-type,
        active: true,
        created-at: stacks-block-height
      }
    )
    
    ;; Set default thresholds
    (map-set site-thresholds
      { site-id: site-id }
      {
        rain-threshold: DEFAULT_RAIN_THRESHOLD,
        wind-threshold: DEFAULT_WIND_THRESHOLD,
        temp-min: DEFAULT_TEMP_MIN,
        temp-max: DEFAULT_TEMP_MAX,
        custom-rules: none
      }
    )
    
    (var-set total-sites site-id)
    (ok site-id)
  )
)

;; Update weather data (only authorized oracles)
(define-public (submit-weather-data
  (site-id uint)
  (temperature int)
  (rainfall uint)
  (wind-speed uint)
  (humidity uint)
  (visibility uint))
  (let (
    (timestamp (unwrap! (get-stacks-block-info? time stacks-block-height) ERR_INVALID_DATA))
    (site-exists (is-some (map-get? construction-sites { site-id: site-id })))
  )
    (asserts! (is-authorized-oracle tx-sender) ERR_UNAUTHORIZED)
    (asserts! site-exists ERR_INVALID_SITE)
    (asserts! (and (>= temperature -5000) (<= temperature 5000)) ERR_INVALID_DATA)
    (asserts! (<= rainfall u50000) ERR_INVALID_DATA)
    (asserts! (<= wind-speed u20000) ERR_INVALID_DATA)
    (asserts! (<= humidity u100) ERR_INVALID_DATA)
    
    ;; Store weather data
    (map-set weather-data
      { site-id: site-id, timestamp: timestamp }
      {
        temperature: temperature,
        rainfall: rainfall,
        wind-speed: wind-speed,
        humidity: humidity,
        visibility: visibility,
        oracle: tx-sender,
        block-height: stacks-block-height
      }
    )
    
    ;; Update oracle stats
    (update-oracle-stats tx-sender)
    
    ;; Calculate and store delay impact
    (let (
      (impact (calculate-delay-impact site-id temperature rainfall wind-speed))
    )
      (map-set delay-impacts
        { site-id: site-id, date: (/ timestamp u86400) }
        impact
      )
      
      (ok { 
        data-stored: true,
        impact: impact,
        timestamp: timestamp
      })
    )
  )
)

;; Update site-specific weather thresholds
(define-public (update-site-thresholds
  (site-id uint)
  (rain-threshold uint)
  (wind-threshold uint)
  (temp-min uint)
  (temp-max uint))
  (let (
    (site (unwrap! (map-get? construction-sites { site-id: site-id }) ERR_INVALID_SITE))
  )
    (asserts! (is-eq (get owner site) tx-sender) ERR_UNAUTHORIZED)
    (asserts! (> rain-threshold u0) ERR_INVALID_THRESHOLD)
    (asserts! (> wind-threshold u0) ERR_INVALID_THRESHOLD)
    (asserts! (< temp-min temp-max) ERR_INVALID_THRESHOLD)
    
    (map-set site-thresholds
      { site-id: site-id }
      {
        rain-threshold: rain-threshold,
        wind-threshold: wind-threshold,
        temp-min: temp-min,
        temp-max: temp-max,
        custom-rules: (get custom-rules 
          (default-to 
            { rain-threshold: u0, wind-threshold: u0, temp-min: u0, temp-max: u0, custom-rules: none }
            (map-get? site-thresholds { site-id: site-id })
          )
        )
      }
    )
    
    (ok true)
  )
)

;; Add authorized oracle
(define-public (add-oracle (oracle principal))
  (begin
    (asserts! (is-eq tx-sender CONTRACT_OWNER) ERR_UNAUTHORIZED)
    (var-set authorized-oracles 
      (unwrap! (as-max-len? (append (var-get authorized-oracles) oracle) u10) ERR_INVALID_DATA)
    )
    (ok true)
  )
)

;; Deactivate site
(define-public (deactivate-site (site-id uint))
  (let (
    (site (unwrap! (map-get? construction-sites { site-id: site-id }) ERR_INVALID_SITE))
  )
    (asserts! (or 
      (is-eq (get owner site) tx-sender)
      (is-eq tx-sender CONTRACT_OWNER)
    ) ERR_UNAUTHORIZED)
    
    (map-set construction-sites
      { site-id: site-id }
      (merge site { active: false })
    )
    (ok true)
  )
)

;; read only functions

;; Get site information
(define-read-only (get-site-info (site-id uint))
  (map-get? construction-sites { site-id: site-id })
)

;; Get latest weather data for site
(define-read-only (get-latest-weather (site-id uint))
  (let (
    (current-time (default-to u0 (get-stacks-block-info? time stacks-block-height)))
  )
    ;; This is simplified - in production, you'd iterate through recent timestamps
    (map-get? weather-data { site-id: site-id, timestamp: current-time })
  )
)

;; Get delay impact assessment
(define-read-only (get-delay-impact (site-id uint) (date uint))
  (map-get? delay-impacts { site-id: site-id, date: date })
)

;; Get site thresholds
(define-read-only (get-site-thresholds (site-id uint))
  (default-to 
    {
      rain-threshold: DEFAULT_RAIN_THRESHOLD,
      wind-threshold: DEFAULT_WIND_THRESHOLD,
      temp-min: DEFAULT_TEMP_MIN,
      temp-max: DEFAULT_TEMP_MAX,
      custom-rules: none
    }
    (map-get? site-thresholds { site-id: site-id })
  )
)

;; Check if weather conditions trigger delays
(define-read-only (check-weather-triggers (site-id uint) (temperature int) (rainfall uint) (wind-speed uint))
  (let (
    (thresholds (get-site-thresholds site-id))
  )
    {
      rain-trigger: (>= rainfall (get rain-threshold thresholds)),
      wind-trigger: (>= wind-speed (get wind-threshold thresholds)),
      temp-trigger: (or 
        (<= temperature (* (to-int (get temp-min thresholds)) 100))
        (>= temperature (* (to-int (get temp-max thresholds)) 100))
      ),
      severity: (get-weather-severity temperature rainfall wind-speed thresholds)
    }
  )
)

;; Get oracle statistics
(define-read-only (get-oracle-stats (oracle principal))
  (map-get? oracle-stats { oracle: oracle })
)

;; Check if oracle is authorized
(define-read-only (is-authorized-oracle (oracle principal))
  (or 
    (is-eq oracle CONTRACT_OWNER)
    (is-some (index-of (var-get authorized-oracles) oracle))
  )
)

;; Get total number of sites
(define-read-only (get-total-sites)
  (var-get total-sites)
)

;; private functions

;; Calculate delay impact based on weather conditions
(define-private (calculate-delay-impact (site-id uint) (temperature int) (rainfall uint) (wind-speed uint))
  (let (
    (thresholds (get-site-thresholds site-id))
    (severity (get-weather-severity temperature rainfall wind-speed thresholds))
    (delay-hours (calculate-delay-hours severity))
    (impact-score (calculate-impact-score severity delay-hours))
    (affected-activities (get-affected-activities severity))
  )
    {
      severity-level: severity,
      delay-hours: delay-hours,
      impact-score: impact-score,
      affected-activities: affected-activities,
      assessment-time: (default-to u0 (get-stacks-block-info? time stacks-block-height))
    }
  )
)

;; Determine weather severity level
(define-private (get-weather-severity (temperature int) (rainfall uint) (wind-speed uint) (thresholds (tuple (rain-threshold uint) (wind-threshold uint) (temp-min uint) (temp-max uint) (custom-rules (optional (string-ascii 200))))))
  (let (
    (rain-severe (>= rainfall (* (get rain-threshold thresholds) u2)))
    (wind-severe (>= wind-speed (* (get wind-threshold thresholds) u2)))
    (temp-severe (or 
      (<= temperature (* (to-int (get temp-min thresholds)) 50))
      (>= temperature (* (to-int (get temp-max thresholds)) 150))
    ))
    (rain-critical (>= rainfall (* (get rain-threshold thresholds) u4)))
    (wind-critical (>= wind-speed (* (get wind-threshold thresholds) u3)))
  )
    (if (or rain-critical wind-critical)
      SEVERITY_CRITICAL
      (if (or rain-severe wind-severe temp-severe)
        SEVERITY_HIGH
        (if (or 
          (>= rainfall (get rain-threshold thresholds))
          (>= wind-speed (get wind-threshold thresholds))
          (<= temperature (* (to-int (get temp-min thresholds)) 100))
          (>= temperature (* (to-int (get temp-max thresholds)) 100))
        )
          SEVERITY_MODERATE
          SEVERITY_NONE
        )
      )
    )
  )
)

;; Calculate expected delay hours based on severity
(define-private (calculate-delay-hours (severity uint))
  (if (is-eq severity SEVERITY_CRITICAL)
    u24 ;; Full day delay
    (if (is-eq severity SEVERITY_HIGH)
      u8 ;; 8 hour delay
      (if (is-eq severity SEVERITY_MODERATE)
        u4 ;; 4 hour delay
        u0 ;; No delay
      )
    )
  )
)

;; Calculate impact score (0-100)
(define-private (calculate-impact-score (severity uint) (delay-hours uint))
  (* severity delay-hours)
)

;; Get list of affected construction activities
(define-private (get-affected-activities (severity uint))
  (if (is-eq severity SEVERITY_CRITICAL)
    (list "excavation" "concrete" "crane-ops" "roofing" "outdoor")
    (if (is-eq severity SEVERITY_HIGH)
      (list "crane-ops" "roofing" "concrete" "outdoor")
      (if (is-eq severity SEVERITY_MODERATE)
        (list "crane-ops" "roofing")
        (list)
      )
    )
  )
)

;; Update oracle statistics
(define-private (update-oracle-stats (oracle principal))
  (let (
    (current-stats (default-to 
      { data-points: u0, accuracy-score: u100, last-update: u0, status: "active" }
      (map-get? oracle-stats { oracle: oracle })
    ))
  )
    (map-set oracle-stats
      { oracle: oracle }
      {
        data-points: (+ (get data-points current-stats) u1),
        accuracy-score: (get accuracy-score current-stats),
        last-update: stacks-block-height,
        status: "active"
      }
    )
  )
)

