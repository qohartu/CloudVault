# CloudVault - Decentralized Cloud Storage Service

A decentralized cloud storage marketplace built on the Stacks blockchain, enabling peer-to-peer storage hosting and subscription management with automated payments and lease tracking.

## Overview

CloudVault is a smart contract platform that connects storage hosts with clients seeking cloud storage solutions. Hosts create storage packages with customizable pricing and capacity, while clients can purchase monthly or yearly subscriptions with automated renewal options. All transactions are handled on-chain with transparent fee distribution.

## Features

- **Host Package Management**: Storage providers can create and manage service packages
- **Flexible Subscription Terms**: Monthly (1 month) or yearly (12 months) billing cycles
- **Auto-Renewal**: Optional automatic lease extension
- **Transparent Fee Structure**: Platform takes a configurable percentage (default 2.5%)
- **Client Capacity Management**: Hosts can set maximum client limits
- **Lease Lifecycle Management**: Track, extend, or terminate storage agreements
- **On-Chain Payment Processing**: Secure STX transfers with automated fee distribution

## Contract Architecture

### Data Structures

#### Storage Leases
Tracks active storage agreements between hosts and clients:
- `host`: Storage provider's principal address
- `client`: Subscriber's principal address
- `cost`: Total lease cost in microSTX
- `start-height`: Blockchain height when lease begins
- `end-height`: Blockchain height when lease expires
- `term`: Duration in months (1 or 12)
- `auto-extend`: Automatic renewal flag
- `enabled`: Active status of the lease

#### Host Packages
Defines storage offerings from providers:
- `monthly-cost`: Price for 1-month subscription (microSTX)
- `yearly-cost`: Price for 12-month subscription (microSTX)
- `package-title`: Service package name (max 50 characters)
- `max-clients`: Maximum concurrent subscribers
- `operational`: Service availability status

### Constants

```clarity
err-administrator-only (u100)    - Admin-restricted operation
err-record-not-found (u101)      - Requested record doesn't exist
err-duplicate-entry (u102)       - Record already exists
err-permission-denied (u103)     - Unauthorized operation
err-lease-expired (u104)         - Lease is no longer active
err-balance-insufficient (u105)  - Insufficient STX balance
err-invalid-term (u106)          - Invalid subscription term
err-service-suspended (u107)     - Service is not operational
```

### Block Height Calculations

The contract uses Stacks block heights for time tracking:
- **1 block ≈ 10 minutes** (average)
- **Monthly term**: `1440 blocks` (≈ 10 days)
- **Yearly term**: `17,280 blocks` (≈ 120 days)

> **Note**: The current implementation uses simplified block calculations. For production, consider adjusting to `4320 blocks/month` (30 days) and `51,840 blocks/year` (360 days).

## Public Functions

### For Storage Hosts

#### `create-host-package`
Initialize a new storage service offering.

```clarity
(create-host-package 
    (monthly-cost uint)
    (yearly-cost uint)
    (package-title (string-ascii 50))
    (max-clients uint))
```

**Parameters:**
- `monthly-cost`: Price in microSTX for 1-month subscription
- `yearly-cost`: Price in microSTX for 12-month subscription
- `package-title`: Descriptive name for the package
- `max-clients`: Maximum number of concurrent subscribers

**Requirements:**
- Caller must not already have a package
- Monthly cost must be greater than 0

**Example:**
```clarity
(contract-call? .cloudvault create-host-package 
    u1000000      ;; 1 STX per month
    u10000000     ;; 10 STX per year
    "Basic Storage - 100GB"
    u50)          ;; Max 50 clients
```

#### `update-host-package`
Modify an existing storage package.

```clarity
(update-host-package
    (monthly-cost uint)
    (yearly-cost uint)
    (package-title (string-ascii 50))
    (max-clients uint)
    (operational bool))
```

**Parameters:** Same as `create-host-package`, plus:
- `operational`: Enable/disable new subscriptions

**Requirements:**
- Caller must have an existing package

### For Storage Clients

#### `purchase-storage`
Subscribe to a host's storage service.

```clarity
(purchase-storage 
    (host principal) 
    (term uint) 
    (auto-extend bool))
```

**Parameters:**
- `host`: Principal address of storage provider
- `term`: Subscription duration (`u1` for monthly, `u12` for yearly)
- `auto-extend`: Enable automatic renewal

**Requirements:**
- Host package must exist and be operational
- Host must have available client capacity
- Term must be exactly `u1` or `u12`
- Caller must have sufficient STX balance

**Payment Distribution:**
1. Total cost deducted from client
2. Platform fee (2.5%) sent to administrator
3. Remaining amount (97.5%) sent to host

**Returns:** Lease ID for tracking

**Example:**
```clarity
(contract-call? .cloudvault purchase-storage 
    'ST1PQHQKV0RJXZFY1DGX8MNSNYVE3VGZJSRTPGZGM  ;; Host address
    u12           ;; 12-month term
    true)         ;; Enable auto-renewal
```

#### `extend-lease`
Manually renew an existing subscription.

```clarity
(extend-lease (lease-id uint))
```

**Parameters:**
- `lease-id`: ID of the lease to extend

**Requirements:**
- Caller must be the lease client
- Lease must be enabled
- Caller must have sufficient STX balance

**Note:** Extension adds the original term duration to the end height. The formula uses `(* term u144)` which appears to be a typo and should likely be `u1440` for consistency.

#### `terminate-lease`
Cancel an active subscription.

```clarity
(terminate-lease (lease-id uint))
```

**Parameters:**
- `lease-id`: ID of the lease to terminate

**Requirements:**
- Caller must be the lease client
- Lease must be enabled

**Effects:**
- Sets `enabled` to `false`
- Disables `auto-extend`
- No refund is provided for remaining time

### Administrative Functions

#### `adjust-platform-percentage`
Modify the platform's fee percentage.

```clarity
(adjust-platform-percentage (new-percentage uint))
```

**Parameters:**
- `new-percentage`: New fee in basis points (e.g., `u250` = 2.5%)

**Requirements:**
- Caller must be the platform administrator (contract deployer)

## Read-Only Functions

### `get-storage-lease`
Retrieve lease details by ID.

```clarity
(get-storage-lease (lease-id uint))
```

**Returns:** Optional lease record or `none`

### `get-host-package`
Retrieve host package details.

```clarity
(get-host-package (host principal))
```

**Returns:** Optional package record or `none`

### `get-client-tally`
Get the number of active clients for a host.

```clarity
(get-client-tally (host principal))
```

**Returns:** Client count (uint)

### `get-platform-percentage`
Get the current platform fee percentage.

```clarity
(get-platform-percentage)
```

**Returns:** Fee in basis points (e.g., `u250` = 2.5%)

### `get-client-lease`
Find a client's lease ID with a specific host.

```clarity
(get-client-lease (client principal) (host principal))
```

**Returns:** Optional lease ID or `none`

### `is-lease-enabled`
Check if a lease is currently active and valid.

```clarity
(is-lease-enabled (lease-id uint))
```

**Returns:** Boolean indicating if lease is enabled and within valid block range

## Usage Examples

### Host Workflow

1. **Create a storage package:**
```clarity
(contract-call? .cloudvault create-host-package 
    u500000       ;; 0.5 STX/month
    u5000000      ;; 5 STX/year
    "Premium 1TB Storage"
    u100)
```

2. **Update pricing or capacity:**
```clarity
(contract-call? .cloudvault update-host-package
    u750000       ;; Increase to 0.75 STX/month
    u7500000      ;; Increase to 7.5 STX/year
    "Premium 1TB Storage - Enhanced"
    u150          ;; Increase capacity
    true)         ;; Keep operational
```

3. **Temporarily suspend service:**
```clarity
(contract-call? .cloudvault update-host-package
    u750000
    u7500000
    "Premium 1TB Storage - Enhanced"
    u150
    false)        ;; Set operational to false
```

### Client Workflow

1. **Purchase monthly subscription:**
```clarity
(contract-call? .cloudvault purchase-storage 
    'ST1HOST...     ;; Host address
    u1              ;; 1 month
    false)          ;; No auto-renewal
```

2. **Purchase yearly with auto-renewal:**
```clarity
(contract-call? .cloudvault purchase-storage 
    'ST1HOST...
    u12             ;; 12 months
    true)           ;; Enable auto-renewal
```

3. **Check lease status:**
```clarity
(contract-call? .cloudvault get-storage-lease u1)
(contract-call? .cloudvault is-lease-enabled u1)
```

4. **Extend subscription before expiry:**
```clarity
(contract-call? .cloudvault extend-lease u1)
```

5. **Cancel subscription:**
```clarity
(contract-call? .cloudvault terminate-lease u1)
```

## Fee Structure

The platform uses a basis point system for fee calculation:
- **Default platform fee**: 250 basis points (2.5%)
- **10,000 basis points** = 100%

**Example calculation for 10 STX subscription:**
```
Total cost: 10,000,000 microSTX
Platform cut: (10,000,000 × 250) / 10,000 = 250,000 microSTX (0.25 STX)
Host payout: 10,000,000 - 250,000 = 9,750,000 microSTX (9.75 STX)
```

## Security Considerations

1. **No Refund Mechanism**: Terminated leases don't provide refunds for unused time
2. **Fixed Terms**: Only 1-month and 12-month terms are supported
3. **Block Height Timing**: Timing is approximate based on average block production
4. **One Package Per Host**: Each host can only create one package
5. **Client Tally Tracking**: Terminating a lease doesn't decrement the client count, which may cause hosts to reach max capacity prematurely
6. **Platform Administrator**: Set at deployment and cannot be changed

## Known Issues

1. **Block calculation inconsistency**: `extend-lease` uses `u144` while `purchase-storage` uses `u1440` for monthly terms
2. **Client tally not decremented**: When leases are terminated or expire, the client count isn't reduced
3. **No expired lease cleanup**: Expired leases remain in storage indefinitely
4. **Single lease per client-host pair**: A client can only have one lease with each host

## Future Enhancements

- [ ] Implement refund logic for early termination
- [ ] Add grace period for expired leases
- [ ] Support custom term lengths
- [ ] Decrement client tally when leases end
- [ ] Add lease renewal notifications
- [ ] Implement storage usage tracking
- [ ] Add host reputation system
- [ ] Support multiple packages per host
- [ ] Add dispute resolution mechanism

## Development & Testing

### Prerequisites
- Clarinet CLI
- Stacks blockchain node or testnet access

### Testing Commands
```bash
# Run unit tests
clarinet test

# Check contract syntax
clarinet check

# Deploy to testnet
clarinet deploy --testnet
```