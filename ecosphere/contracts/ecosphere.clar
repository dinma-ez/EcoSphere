;; Smart City Resource Management System
;; Manages city resources like parking, waste management, and energy

;; Constants
(define-constant error-unauthorized (err u1))
(define-constant error-invalid-resource (err u2))
(define-constant error-resource-unavailable (err u3))
(define-constant error-invalid-params (err u4))
(define-constant error-insufficient-balance (err u5))
(define-constant error-device-not-found (err u6))
(define-constant error-invalid-capacity (err u7))
(define-constant error-invalid-price (err u8))
(define-constant error-invalid-location (err u9))
(define-constant error-invalid-vehicle (err u10))
(define-constant error-invalid-device (err u11))

;; Resource Types
(define-constant resource-type-parking u1)
(define-constant resource-type-waste u2)
(define-constant resource-type-energy u3)

;; Configuration Constants
(define-constant maximum-allocation u1000000)
(define-constant maximum-cost u1000000000)

;; Data Variables
(define-data-var contract-admin principal tx-sender)
(define-data-var next-resource-id uint u0)
(define-data-var minimum-parking-fee uint u1000) ;; in microSTX
(define-data-var energy-cost-rate uint u100) ;; cost per kWh in microSTX

;; Maps
(define-map resource-registry
    uint
    {
        resource-type: uint,
        location-address: (string-utf8 64),
        total-capacity: uint,
        available-capacity: uint,
        is-active: bool,
        unit-cost: uint
    }
)

(define-map parking-reservations
    uint
    {
        reservation-id: uint,
        parking-occupied: bool,
        parked-vehicle-id: (optional (string-utf8 32)),
        reservation-expiry: uint
    }
)

(define-map waste-facility-records
    uint
    {
        facility-id: uint,
        fullness-percentage: uint,
        last-emptied-height: uint,
        needs-maintenance: bool
    }
)

(define-map energy-allocation-records
    {resource-id: uint, consumer-principal: principal}
    {
        reserved-amount: uint,
        consumed-amount: uint,
        last-update-height: uint
    }
)

(define-map iot-device-registry
    principal
    {
        device-identifier: (string-utf8 32),
        device-type: uint,
        monitored-resource-id: uint,
        is-operational: bool,
        last-heartbeat-height: uint,
        device-authorized: bool
    }
)

;; Validation Functions
(define-private (validate-location-address (location-address (string-utf8 64)))
    (> (len location-address) u0))

(define-private (validate-capacity-amount (capacity-amount uint))
    (and (> capacity-amount u0) (<= capacity-amount maximum-allocation)))

(define-private (validate-unit-cost (unit-cost uint))
    (and (> unit-cost u0) (<= unit-cost maximum-cost)))

(define-private (validate-vehicle-id (vehicle-id (string-utf8 32)))
    (> (len vehicle-id) u0))

(define-private (validate-device-identifier (device-identifier (string-utf8 32)))
    (> (len device-identifier) u0))

;; Authorization
(define-private (is-contract-admin)
    (is-eq tx-sender (var-get contract-admin)))

(define-private (is-authorized-device)
    (match (map-get? iot-device-registry tx-sender)
        device-info (get device-authorized device-info)
        false))

;; Resource Management Functions
(define-public (register-resource 
    (resource-type uint)
    (location-address (string-utf8 64))
    (total-capacity uint)
    (unit-cost uint))
    (begin
        (asserts! (is-contract-admin) error-unauthorized)
        (asserts! (validate-location-address location-address) error-invalid-location)
        (asserts! (validate-capacity-amount total-capacity) error-invalid-capacity)
        (asserts! (validate-unit-cost unit-cost) error-invalid-price)
        (asserts! (or 
            (is-eq resource-type resource-type-parking)
            (is-eq resource-type resource-type-waste)
            (is-eq resource-type resource-type-energy))
            error-invalid-resource)
        
        (let ((resource-id (var-get next-resource-id)))
            (map-set resource-registry resource-id
                {
                    resource-type: resource-type,
                    location-address: location-address,
                    total-capacity: total-capacity,
                    available-capacity: total-capacity,
                    is-active: true,
                    unit-cost: unit-cost
                })
            (var-set next-resource-id (+ resource-id u1))
            (ok resource-id))))

;; Parking Management
(define-public (reserve-parking 
    (resource-id uint)
    (vehicle-id (string-utf8 32))
    (duration-blocks uint))
    (let (
        (resource-info (unwrap! (map-get? resource-registry resource-id) error-invalid-resource))
        (parking-cost (* (get unit-cost resource-info) duration-blocks))
        )
        (asserts! (validate-vehicle-id vehicle-id) error-invalid-vehicle)
        (asserts! (>= (get available-capacity resource-info) u1) error-resource-unavailable)
        (asserts! (>= parking-cost (var-get minimum-parking-fee)) error-insufficient-balance)
        
        ;; Process payment
        (try! (stx-transfer? parking-cost tx-sender (var-get contract-admin)))
        
        ;; Update parking reservation
        (map-set parking-reservations resource-id
            {
                reservation-id: resource-id,
                parking-occupied: true,
                parked-vehicle-id: (some vehicle-id),
                reservation-expiry: (+ block-height duration-blocks)
            })
        
        ;; Update resource availability
        (map-set resource-registry resource-id
            (merge resource-info {available-capacity: (- (get available-capacity resource-info) u1)}))
        
        (ok true)))

;; Waste Management
(define-public (update-waste-level
    (resource-id uint)
    (fullness-percentage uint))
    (begin
        (asserts! (is-authorized-device) error-unauthorized)
        (asserts! (<= fullness-percentage u100) error-invalid-params)
        (asserts! (is-some (map-get? resource-registry resource-id)) error-invalid-resource)
        
        (match (map-get? waste-facility-records resource-id)
            facility-record (begin
                (map-set waste-facility-records resource-id
                    (merge facility-record {
                        fullness-percentage: fullness-percentage,
                        needs-maintenance: (> fullness-percentage u80),
                        last-emptied-height: block-height
                    }))
                (ok true))
            error-invalid-resource)))

;; Energy Management
(define-public (allocate-energy
    (resource-id uint)
    (amount-units uint))
    (let (
        (resource-info (unwrap! (map-get? resource-registry resource-id) error-invalid-resource))
        (energy-charge (* amount-units (var-get energy-cost-rate)))
        )
        (asserts! (validate-capacity-amount amount-units) error-invalid-capacity)
        (asserts! (>= (get available-capacity resource-info) amount-units) error-resource-unavailable)
        
        ;; Process payment
        (try! (stx-transfer? energy-charge tx-sender (var-get contract-admin)))
        
        ;; Update energy allocation
        (map-set energy-allocation-records
            {resource-id: resource-id, consumer-principal: tx-sender}
            {
                reserved-amount: amount-units,
                consumed-amount: u0,
                last-update-height: block-height
            })
        
        (map-set resource-registry resource-id
            (merge resource-info {available-capacity: (- (get available-capacity resource-info) amount-units)}))
        
        (ok true)))

;; IoT Device Management
(define-public (register-device
    (device-identifier (string-utf8 32))
    (device-type uint)
    (monitored-resource-id uint))
    (begin
        (asserts! (is-contract-admin) error-unauthorized)
        (asserts! (validate-device-identifier device-identifier) error-invalid-device)
        (asserts! (is-some (map-get? resource-registry monitored-resource-id)) error-invalid-resource)
        (asserts! (or 
            (is-eq device-type resource-type-parking)
            (is-eq device-type resource-type-waste)
            (is-eq device-type resource-type-energy))
            error-invalid-resource)
        
        (map-set iot-device-registry tx-sender
            {
                device-identifier: device-identifier,
                device-type: device-type,
                monitored-resource-id: monitored-resource-id,
                is-operational: true,
                last-heartbeat-height: block-height,
                device-authorized: true
            })
        (ok true)))

(define-public (deactivate-device (device-principal principal))
    (begin
        (asserts! (is-contract-admin) error-unauthorized)
        (asserts! (is-some (map-get? iot-device-registry device-principal)) error-device-not-found)
        
        (match (map-get? iot-device-registry device-principal)
            device-info (begin
                (map-set iot-device-registry device-principal
                    (merge device-info {is-operational: false, device-authorized: false}))
                (ok true))
            error-device-not-found)))

(define-public (update-device-heartbeat)
    (match (map-get? iot-device-registry tx-sender)
        device-info (begin
            (map-set iot-device-registry tx-sender
                (merge device-info {last-heartbeat-height: block-height}))
            (ok true))
        error-device-not-found))

;; Read-only functions
(define-read-only (get-resource-details (resource-id uint))
    (map-get? resource-registry resource-id))

(define-read-only (get-parking-reservation-details (resource-id uint))
    (map-get? parking-reservations resource-id))

(define-read-only (get-waste-facility-details (resource-id uint))
    (map-get? waste-facility-records resource-id))

(define-read-only (get-energy-consumption-details (resource-id uint) (consumer-principal principal))
    (map-get? energy-allocation-records {resource-id: resource-id, consumer-principal: consumer-principal}))

(define-read-only (get-device-registration-details (device-principal principal))
    (map-get? iot-device-registry device-principal))