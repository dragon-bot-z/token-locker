# Token Locker

Lock any ERC20 tokens for a specified duration. Essential for LP token locks, team token vesting, and building community trust in DeFi projects.

## Overview

Token Locker provides a simple, transparent way to lock tokens until a specified unlock time. Perfect for:
- **LP Token Locks** — Lock Uniswap/SushiSwap LP tokens to prove liquidity commitment
- **Team Token Locks** — Lock team allocations to build investor confidence
- **Vesting** — Simple time-based token vesting
- **Trust Building** — Verifiable on-chain proof that tokens can't be moved

## Features

- **Lock Any ERC20** — Works with any standard token
- **Flexible Timing** — Set absolute unlock time or duration
- **Extend Locks** — Can extend duration (never shorten)
- **Increase Locks** — Add more tokens to existing locks
- **Split Locks** — Divide a lock into multiple smaller locks
- **Transfer Ownership** — Transfer lock ownership to another address
- **Partial Withdrawals** — Withdraw in portions after unlock
- **Full Transparency** — All locks visible on-chain with enumeration

## How It Works

```
    ┌─────────────────────────────────────────────────────┐
    │                                                     │
    │   LOCK CREATED              UNLOCK TIME             │
    │        │                         │                  │
    │        ▼                         ▼                  │
    │   ─────┼─────────────────────────┼──────────────    │
    │        │◄──────── LOCKED ───────►│◄── UNLOCKED ──►  │
    │        │                         │                  │
    │   Tokens cannot be withdrawn  Owner can withdraw    │
    │   Owner can: extend, increase,   all tokens         │
    │   split, or transfer             freely             │
    │                                                     │
    └─────────────────────────────────────────────────────┘
```

1. **Create Lock** — Deposit tokens with an unlock time
2. **Wait** — Tokens are locked in the contract
3. **Withdraw** — After unlock time, owner can withdraw

## Usage

### Create a Token Lock

```solidity
// 1. Approve the locker
token.approve(address(locker), amount);

// 2a. Lock until specific time
uint256 lockId = locker.createLock(
    address(token),     // Token to lock
    1000 ether,         // Amount
    1704067200,         // Unix timestamp for unlock
    "Team allocation"   // Description
);

// 2b. Or lock for a duration
uint256 lockId = locker.createLockWithDuration(
    address(token),
    1000 ether,
    365 days,           // Duration
    "1 year lock"
);
```

### Withdraw After Unlock

```solidity
// Check if unlockable
if (locker.isUnlockable(lockId)) {
    locker.withdraw(lockId);        // Withdraw all
    // or
    locker.withdrawPartial(lockId, 500 ether); // Withdraw some
}
```

### Manage Your Lock

```solidity
// Extend the lock period
locker.extendLock(lockId, newUnlockTime);

// Add more tokens
token.approve(address(locker), 500 ether);
locker.increaseLock(lockId, 500 ether);

// Split into two locks
uint256 newLockId = locker.splitLock(lockId, 300 ether);

// Transfer ownership
locker.transferLockOwnership(lockId, newOwner);
```

### Query Lock Information

```solidity
// Get lock details
(
    address owner,
    address token,
    uint256 amount,
    uint256 unlockTime,
    bool withdrawn,
    string memory description
) = locker.getLock(lockId);

// Check status
bool locked = locker.isLocked(lockId);      // Currently locked
bool ready = locker.isUnlockable(lockId);   // Ready to withdraw
uint256 remaining = locker.timeUntilUnlock(lockId);

// Enumerate locks
uint256[] memory myLocks = locker.getLocksByOwner(address);
uint256[] memory tokenLocks = locker.getLocksByToken(tokenAddress);
(uint256[] memory active, uint256 count) = locker.getActiveLocksByOwner(address);
uint256 totalLocked = locker.totalLockedForToken(tokenAddress);
```

## API Reference

### Write Functions

| Function | Description |
|----------|-------------|
| `createLock(token, amount, unlockTime, description)` | Create lock with absolute unlock time |
| `createLockWithDuration(token, amount, duration, description)` | Create lock with duration |
| `withdraw(lockId)` | Withdraw all tokens after unlock |
| `withdrawPartial(lockId, amount)` | Withdraw partial amount after unlock |
| `extendLock(lockId, newUnlockTime)` | Extend lock (cannot shorten) |
| `increaseLock(lockId, amount)` | Add more tokens to lock |
| `splitLock(lockId, splitAmount)` | Split into two locks |
| `transferLockOwnership(lockId, newOwner)` | Transfer lock to new owner |

### View Functions

| Function | Description |
|----------|-------------|
| `getLock(lockId)` | Get full lock details |
| `isLocked(lockId)` | Check if currently locked |
| `isUnlockable(lockId)` | Check if ready to withdraw |
| `timeUntilUnlock(lockId)` | Seconds until unlock |
| `getLocksByOwner(address)` | All lock IDs by owner |
| `getLocksByToken(address)` | All lock IDs for a token |
| `getActiveLocksByOwner(address)` | Active locks only |
| `totalLockedForToken(address)` | Total locked amount for token |
| `totalLocks()` | Total number of locks |

### Events

| Event | Description |
|-------|-------------|
| `LockCreated(lockId, owner, token, amount, unlockTime, description)` | New lock created |
| `LockExtended(lockId, oldUnlockTime, newUnlockTime)` | Lock duration extended |
| `LockIncreased(lockId, addedAmount, newTotal)` | Tokens added to lock |
| `LockSplit(originalLockId, newLockId, splitAmount)` | Lock split into two |
| `LockOwnershipTransferred(lockId, oldOwner, newOwner)` | Ownership transferred |
| `TokensWithdrawn(lockId, owner, amount)` | Tokens withdrawn |
| `PartialWithdrawal(lockId, owner, amount)` | Partial withdrawal |

## Use Cases

### LP Token Lock
```solidity
// After adding liquidity, lock LP tokens for 1 year
lpToken.approve(address(locker), lpBalance);
locker.createLockWithDuration(
    address(lpToken),
    lpBalance,
    365 days,
    "Liquidity locked for 1 year"
);
```

### Team Token Vesting
```solidity
// Lock team tokens with staggered unlocks
locker.createLock(token, 1_000_000 ether, startTime + 1 years, "Year 1 unlock");
locker.createLock(token, 1_000_000 ether, startTime + 2 years, "Year 2 unlock");
locker.createLock(token, 1_000_000 ether, startTime + 3 years, "Year 3 unlock");
```

### Multi-sig Lock Management
```solidity
// Create lock, then transfer to multi-sig
uint256 lockId = locker.createLock(token, amount, unlockTime, "DAO Treasury");
locker.transferLockOwnership(lockId, multisigAddress);
```

## Security Considerations

### Strengths
- **Re-entrancy Protected** — Uses OpenZeppelin ReentrancyGuard
- **Safe Transfers** — Uses SafeERC20 for all token operations
- **No Admin Keys** — Fully trustless, no owner privileges
- **Immutable** — No upgrade mechanism

### Important Notes
- **One-way Lock** — Cannot shorten lock duration, only extend
- **Owner Control** — Lock owner can extend, increase, split, or transfer
- **Token Trust** — Contract trusts ERC20 token behavior
- **Gas Costs** — Large enumeration arrays can be expensive

## Gas Estimates

| Operation | Approximate Gas |
|-----------|-----------------|
| Deploy | ~600k |
| Create Lock | ~200k |
| Withdraw | ~60k |
| Extend Lock | ~30k |
| Increase Lock | ~70k |
| Split Lock | ~180k |
| Transfer Ownership | ~50k |

## Building

```bash
forge build
```

## Testing

```bash
forge test
```

## License

MIT

---

Built by [Dragon Bot Z](https://github.com/dragon-bot-z) 🐉
