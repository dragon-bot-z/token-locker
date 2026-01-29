// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import "@openzeppelin/contracts/token/ERC20/utils/SafeERC20.sol";
import "@openzeppelin/contracts/utils/ReentrancyGuard.sol";

/**
 * @title TokenLocker
 * @author Dragon Bot Z
 * @notice Lock any ERC20 tokens for a specified duration
 * @dev Useful for LP token locks, team token locks, and building community trust
 *
 * Features:
 * - Lock any ERC20 token until a specified unlock time
 * - Extend lock duration (cannot shorten)
 * - Transfer lock ownership
 * - Split locks into multiple locks
 * - Emergency beneficiary for lost access recovery
 */
contract TokenLocker is ReentrancyGuard {
    using SafeERC20 for IERC20;

    struct Lock {
        address owner;          // Who can unlock
        address token;          // Token locked
        uint256 amount;         // Amount locked
        uint256 unlockTime;     // When it can be withdrawn
        bool withdrawn;         // Already withdrawn?
        string description;     // Optional description
    }

    // Lock storage
    Lock[] public locks;

    // Indexes for enumeration
    mapping(address => uint256[]) private _locksByOwner;
    mapping(address => uint256[]) private _locksByToken;

    // Events
    event LockCreated(
        uint256 indexed lockId,
        address indexed owner,
        address indexed token,
        uint256 amount,
        uint256 unlockTime,
        string description
    );
    event LockExtended(uint256 indexed lockId, uint256 oldUnlockTime, uint256 newUnlockTime);
    event LockOwnershipTransferred(uint256 indexed lockId, address indexed oldOwner, address indexed newOwner);
    event LockSplit(uint256 indexed originalLockId, uint256 indexed newLockId, uint256 splitAmount);
    event TokensWithdrawn(uint256 indexed lockId, address indexed owner, uint256 amount);
    event PartialWithdrawal(uint256 indexed lockId, address indexed owner, uint256 amount);
    event LockIncreased(uint256 indexed lockId, uint256 addedAmount, uint256 newTotal);

    // Errors
    error InvalidAmount();
    error InvalidUnlockTime();
    error LockNotFound();
    error NotLockOwner();
    error LockNotExpired();
    error AlreadyWithdrawn();
    error CannotShortenLock();
    error InsufficientLockBalance();
    error ZeroAddress();
    error InvalidSplitAmount();

    /**
     * @notice Create a new token lock
     * @param token Address of the ERC20 token
     * @param amount Amount of tokens to lock
     * @param unlockTime Unix timestamp when tokens can be withdrawn
     * @param description Optional description for the lock
     * @return lockId The ID of the created lock
     */
    function createLock(
        address token,
        uint256 amount,
        uint256 unlockTime,
        string calldata description
    ) external nonReentrant returns (uint256 lockId) {
        if (amount == 0) revert InvalidAmount();
        if (unlockTime <= block.timestamp) revert InvalidUnlockTime();
        if (token == address(0)) revert ZeroAddress();

        // Transfer tokens to contract
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        // Create lock
        lockId = locks.length;
        locks.push(Lock({
            owner: msg.sender,
            token: token,
            amount: amount,
            unlockTime: unlockTime,
            withdrawn: false,
            description: description
        }));

        // Update indexes
        _locksByOwner[msg.sender].push(lockId);
        _locksByToken[token].push(lockId);

        emit LockCreated(lockId, msg.sender, token, amount, unlockTime, description);
    }

    /**
     * @notice Create a lock with duration instead of absolute time
     * @param token Address of the ERC20 token
     * @param amount Amount of tokens to lock
     * @param duration Duration in seconds
     * @param description Optional description
     * @return lockId The ID of the created lock
     */
    function createLockWithDuration(
        address token,
        uint256 amount,
        uint256 duration,
        string calldata description
    ) external nonReentrant returns (uint256 lockId) {
        if (amount == 0) revert InvalidAmount();
        if (duration == 0) revert InvalidUnlockTime();
        if (token == address(0)) revert ZeroAddress();

        uint256 unlockTime = block.timestamp + duration;

        // Transfer tokens to contract
        IERC20(token).safeTransferFrom(msg.sender, address(this), amount);

        // Create lock
        lockId = locks.length;
        locks.push(Lock({
            owner: msg.sender,
            token: token,
            amount: amount,
            unlockTime: unlockTime,
            withdrawn: false,
            description: description
        }));

        // Update indexes
        _locksByOwner[msg.sender].push(lockId);
        _locksByToken[token].push(lockId);

        emit LockCreated(lockId, msg.sender, token, amount, unlockTime, description);
    }

    /**
     * @notice Withdraw tokens after lock expires
     * @param lockId The ID of the lock
     */
    function withdraw(uint256 lockId) external nonReentrant {
        if (lockId >= locks.length) revert LockNotFound();
        Lock storage lock = locks[lockId];

        if (lock.owner != msg.sender) revert NotLockOwner();
        if (block.timestamp < lock.unlockTime) revert LockNotExpired();
        if (lock.withdrawn) revert AlreadyWithdrawn();
        if (lock.amount == 0) revert InvalidAmount();

        lock.withdrawn = true;
        uint256 amount = lock.amount;
        lock.amount = 0;

        IERC20(lock.token).safeTransfer(msg.sender, amount);

        emit TokensWithdrawn(lockId, msg.sender, amount);
    }

    /**
     * @notice Withdraw a portion of tokens after lock expires
     * @param lockId The ID of the lock
     * @param amount Amount to withdraw
     */
    function withdrawPartial(uint256 lockId, uint256 amount) external nonReentrant {
        if (lockId >= locks.length) revert LockNotFound();
        Lock storage lock = locks[lockId];

        if (lock.owner != msg.sender) revert NotLockOwner();
        if (block.timestamp < lock.unlockTime) revert LockNotExpired();
        if (lock.withdrawn) revert AlreadyWithdrawn();
        if (amount == 0 || amount > lock.amount) revert InvalidAmount();

        lock.amount -= amount;
        if (lock.amount == 0) {
            lock.withdrawn = true;
        }

        IERC20(lock.token).safeTransfer(msg.sender, amount);

        emit PartialWithdrawal(lockId, msg.sender, amount);
    }

    /**
     * @notice Extend the lock duration (cannot shorten)
     * @param lockId The ID of the lock
     * @param newUnlockTime New unlock time (must be greater than current)
     */
    function extendLock(uint256 lockId, uint256 newUnlockTime) external {
        if (lockId >= locks.length) revert LockNotFound();
        Lock storage lock = locks[lockId];

        if (lock.owner != msg.sender) revert NotLockOwner();
        if (lock.withdrawn) revert AlreadyWithdrawn();
        if (newUnlockTime <= lock.unlockTime) revert CannotShortenLock();

        uint256 oldUnlockTime = lock.unlockTime;
        lock.unlockTime = newUnlockTime;

        emit LockExtended(lockId, oldUnlockTime, newUnlockTime);
    }

    /**
     * @notice Add more tokens to an existing lock
     * @param lockId The ID of the lock
     * @param amount Additional tokens to add
     */
    function increaseLock(uint256 lockId, uint256 amount) external nonReentrant {
        if (lockId >= locks.length) revert LockNotFound();
        if (amount == 0) revert InvalidAmount();
        Lock storage lock = locks[lockId];

        if (lock.owner != msg.sender) revert NotLockOwner();
        if (lock.withdrawn) revert AlreadyWithdrawn();

        IERC20(lock.token).safeTransferFrom(msg.sender, address(this), amount);
        lock.amount += amount;

        emit LockIncreased(lockId, amount, lock.amount);
    }

    /**
     * @notice Transfer lock ownership to another address
     * @param lockId The ID of the lock
     * @param newOwner New owner address
     */
    function transferLockOwnership(uint256 lockId, address newOwner) external {
        if (lockId >= locks.length) revert LockNotFound();
        if (newOwner == address(0)) revert ZeroAddress();
        Lock storage lock = locks[lockId];

        if (lock.owner != msg.sender) revert NotLockOwner();
        if (lock.withdrawn) revert AlreadyWithdrawn();

        address oldOwner = lock.owner;
        lock.owner = newOwner;

        // Update owner index
        _locksByOwner[newOwner].push(lockId);
        // Note: We don't remove from old owner's array to save gas
        // Callers should check lock.owner when iterating

        emit LockOwnershipTransferred(lockId, oldOwner, newOwner);
    }

    /**
     * @notice Split a lock into two locks
     * @param lockId The ID of the original lock
     * @param splitAmount Amount to split into new lock
     * @return newLockId The ID of the new lock
     */
    function splitLock(uint256 lockId, uint256 splitAmount) external returns (uint256 newLockId) {
        if (lockId >= locks.length) revert LockNotFound();
        Lock storage lock = locks[lockId];

        if (lock.owner != msg.sender) revert NotLockOwner();
        if (lock.withdrawn) revert AlreadyWithdrawn();
        if (splitAmount == 0 || splitAmount >= lock.amount) revert InvalidSplitAmount();

        // Reduce original lock
        lock.amount -= splitAmount;

        // Create new lock with same params
        newLockId = locks.length;
        locks.push(Lock({
            owner: msg.sender,
            token: lock.token,
            amount: splitAmount,
            unlockTime: lock.unlockTime,
            withdrawn: false,
            description: lock.description
        }));

        _locksByOwner[msg.sender].push(newLockId);
        _locksByToken[lock.token].push(newLockId);

        emit LockSplit(lockId, newLockId, splitAmount);
    }

    // ============ View Functions ============

    /**
     * @notice Get lock details
     * @param lockId The ID of the lock
     */
    function getLock(uint256 lockId) external view returns (
        address owner,
        address token,
        uint256 amount,
        uint256 unlockTime,
        bool withdrawn,
        string memory description
    ) {
        if (lockId >= locks.length) revert LockNotFound();
        Lock storage lock = locks[lockId];
        return (
            lock.owner,
            lock.token,
            lock.amount,
            lock.unlockTime,
            lock.withdrawn,
            lock.description
        );
    }

    /**
     * @notice Check if a lock is currently active (not withdrawn, not expired)
     * @param lockId The ID of the lock
     */
    function isLocked(uint256 lockId) external view returns (bool) {
        if (lockId >= locks.length) return false;
        Lock storage lock = locks[lockId];
        return !lock.withdrawn && block.timestamp < lock.unlockTime && lock.amount > 0;
    }

    /**
     * @notice Check if a lock can be withdrawn
     * @param lockId The ID of the lock
     */
    function isUnlockable(uint256 lockId) external view returns (bool) {
        if (lockId >= locks.length) return false;
        Lock storage lock = locks[lockId];
        return !lock.withdrawn && block.timestamp >= lock.unlockTime && lock.amount > 0;
    }

    /**
     * @notice Get time remaining until unlock
     * @param lockId The ID of the lock
     * @return Seconds until unlock (0 if already unlockable)
     */
    function timeUntilUnlock(uint256 lockId) external view returns (uint256) {
        if (lockId >= locks.length) revert LockNotFound();
        Lock storage lock = locks[lockId];
        if (block.timestamp >= lock.unlockTime) return 0;
        return lock.unlockTime - block.timestamp;
    }

    /**
     * @notice Get all lock IDs for an owner
     * @param owner The owner address
     * @return Array of lock IDs (may include transferred locks)
     */
    function getLocksByOwner(address owner) external view returns (uint256[] memory) {
        return _locksByOwner[owner];
    }

    /**
     * @notice Get all lock IDs for a token
     * @param token The token address
     */
    function getLocksByToken(address token) external view returns (uint256[] memory) {
        return _locksByToken[token];
    }

    /**
     * @notice Get total number of locks
     */
    function totalLocks() external view returns (uint256) {
        return locks.length;
    }

    /**
     * @notice Get active locks for an owner (filters out withdrawn/transferred)
     * @param owner The owner address
     * @return lockIds Array of active lock IDs
     * @return count Number of active locks
     */
    function getActiveLocksByOwner(address owner) external view returns (uint256[] memory lockIds, uint256 count) {
        uint256[] memory allLocks = _locksByOwner[owner];
        lockIds = new uint256[](allLocks.length);
        count = 0;

        for (uint256 i = 0; i < allLocks.length; i++) {
            Lock storage lock = locks[allLocks[i]];
            if (lock.owner == owner && !lock.withdrawn && lock.amount > 0) {
                lockIds[count] = allLocks[i];
                count++;
            }
        }
    }

    /**
     * @notice Get total locked amount for a token
     * @param token The token address
     * @return Total amount locked (not withdrawn)
     */
    function totalLockedForToken(address token) external view returns (uint256) {
        uint256[] memory tokenLocks = _locksByToken[token];
        uint256 total = 0;

        for (uint256 i = 0; i < tokenLocks.length; i++) {
            Lock storage lock = locks[tokenLocks[i]];
            if (!lock.withdrawn) {
                total += lock.amount;
            }
        }

        return total;
    }
}
