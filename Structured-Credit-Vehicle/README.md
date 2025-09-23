# Collateral Debt Obligation (CDO) Smart Contract

## Overview

This is a comprehensive Clarity smart contract implementing a Collateral Debt Obligation (CDO) with multiple tranches, waterfall payment distribution, and risk management features. The contract enables structured finance on the Stacks blockchain by pooling debt securities and creating investment tranches with varying risk-return profiles.

## Features

### Core Functionality

- **Multi-Tranche Structure**: Three investment tranches with different risk-return profiles
  - Senior Tranche: Lowest risk, 3% interest rate, highest payment priority
  - Mezzanine Tranche: Medium risk, 6% interest rate, medium payment priority
  - Equity Tranche: Highest risk, 12% interest rate, lowest payment priority

- **Asset Pool Management**: Add and manage underlying debt securities with:
  - Face value tracking
  - Interest rate calculation
  - Credit rating system (1-10 scale)
  - Maturity date management
  - Default marking with recovery rate

- **Waterfall Payment Distribution**: Automatic payment distribution following priority hierarchy
  - Senior tranche paid first
  - Mezzanine tranche paid second
  - Equity tranche paid last (residual claims)

- **Interest Calculation**: Automated interest accrual using simple interest formula with daily compounding

- **Investment Management**: 
  - Invest in specific tranches
  - Track individual investor positions
  - Claim accumulated interest
  - Withdraw investments at maturity

### Security Features

- Owner-only administrative controls
- Authorized manager system for delegated operations
- Input validation on all public functions
- Pool status management (Active, Closed, Defaulted)
- Emergency stop functionality

## Architecture

### Constants

**Tranche Types**
- `SENIOR-TRANCHE`: u1
- `MEZZANINE-TRANCHE`: u2
- `EQUITY-TRANCHE`: u3

**Pool Status**
- `POOL-ACTIVE`: u1
- `POOL-CLOSED`: u2
- `POOL-DEFAULTED`: u3

### Data Structures

**Pool Assets Map**
Stores information about underlying debt securities:
- Issuer principal
- Face value and current value
- Interest rate (basis points)
- Maturity date
- Credit rating
- Default status
- Last payment timestamp

**Tranches Map**
Stores tranche-level information:
- Total capacity
- Current investment amount
- Interest rate
- Payment priority
- Accumulated interest
- Last payment timestamp

**Investor Positions Map**
Tracks individual investor positions per tranche:
- Investment amount
- Entry time
- Accumulated interest
- Last claim time

**Total Investor Balances Map**
Aggregates investor activity:
- Total invested across all tranches
- Total earned interest

## Usage

### Deployment and Initialization

1. Deploy the contract
2. Initialize the pool with maturity period:

```clarity
(contract-call? .cdo-contract initialize-pool u52560) ;; ~1 year in blocks
```

### Adding Pool Assets

Authorized managers or owner can add debt securities to the pool:

```clarity
(contract-call? .cdo-contract add-pool-asset
  'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7  ;; issuer
  u1000000                                      ;; face-value
  u500                                          ;; 5% interest rate
  u105120                                       ;; maturity date (block height)
  u3                                            ;; credit rating (AA)
)
```

### Investing in Tranches

Investors can allocate capital to specific tranches:

```clarity
(contract-call? .cdo-contract invest-in-tranche SENIOR-TRANCHE u5000000)
```

### Distributing Payments

Authorized parties trigger waterfall distribution:

```clarity
(contract-call? .cdo-contract distribute-payments)
```

### Claiming Interest

Investors claim their accumulated interest:

```clarity
(contract-call? .cdo-contract claim-interest SENIOR-TRANCHE)
```

### Withdrawing Investment

After maturity, investors can withdraw principal:

```clarity
(contract-call? .cdo-contract withdraw-investment SENIOR-TRANCHE u5000000)
```

## Interest Calculation

The contract uses a simple interest formula:

```
Interest = (Principal × Rate × Time) / (10,000 × 365)
```

Where:
- Principal: Investment amount
- Rate: Interest rate in basis points (e.g., 300 = 3%)
- Time: Number of blocks since last claim
- 10,000: Basis point divisor
- 365: Periods per year (daily compounding)

## Administrative Functions

### Authorization Management

Add authorized manager:
```clarity
(contract-call? .cdo-contract add-authorized-manager 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
```

Remove authorized manager:
```clarity
(contract-call? .cdo-contract remove-authorized-manager 'SP2J6ZY48GV1EZ5V2V5RB9MP66SW86PYKKNRV9EJ7)
```

### Pool Management

Close pool:
```clarity
(contract-call? .cdo-contract close-pool)
```

Emergency stop (marks pool as defaulted):
```clarity
(contract-call? .cdo-contract emergency-stop)
```

### Asset Default Management

Mark an asset as defaulted with recovery rate:
```clarity
(contract-call? .cdo-contract mark-asset-default u1 u5000) ;; 50% recovery
```

## Read-Only Functions

### Pool Information
```clarity
(contract-call? .cdo-contract get-pool-info)
```

Returns: Pool initialization status, status, total value, timestamps

### Tranche Information
```clarity
(contract-call? .cdo-contract get-tranche-info SENIOR-TRANCHE)
```

Returns: Capacity, investment, interest rate, priority, accumulated interest

### Investor Position
```clarity
(contract-call? .cdo-contract get-investor-position 'SP2J6... SENIOR-TRANCHE)
```

Returns: Investment amount, entry time, accumulated interest, last claim time

### Asset Information
```clarity
(contract-call? .cdo-contract get-asset-info u1)
```

Returns: Complete asset details including default status

### Pool Metrics

Pool utilization by tranche:
```clarity
(contract-call? .cdo-contract get-pool-utilization)
```

Pool yield calculation:
```clarity
(contract-call? .cdo-contract calculate-pool-yield)
```

Time remaining to maturity:
```clarity
(contract-call? .cdo-contract get-time-to-maturity)
```

## Error Codes

- `u100`: Owner only operation
- `u101`: Not authorized
- `u102`: Invalid amount
- `u103`: Insufficient balance
- `u104`: Tranche not found
- `u105`: Pool closed
- `u106`: Invalid tranche
- `u107`: Already initialized
- `u108`: Not initialized
- `u109`: Invalid maturity
- `u110`: Distribution failed
- `u111`: Asset not found
- `u112`: Invalid rating
- `u113`: Invalid principal
- `u114`: Invalid rate