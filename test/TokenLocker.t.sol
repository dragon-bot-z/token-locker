// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

import "forge-std/Test.sol";
import "../src/TokenLocker.sol";
import "@openzeppelin/contracts/token/ERC20/ERC20.sol";

contract MockERC20 is ERC20 {
    constructor() ERC20("Mock Token", "MOCK") {
        _mint(msg.sender, 1_000_000 ether);
    }

    function mint(address to, uint256 amount) external {
        _mint(to, amount);
    }
}

contract TokenLockerTest is Test {
    TokenLocker public locker;
    MockERC20 public token;

    address public alice = makeAddr("alice");
    address public bob = makeAddr("bob");
    address public carol = makeAddr("carol");

    uint256 constant LOCK_AMOUNT = 1000 ether;
    uint256 constant ONE_YEAR = 365 days;

    function setUp() public {
        locker = new TokenLocker();
        token = new MockERC20();

        // Give tokens to users
        token.transfer(alice, 100_000 ether);
        token.transfer(bob, 100_000 ether);
    }

    // ============ Create Lock Tests ============

    function test_createLock() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);

        uint256 unlockTime = block.timestamp + ONE_YEAR;
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            unlockTime,
            "Team tokens"
        );
        vm.stopPrank();

        assertEq(lockId, 0);
        assertEq(locker.totalLocks(), 1);

        (
            address owner,
            address lockToken,
            uint256 amount,
            uint256 unlock,
            bool withdrawn,
            string memory desc
        ) = locker.getLock(0);

        assertEq(owner, alice);
        assertEq(lockToken, address(token));
        assertEq(amount, LOCK_AMOUNT);
        assertEq(unlock, unlockTime);
        assertFalse(withdrawn);
        assertEq(desc, "Team tokens");

        // Tokens transferred to locker
        assertEq(token.balanceOf(address(locker)), LOCK_AMOUNT);
    }

    function test_createLockWithDuration() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);

        uint256 duration = 30 days;
        uint256 lockId = locker.createLockWithDuration(
            address(token),
            LOCK_AMOUNT,
            duration,
            "30 day lock"
        );
        vm.stopPrank();

        (, , , uint256 unlockTime, , ) = locker.getLock(lockId);
        assertEq(unlockTime, block.timestamp + duration);
    }

    function test_createLock_RevertInvalidAmount() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);

        vm.expectRevert(TokenLocker.InvalidAmount.selector);
        locker.createLock(address(token), 0, block.timestamp + ONE_YEAR, "");
        vm.stopPrank();
    }

    function test_createLock_RevertInvalidUnlockTime() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);

        vm.expectRevert(TokenLocker.InvalidUnlockTime.selector);
        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp, "");
        vm.stopPrank();
    }

    function test_createLock_RevertZeroAddress() public {
        vm.startPrank(alice);

        vm.expectRevert(TokenLocker.ZeroAddress.selector);
        locker.createLock(address(0), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        vm.stopPrank();
    }

    // ============ Withdraw Tests ============

    function test_withdraw() public {
        // Create lock
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );

        // Can't withdraw before unlock
        vm.expectRevert(TokenLocker.LockNotExpired.selector);
        locker.withdraw(lockId);

        // Fast forward past unlock
        vm.warp(block.timestamp + ONE_YEAR + 1);

        // Now can withdraw
        uint256 balanceBefore = token.balanceOf(alice);
        locker.withdraw(lockId);
        uint256 balanceAfter = token.balanceOf(alice);

        assertEq(balanceAfter - balanceBefore, LOCK_AMOUNT);

        // Lock marked as withdrawn
        (, , uint256 amount, , bool withdrawn, ) = locker.getLock(lockId);
        assertTrue(withdrawn);
        assertEq(amount, 0);

        vm.stopPrank();
    }

    function test_withdraw_RevertNotOwner() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );
        vm.stopPrank();

        vm.warp(block.timestamp + ONE_YEAR + 1);

        vm.prank(bob);
        vm.expectRevert(TokenLocker.NotLockOwner.selector);
        locker.withdraw(lockId);
    }

    function test_withdraw_RevertAlreadyWithdrawn() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );

        vm.warp(block.timestamp + ONE_YEAR + 1);
        locker.withdraw(lockId);

        vm.expectRevert(TokenLocker.AlreadyWithdrawn.selector);
        locker.withdraw(lockId);

        vm.stopPrank();
    }

    function test_withdrawPartial() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );

        vm.warp(block.timestamp + ONE_YEAR + 1);

        // Withdraw half
        locker.withdrawPartial(lockId, LOCK_AMOUNT / 2);
        (, , uint256 remaining, , bool withdrawn, ) = locker.getLock(lockId);
        assertEq(remaining, LOCK_AMOUNT / 2);
        assertFalse(withdrawn);

        // Withdraw rest
        locker.withdrawPartial(lockId, LOCK_AMOUNT / 2);
        (, , uint256 finalAmount, , bool finalWithdrawn, ) = locker.getLock(lockId);
        assertEq(finalAmount, 0);
        assertTrue(finalWithdrawn);

        vm.stopPrank();
    }

    // ============ Extend Lock Tests ============

    function test_extendLock() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 originalUnlock = block.timestamp + ONE_YEAR;
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            originalUnlock,
            ""
        );

        // Extend by another year
        uint256 newUnlock = originalUnlock + ONE_YEAR;
        locker.extendLock(lockId, newUnlock);

        (, , , uint256 unlockTime, , ) = locker.getLock(lockId);
        assertEq(unlockTime, newUnlock);

        vm.stopPrank();
    }

    function test_extendLock_RevertCannotShorten() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 originalUnlock = block.timestamp + ONE_YEAR;
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            originalUnlock,
            ""
        );

        vm.expectRevert(TokenLocker.CannotShortenLock.selector);
        locker.extendLock(lockId, originalUnlock - 1 days);

        vm.stopPrank();
    }

    // ============ Increase Lock Tests ============

    function test_increaseLock() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT * 2);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );

        // Add more tokens
        locker.increaseLock(lockId, LOCK_AMOUNT);

        (, , uint256 amount, , , ) = locker.getLock(lockId);
        assertEq(amount, LOCK_AMOUNT * 2);

        vm.stopPrank();
    }

    // ============ Transfer Ownership Tests ============

    function test_transferLockOwnership() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );

        // Transfer to bob
        locker.transferLockOwnership(lockId, bob);
        vm.stopPrank();

        (address owner, , , , , ) = locker.getLock(lockId);
        assertEq(owner, bob);

        // Alice can no longer withdraw
        vm.warp(block.timestamp + ONE_YEAR + 1);

        vm.prank(alice);
        vm.expectRevert(TokenLocker.NotLockOwner.selector);
        locker.withdraw(lockId);

        // Bob can withdraw
        vm.prank(bob);
        locker.withdraw(lockId);
    }

    function test_transferLockOwnership_RevertZeroAddress() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );

        vm.expectRevert(TokenLocker.ZeroAddress.selector);
        locker.transferLockOwnership(lockId, address(0));

        vm.stopPrank();
    }

    // ============ Split Lock Tests ============

    function test_splitLock() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            "Original"
        );

        // Split 400 into new lock
        uint256 splitAmount = 400 ether;
        uint256 newLockId = locker.splitLock(lockId, splitAmount);
        vm.stopPrank();

        // Check original lock
        (, , uint256 originalAmount, , , ) = locker.getLock(lockId);
        assertEq(originalAmount, LOCK_AMOUNT - splitAmount);

        // Check new lock
        (
            address newOwner,
            address newToken,
            uint256 newAmount,
            uint256 newUnlock,
            ,
            string memory newDesc
        ) = locker.getLock(newLockId);
        assertEq(newOwner, alice);
        assertEq(newToken, address(token));
        assertEq(newAmount, splitAmount);
        assertEq(newUnlock, block.timestamp + ONE_YEAR);
        assertEq(newDesc, "Original");
    }

    function test_splitLock_RevertInvalidAmount() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );

        // Can't split 0
        vm.expectRevert(TokenLocker.InvalidSplitAmount.selector);
        locker.splitLock(lockId, 0);

        // Can't split entire amount
        vm.expectRevert(TokenLocker.InvalidSplitAmount.selector);
        locker.splitLock(lockId, LOCK_AMOUNT);

        vm.stopPrank();
    }

    // ============ View Function Tests ============

    function test_isLocked() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );
        vm.stopPrank();

        // Should be locked
        assertTrue(locker.isLocked(lockId));
        assertFalse(locker.isUnlockable(lockId));

        // After time passes
        vm.warp(block.timestamp + ONE_YEAR + 1);

        assertFalse(locker.isLocked(lockId));
        assertTrue(locker.isUnlockable(lockId));

        // After withdrawal
        vm.prank(alice);
        locker.withdraw(lockId);

        assertFalse(locker.isLocked(lockId));
        assertFalse(locker.isUnlockable(lockId));
    }

    function test_timeUntilUnlock() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        uint256 lockId = locker.createLock(
            address(token),
            LOCK_AMOUNT,
            block.timestamp + ONE_YEAR,
            ""
        );
        vm.stopPrank();

        assertEq(locker.timeUntilUnlock(lockId), ONE_YEAR);

        vm.warp(block.timestamp + ONE_YEAR / 2);
        assertEq(locker.timeUntilUnlock(lockId), ONE_YEAR / 2);

        vm.warp(block.timestamp + ONE_YEAR);
        assertEq(locker.timeUntilUnlock(lockId), 0);
    }

    function test_getLocksByOwner() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT * 3);

        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        vm.stopPrank();

        uint256[] memory aliceLocks = locker.getLocksByOwner(alice);
        assertEq(aliceLocks.length, 3);
        assertEq(aliceLocks[0], 0);
        assertEq(aliceLocks[1], 1);
        assertEq(aliceLocks[2], 2);
    }

    function test_getActiveLocksByOwner() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT * 3);

        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        uint256 toWithdraw = locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");

        vm.warp(block.timestamp + ONE_YEAR + 1);
        locker.withdraw(toWithdraw);

        (uint256[] memory active, uint256 count) = locker.getActiveLocksByOwner(alice);
        assertEq(count, 2);
        assertEq(active[0], 0);
        assertEq(active[1], 1);

        vm.stopPrank();
    }

    function test_totalLockedForToken() public {
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT * 3);

        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "");
        vm.stopPrank();

        assertEq(locker.totalLockedForToken(address(token)), LOCK_AMOUNT * 3);
    }

    // ============ Multiple Users Tests ============

    function test_multipleUsersLocking() public {
        // Alice locks
        vm.startPrank(alice);
        token.approve(address(locker), LOCK_AMOUNT);
        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + ONE_YEAR, "Alice");
        vm.stopPrank();

        // Bob locks
        vm.startPrank(bob);
        token.approve(address(locker), LOCK_AMOUNT);
        locker.createLock(address(token), LOCK_AMOUNT, block.timestamp + 2 * ONE_YEAR, "Bob");
        vm.stopPrank();

        assertEq(locker.totalLocks(), 2);
        assertEq(locker.totalLockedForToken(address(token)), LOCK_AMOUNT * 2);

        uint256[] memory aliceLocks = locker.getLocksByOwner(alice);
        uint256[] memory bobLocks = locker.getLocksByOwner(bob);

        assertEq(aliceLocks.length, 1);
        assertEq(bobLocks.length, 1);
        assertEq(aliceLocks[0], 0);
        assertEq(bobLocks[0], 1);
    }

    // ============ Edge Cases ============

    function test_getLock_RevertNotFound() public {
        vm.expectRevert(TokenLocker.LockNotFound.selector);
        locker.getLock(999);
    }

    function test_isLocked_nonexistent() public {
        assertFalse(locker.isLocked(999));
    }

    function testFuzz_createAndWithdraw(uint256 amount, uint256 duration) public {
        amount = bound(amount, 1, 100_000 ether);
        duration = bound(duration, 1, 10 * 365 days);

        vm.startPrank(alice);
        token.approve(address(locker), amount);
        uint256 lockId = locker.createLockWithDuration(
            address(token),
            amount,
            duration,
            ""
        );

        vm.warp(block.timestamp + duration + 1);

        uint256 balanceBefore = token.balanceOf(alice);
        locker.withdraw(lockId);
        uint256 balanceAfter = token.balanceOf(alice);

        assertEq(balanceAfter - balanceBefore, amount);
        vm.stopPrank();
    }
}
