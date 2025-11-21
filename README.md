# Quantum Vault Protocol

A sophisticated yield optimization protocol for sBTC (Stacks Bitcoin) featuring auto-reinvestment capabilities, multi-vault support, and robust risk management.

## Overview

Quantum Vault Protocol is a DeFi aggregator that allows users to deposit sBTC into various investment vaults, automatically optimize yields through compounding, and manage risk across multiple strategies. The protocol employs a share-based accounting system to fairly distribute yields among participants.

## Key Features

### 🔐 Multi-Vault Architecture
- Support for unlimited investment vaults with different risk profiles (1-10 scale)
- Each vault can target different DeFi protocols
- Individual APY tracking per vault
- Vault pause/resume functionality for risk management

### 💰 Fair Share-Based Distribution
- Dynamic share calculation based on capital contribution
- Proportional yield distribution
- Automated share rebalancing on deposits/withdrawals

### 🔄 Auto-Reinvestment System
- Automated yield compounding
- Performance fee on profits (default: 10%)
- Configurable auto-reinvest toggle

### 👥 Role-Based Access Control
- **Vault Administrator**: Full protocol control
- **Authorized Executors**: Can perform harvest operations
- **Participants**: Standard users who deposit capital

## Core Concepts

### Ownership Units (Shares)
When participants deposit capital, they receive ownership units representing their proportional stake in the vault:
```
ownership_units = (capital × total_units) ÷ total_capital
```

### Fee Structure
1. **Platform Fee**: Charged on deposits (default: 2.5%)
   - Deducted from initial deposit
   - Max limit: 10%

2. **Profit Share**: Charged on yield reinvestment (default: 10%)
   - Only applied to earned profits
   - Max limit: 20%

## Main Functions

### For Participants

#### `allocate-capital`
Deposit sBTC into a specific vault.
```clarity
(allocate-capital (vault-id uint) (capital uint))
```
- Returns: `{ownership-units, net-capital, platform-fee}`
- Platform fee is automatically deducted

#### `redeem-capital`
Withdraw capital by burning ownership units.
```clarity
(redeem-capital (vault-id uint) (ownership-units uint))
```
- Returns: `{capital, ownership-units}`
- Redeems proportional share of vault capital

#### `reinvest-yield`
Compound accrued yields back into the vault.
```clarity
(reinvest-yield (vault-id uint))
```
- Returns: `{reinvested, profit-share, new-units}`
- Increases ownership units without new capital

### For Administrators

#### `initialize-vault`
Create a new investment vault.
```clarity
(initialize-vault 
  (vault-id uint)
  (name (string-ascii 50))
  (protocol (string-ascii 30))
  (apy uint)
  (risk-score uint))
```
- Risk score: 1 (lowest) to 10 (highest)
- APY: Basis points (e.g., 1500 = 15%)

#### `modify-vault-apy`
Update the APY of an existing vault.
```clarity
(modify-vault-apy (vault-id uint) (updated-apy uint))
```

#### `suspend-vault` / `reactivate-vault`
Pause or resume vault operations.
```clarity
(suspend-vault (vault-id uint))
(reactivate-vault (vault-id uint))
```

#### `configure-platform-fee` / `configure-profit-share`
Adjust protocol fees.
```clarity
(configure-platform-fee (updated-fee uint))
(configure-profit-share (updated-fee uint))
```

#### `authorize-executor` / `revoke-executor`
Manage harvest execution permissions.
```clarity
(authorize-executor (executor principal))
(revoke-executor (executor principal))
```

### For Executors

#### `execute-harvest`
Record harvest operations and update vault state.
```clarity
(execute-harvest (vault-id uint) (yield-amount uint))
```
- Can be called by administrators or authorized executors

## Read-Only Functions

### Query Functions
- `get-investment-vault (vault-id)` - Retrieve vault details
- `get-participant-position (participant, vault-id)` - Get user position
- `get-vault-reserves (vault-id)` - Check vault totals
- `get-participant-aggregate-capital (participant)` - Total user capital across all vaults
- `get-aggregate-locked-capital ()` - Protocol-wide TVL

### Calculation Functions
- `compute-ownership-units (capital, vault-id)` - Preview shares for deposit
- `compute-redemption-capital (ownership-units, vault-id)` - Preview withdrawal amount
- `get-platform-fee-rate ()` - Current platform fee
- `get-profit-share-rate ()` - Current performance fee
- `is-authorized-executor (participant)` - Check executor status

## Error Codes

| Code | Error | Description |
|------|-------|-------------|
| u100 | `err-admin-only` | Caller is not vault administrator |
| u101 | `err-not-found` | Vault or position not found |
| u102 | `err-insufficient-funds` | Insufficient balance |
| u103 | `err-invalid-parameter` | Invalid input parameter |
| u104 | `err-vault-suspended` | Vault is paused |
| u105 | `err-unauthorized` | Unauthorized access |
| u106 | `err-already-exists` | Vault ID already in use |
| u107 | `err-slippage-exceeded` | Transaction slippage too high |

## Security Features

### Input Validation
- Non-zero vault IDs required
- Non-empty vault names and protocols
- APY capped at 1000% (u100000)
- Risk scores limited to 1-10
- Fee percentages have maximum limits

### Access Control
- Owner-only administrative functions
- Executor authorization system
- Per-vault pause mechanism

### Economic Safety
- Share-based accounting prevents dilution attacks
- Fee limits prevent excessive extraction
- Vault reserves validation on withdrawals

## Usage Example

```clarity
;; 1. Administrator creates a vault
(contract-call? .quantum-vault initialize-vault 
  u1 
  "Conservative sBTC" 
  "Staking Protocol" 
  u1200  ;; 12% APY
  u3)    ;; Risk score: 3/10

;; 2. User deposits 1000 sBTC
(contract-call? .quantum-vault allocate-capital u1 u1000000000)
;; Receives ownership units, pays 2.5% platform fee

;; 3. Time passes, yields accrue...

;; 4. User compounds their yields
(contract-call? .quantum-vault reinvest-yield u1)
;; Pays 10% performance fee, increases ownership units

;; 5. User withdraws half their position
(contract-call? .quantum-vault redeem-capital u1 u500)
;; Receives proportional capital back
```

## Development & Testing

### Prerequisites
- Clarity CLI or Clarinet for testing
- Stacks blockchain testnet access

### Deployment Checklist
1. Deploy contract to testnet
2. Initialize first vault
3. Authorize keepers/executors
4. Set appropriate fee levels
5. Test deposit/withdrawal flows
6. Enable auto-reinvest if desired

## Best Practices

### For Administrators
- Regularly update vault APYs based on actual performance
- Monitor vault TVL and adjust strategies accordingly
- Pause vaults immediately if underlying protocol issues arise
- Keep executor list minimal and trusted

### For Participants
- Review vault risk scores before depositing
- Understand fee structure impact on returns
- Compound regularly for optimal yields
- Diversify across multiple vaults

## Future Enhancements

Potential upgrades for future versions:
- Integration with actual sBTC protocols
- Slippage protection mechanisms
- Time-locked deposits for higher yields
- Governance token distribution
- Emergency withdrawal functionality
- Multi-signature admin controls
