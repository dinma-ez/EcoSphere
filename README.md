# EcoSphere

## Overview

EcoSphere is a Stacks smart contract for managing city resources such as parking, waste collection, and power allocation. It provides on-chain registration and management of assets, sensor onboarding and authorization, user-facing reservation and allocation operations, and read-only queries for system state.

## Key features

* Register and configure different asset types: parking, waste containers, and power assets.
* Reserve parking spaces with STX payments and time-based expirations.
* Update waste container levels via authorized sensors and flag maintenance needs.
* Allocate power reservations with payment processing.
* Register, authorize, and manage IoT sensors with heartbeat updates.
* Read-only queries for asset, parking, waste, power allocation, and device status.
* Admin-controlled governance for registering resources and devices.

## Contracts at a glance

* Language: Clarity (Stacks)
* Admin: `system-admin` (set on deployment)
* Asset types: `ASSET-TYPE-PARKING`, `ASSET-TYPE-WASTE`, `ASSET-TYPE-POWER`

## Storage and data structures

### Data variables

* `system-admin` — principal that administers the system.
* `asset-count` — auto-incrementing asset id counter.
* `min-parking-cost` — minimum parking fee in microSTX.
* `power-rate` — cost per kWh in microSTX.

### Maps

* `assets` (asset-id → asset record)

  * `asset-type`, `address`, `allocation`, `available-units`, `active`, `cost`
* `parking-spaces` (asset-id → parking record)

  * `space-id`, `is-occupied`, `vehicle-identifier`, `expiration-height`
* `waste-containers` (asset-id → waste record)

  * `container-id`, `capacity-level`, `last-serviced`, `requires-maintenance`
* `power-allocation` ({asset-id, user} → allocation)

  * `reserved`, `consumed`, `last-modified`
* `sensors` (sensor-principal → sensor record)

  * `sensor-id`, `sensor-type`, `asset-id`, `active`, `last-heartbeat`, `is-authorized`

## Errors / Constants

* `ERR-UNAUTHORIZED` — unauthorized caller
* `ERR-INVALID-ASSET` — referenced asset missing
* `ERR-ASSET-UNAVAILABLE` — not enough units available
* `ERR-BAD-PARAMS` — parameter validation failure
* `ERR-LOW-BALANCE` — payment threshold not met
* `ERR-SENSOR-NOT-FOUND` — sensor missing
* `ERR-BAD-CAPACITY` — invalid allocation amount
* `ERR-BAD-PRICE` — invalid price
* `ERR-BAD-LOCATION` — invalid address
* `ERR-BAD-VEHICLE` — invalid vehicle identifier
* `ERR-BAD-SENSOR` — invalid sensor id

## Public functions

### `register-resource(asset-type, address, allocation, cost) => (ok asset-id)`

Admin only. Register a new asset (parking, waste, or power). Validates address, allocation and cost. Initializes `available-units` to `allocation` and returns the new `asset-id`.

### `reserve-parking(asset-id, vehicle-identifier, duration) => (ok true)`

Reserve a single parking unit for `duration` blocks. Validates vehicle id, asset availability and minimum parking cost, transfers `parking-fee` to `system-admin`, updates `parking-spaces` and decrements `available-units`.

### `update-waste-level(asset-id, capacity-level) => (ok true)`

Called by authorized sensors. Updates `capacity-level`, sets `requires-maintenance` if threshold exceeded, and updates `last-serviced`.

### `allocate-power(asset-id, amount) => (ok true)`

Reserve `amount` units of power. Validates allocation and availability, charges user (`amount * power-rate`) to `system-admin`, updates `power-allocation` and decrements `available-units`.

### `register-device(sensor-id, sensor-type, asset-id) => (ok true)`

Admin only. Registers a sensor principal and authorizes it to report for a specific asset.

### `deactivate-device(sensor-principal) => (ok true)`

Admin only. Deactivates and deauthorizes a sensor.

### `update-device-heartbeat() => (ok true)`

Sensor principal calls to update `last-heartbeat` timestamp for its sensor entry.

## Read-only functions

### `get-resource-info(asset-id)`

Returns asset record from `assets`.

### `get-parking-info(asset-id)`

Returns parking record from `parking-spaces`.

### `get-waste-info(asset-id)`

Returns waste container record from `waste-containers`.

### `get-power-consumption(asset-id, user)`

Returns power allocation record for `{asset-id, user}`.

### `get-device-status(sensor-principal)`

Returns sensor record for a given principal.

## Validation helpers

* `validate-address`, `validate-allocation`, `validate-cost`, `validate-vehicle-identifier`, `validate-sensor-id`
* `is-system-admin` and `is-authorized-sensor` implement authorization checks.

## Payment flows

* Parking and power functions perform STX transfers to `system-admin` using `stx-transfer?`.
* All payment operations assert the transfer succeeded and use the configured rates (`min-parking-cost`, `power-rate`, `cost` stored on the asset).

## Security considerations

* Admin-only actions require `system-admin` principal; ensure private key security for the admin account.
* Sensor authorization is mapped to principals; only `is-authorized` sensors can report sensitive telemetry.
* Payment transfers assume user STX balances — callers must hold sufficient STX.
* Proper off-chain sensor authentication and secure key storage for sensors are recommended for production deployments.

## Usage examples

* Register a parking asset:

  * `register-resource(ASSET-TYPE-PARKING, "Block A - Lot 12", 100, 2000)` → returns `asset-id`
* Reserve parking (user):

  * `reserve-parking(asset-id, "ABC-1234", durationInBlocks)`
* Register a sensor (admin):

  * `register-device("sensor-01", ASSET-TYPE-PARKING, asset-id)`
* Sensor submits waste level:

  * Sensor principal calls `update-waste-level(asset-id, capacityPercent)`

## Notes and extensions

* This contract uses simple integer-based costs in microSTX; convert for UI display.
* The contract stores sensor metadata and basic heartbeat support - integrate with an off-chain oracle or gateway for certificate-based device auth for higher trust.
* Consider adding automated expiry cleanup, refunds for early parking cancellations, and event logs for off-chain indexing for better UX.
* For production, add rate-limiting, reentrancy checks (where applicable), and more granular role management for operators and maintenance teams.
