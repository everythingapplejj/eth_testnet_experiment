pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IlliniToken} from "../IlliniToken.sol";
import {TokenTimelock} from "../TokenTimelock.sol";

contract TokenTimelockTest is Test {
    IlliniToken token;
    TokenTimelock timelock;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address charlie = makeAddr("charlie");
    uint256 unlockTime;

    function setUp() public {
        vm.warp(1_000_000);
        token = new IlliniToken();
        timelock = new TokenTimelock(address(token));
        token.transfer(alice, 1_000 ether);
        vm.prank(alice);
        token.approve(address(timelock), type(uint256).max);
        unlockTime = block.timestamp + 1 days;
    }

    function _create(address beneficiary) private returns (uint256) {
        vm.prank(alice);
        return timelock.createLock(beneficiary, 100 ether, unlockTime);
    }

    function test_CreatesAndIndexesIndependentLocks() public {
        _create(bob);
        _create(charlie);
        _create(bob);
        assertEq(timelock.getLockCount(), 3);
        uint256[] memory ids = timelock.getBeneficiaryLockIds(bob);
        assertEq(ids.length, 2);
        assertEq(ids[0], 0);
        assertEq(ids[1], 2);
        TokenTimelock.Lock memory created = timelock.getLock(0);
        assertEq(created.depositor, alice);
        assertEq(created.beneficiary, bob);
        assertEq(created.amount, 100 ether);
        assertEq(token.balanceOf(address(timelock)), 300 ether);
    }

    function test_RevertBeforeUnlockTime() public {
        uint256 id = _create(bob);
        vm.warp(unlockTime - 1);
        vm.expectRevert("TokenTimelock: still locked");
        vm.prank(bob);
        timelock.withdraw(id);
    }

    function test_BeneficiaryCanWithdrawAtUnlockTime() public {
        uint256 id = _create(bob);
        vm.warp(unlockTime);
        vm.prank(bob);
        timelock.withdraw(id);
        assertEq(token.balanceOf(bob), 100 ether);
        assertTrue(timelock.getLock(id).withdrawn);
    }

    function test_DepositorCannotWithdrawForBeneficiary() public {
        uint256 id = _create(bob);
        vm.warp(unlockTime);
        vm.expectRevert("TokenTimelock: not beneficiary");
        vm.prank(alice);
        timelock.withdraw(id);
        assertFalse(timelock.getLock(id).withdrawn);
    }

    function test_RevertWhenWithdrawingTwice() public {
        uint256 id = _create(bob);
        vm.warp(unlockTime);
        vm.prank(bob);
        timelock.withdraw(id);
        vm.expectRevert("TokenTimelock: already withdrawn");
        vm.prank(bob);
        timelock.withdraw(id);
    }

    function test_RevertForZeroBeneficiary() public {
        vm.expectRevert("TokenTimelock: zero beneficiary");
        _create(address(0));
    }

    function test_RevertForZeroAmount() public {
        vm.expectRevert("TokenTimeLock: zero amount");
        vm.prank(alice);
        timelock.createLock(bob, 0, unlockTime);
    }

    function test_RevertForPastUnlockTime() public {
        vm.expectRevert("TokenTimelock: unlock must be in future");
        vm.prank(alice);
        timelock.createLock(bob, 100 ether, block.timestamp);
    }

    function test_FailedTransferDoesNotCreateLock() public {
        vm.prank(alice);
        token.approve(address(timelock), 0);
        vm.expectRevert("IlliniToken: insufficient allowance");
        _create(bob);
        assertEq(timelock.getLockCount(), 0);
        assertEq(timelock.getBeneficiaryLockIds(bob).length, 0);
    }
}
