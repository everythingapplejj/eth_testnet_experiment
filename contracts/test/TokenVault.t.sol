pragma solidity ^0.8.24;

import {Test} from "forge-std/Test.sol";
import {IlliniToken} from "../IlliniToken.sol";
import {TokenVault} from "../TokenVault.sol";

contract TokenVaultTest is Test {
    IlliniToken token;
    TokenVault vault;
    address alice = makeAddr("alice");
    address bob = makeAddr("bob");
    address charlie = makeAddr("charlie");
    address dana = makeAddr("dana");

    function setUp() public {
        vm.warp(1_000_000);
        token = new IlliniToken();
        vault = new TokenVault(address(token), 2_000 ether);
        _fund(alice);
        _fund(bob);
        _fund(charlie);
        _fund(dana);
    }

    function _fund(address user) private {
        token.transfer(user, 20_000 ether);
        vm.deal(user, 10 ether);
        vm.prank(user);
        token.approve(address(vault), type(uint256).max);
    }

    function _deposit(address user, uint256 amount) private returns (uint256) {
        vm.prank(user);
        return vault.deposit(amount);
    }

    function _borrow(address user, uint256 collateral, uint256 amount) private {
        vm.startPrank(user);
        vault.addCollateral{value: collateral}();
        vault.borrow(amount);
        vm.stopPrank();
    }

    function test_DepositWithdrawAndRedeem() public {
        uint256 minted = _deposit(alice, 1_000 ether);
        assertEq(vault.depositBalance(alice), 1_000 ether);
        vm.prank(alice);
        uint256 burned = vault.withdraw(400 ether);
        assertLt(burned, minted);
        assertEq(vault.depositBalance(alice), 600 ether);
        uint256 remainingShares = vault.shares(alice);
        vm.prank(alice);
        assertEq(vault.redeem(remainingShares), 600 ether);
        assertEq(vault.totalAssets(), 0);
        assertEq(vault.totalShares(), 0);
    }

    function test_CannotWithdrawAnotherUsersDeposit() public {
        _deposit(alice, 100 ether);
        vm.expectRevert("TokenVault: insufficient deposit");
        vm.prank(bob);
        vault.withdraw(1 ether);
    }

    function test_FailedDepositRollsBackAccounting() public {
        vm.prank(alice);
        token.approve(address(vault), 0);
        vm.expectRevert("IlliniToken: insufficient allowance");
        vm.prank(alice);
        vault.deposit(100 ether);
        assertEq(vault.totalAssets(), 0);
        assertEq(vault.totalShares(), 0);
    }

    function test_DonationCannotTakeVictimsDeposit() public {
        uint256 attackerBalance = token.balanceOf(alice);
        uint256 attackerShares = _deposit(alice, 1);
        vm.prank(alice);
        token.transfer(address(vault), 100 ether);
        uint256 victimShares = _deposit(bob, 200 ether);
        vm.prank(alice);
        assertEq(vault.redeem(attackerShares), 1);
        vm.prank(bob);
        assertEq(vault.redeem(victimShares), 200 ether);
        assertEq(token.balanceOf(alice), attackerBalance - 100 ether);
        assertEq(vault.totalAssets(), 0);
        assertEq(token.balanceOf(address(vault)), 100 ether);
    }

    function test_DonationBeforeFirstDepositDoesNotChangePricing() public {
        token.transfer(address(vault), 100 ether);
        uint256 minted = _deposit(alice, 200 ether);
        vm.prank(alice);
        assertEq(vault.redeem(minted), 200 ether);
        assertEq(vault.totalAssets(), 0);
    }

    function test_DonationsCannotBeBorrowedAsDepositorLiquidity() public {
        _deposit(alice, 1_000 ether);
        _borrow(charlie, 1 ether, 900 ether);
        token.transfer(address(vault), 9_000 ether);
        assertEq(vault.totalAssets(), 1_000 ether);
        vm.expectRevert("TokenVault: insufficient liquidity");
        vm.prank(charlie);
        vault.borrow(101 ether);
    }

    function test_DepositRespectsMinimumShares() public {
        vm.expectRevert("TokenVault: insufficient shares received");
        vm.prank(alice);
        vault.deposit(100 ether, 100 ether * 1_000_000 + 1);
        assertEq(vault.totalShares(), 0);
    }

    function test_DepositBeforeRepaymentCannotCapturePastInterest() public {
        _deposit(alice, 1_000 ether);
        _borrow(charlie, 1 ether, 500 ether);
        vm.warp(block.timestamp + 365 days);
        assertEq(vault.totalAssets(), 1_040 ether);
        uint256 minted = _deposit(bob, 9_000 ether);
        uint256 assetsBeforeRepayment = vault.totalAssets();
        vm.prank(charlie);
        vault.repay(40 ether);
        assertEq(vault.totalAssets(), assetsBeforeRepayment);
        vm.prank(bob);
        uint256 redeemed = vault.redeem(minted);
        assertLe(redeemed, 9_000 ether);
        assertApproxEqAbs(redeemed, 9_000 ether, 1);
        assertApproxEqAbs(vault.depositBalance(alice), 1_040 ether, 1);
    }

    function test_FullRepaymentClearsDebtAndStopsInterest() public {
        _deposit(alice, 1_000 ether);
        _borrow(charlie, 1 ether, 500 ether);
        vm.warp(block.timestamp + 365 days);
        assertEq(vault.debtOf(charlie), 540 ether);
        vm.prank(charlie);
        assertEq(vault.repay(type(uint256).max), 540 ether);
        assertEq(vault.debtOf(charlie), 0);
        assertEq(vault.totalPrincipalBorrowed(), 0);
        vm.warp(block.timestamp + 365 days);
        assertEq(vault.totalAssets(), 1_040 ether);
        vm.prank(charlie);
        vault.removeCollateral(1 ether);
    }

    function test_MultipleBorrowersLeaveNoPhantomInterest() public {
        _deposit(alice, 2_000 ether);
        _borrow(charlie, 1 ether, 333 ether + 1);
        vm.warp(block.timestamp + 37 days + 1);
        _borrow(dana, 1 ether, 125 ether + 7);
        vm.warp(block.timestamp + 97 days + 3);
        vm.prank(charlie);
        vault.repay(10 ether);
        vm.warp(block.timestamp + 1 days + 13);
        vm.prank(dana);
        vault.repay(type(uint256).max);
        vm.warp(block.timestamp + 17);
        vm.prank(charlie);
        vault.repay(type(uint256).max);
        assertEq(vault.debtOf(charlie), 0);
        assertEq(vault.debtOf(dana), 0);
        assertEq(vault.totalPrincipalBorrowed(), 0);
        assertEq(vault.totalAssets(), token.balanceOf(address(vault)));
    }

    function test_FrequentAccrualDoesNotDiscardFractionalInterest() public {
        _deposit(alice, 1 ether);
        _borrow(charlie, 1 ether, 400_000);
        uint256 start = block.timestamp;
        for (uint256 i = 1; i <= 100; ++i) {
            vm.warp(start + i * 10);
            vm.prank(charlie);
            vault.removeCollateral(1);
        }
        assertEq(vault.debtOf(charlie), 400_001);
        vm.prank(charlie);
        vault.repay(type(uint256).max);
        assertEq(vault.totalAssets(), token.balanceOf(address(vault)));
    }

    function test_InterestAccruesForLoanOpenedAtTimestampZero() public {
        vm.warp(0);
        vault = new TokenVault(address(token), 2_000 ether);
        vm.prank(alice);
        token.approve(address(vault), type(uint256).max);
        vm.prank(charlie);
        token.approve(address(vault), type(uint256).max);
        _deposit(alice, 1_000 ether);
        _borrow(charlie, 1 ether, 500 ether);
        vm.warp(365 days);
        assertEq(vault.debtOf(charlie), 540 ether);
        assertEq(vault.totalAssets(), 1_040 ether);
    }

    function test_ExhaustedCollateralWritesOffDebtAndSharesLoss() public {
        uint256 aliceShares = _deposit(alice, 1_000 ether);
        uint256 bobShares = _deposit(bob, 1_000 ether);
        _borrow(charlie, 1 ether, 1_000 ether);
        vault.setEthPriceInILT(525 ether);
        uint256 ethBefore = dana.balance;
        vm.prank(dana);
        vault.liquidate(charlie, 500 ether);
        assertEq(dana.balance - ethBefore, 1 ether);
        assertEq(vault.debtOf(charlie), 0);
        assertEq(vault.totalPrincipalBorrowed(), 0);
        assertEq(vault.totalAssets(), 1_500 ether);
        assertApproxEqAbs(vault.depositBalance(alice), 750 ether, 1);
        assertApproxEqAbs(vault.depositBalance(bob), 750 ether, 1);
        vm.prank(alice);
        uint256 alicePaid = vault.redeem(aliceShares);
        vm.prank(bob);
        uint256 bobPaid = vault.redeem(bobShares);
        assertApproxEqAbs(alicePaid, bobPaid, 1);
    }

    function test_WriteoffClearsAccruedInterestAndFractions() public {
        _deposit(alice, 2_000 ether);
        _borrow(charlie, 1 ether, 1_000 ether);
        vm.warp(block.timestamp + 365 days + 13);
        vault.setEthPriceInILT(500 ether);
        uint256 repayment = (uint256(500 ether) * 10_000 + 10_499) / 10_500;
        vm.prank(dana);
        vault.liquidate(charlie, repayment);
        assertEq(vault.debtOf(charlie), 0);
        assertEq(vault.totalPrincipalBorrowed(), 0);
        assertEq(vault.totalAssets(), token.balanceOf(address(vault)));
        vm.warp(block.timestamp + 365 days);
        assertEq(vault.totalAssets(), token.balanceOf(address(vault)));
    }

    function test_CollateralCapDoesNotLeaveUnliquidatableDust() public {
        _deposit(alice, 10_000);
        vault.setEthPriceInILT(3_000 ether);
        _borrow(charlie, 1, 1_100);
        vault.setEthPriceInILT(525 ether + 1);
        vm.prank(dana);
        vault.liquidate(charlie, 501);
        (uint256 principal, uint256 interest,, uint256 collateral) = vault.loans(charlie);
        assertEq(principal, 0);
        assertEq(interest, 0);
        assertEq(collateral, 0);
        assertEq(vault.totalAssets(), 9_401);
    }

    function test_TinyLoanCanBeLiquidatedWhenCloseFactorWouldSeizeZero() public {
        _deposit(alice, 10);
        vault.setEthPriceInILT(4 ether);
        _borrow(charlie, 1, 2);
        vault.setEthPriceInILT(2 ether);
        vm.prank(dana);
        vault.liquidate(charlie, 2);
        assertEq(vault.debtOf(charlie), 0);
        assertEq(vault.totalPrincipalBorrowed(), 0);
        assertEq(vault.totalAssets(), 10);
    }

    function test_ZeroAssetVaultCanAcceptNewDepositsWithoutRevivingOldShares() public {
        _deposit(alice, 1_000);
        _borrow(charlie, 1 ether, 1_000);
        vault.setEthPriceInILT(1);
        vm.prank(dana);
        vault.liquidate(charlie, 1);
        vm.prank(alice);
        vault.withdraw(1);
        assertEq(vault.totalAssets(), 0);
        assertGt(vault.totalShares(), 0);
        uint256 minted = _deposit(bob, 1_000);
        vm.prank(bob);
        assertEq(vault.redeem(minted), 1_000);
        assertEq(vault.depositBalance(alice), 0);
    }

    function test_RevertWhenLoanExceedsLTV() public {
        _deposit(alice, 2_000 ether);
        vm.prank(charlie);
        vault.addCollateral{value: 1 ether}();
        vm.expectRevert("TokenVault: borrow exceeds 50% LTV");
        vm.prank(charlie);
        vault.borrow(1_001 ether);
    }

    function test_RevertWhenLiquidatingHealthyLoan() public {
        _deposit(alice, 1_000 ether);
        _borrow(charlie, 1 ether, 500 ether);
        vm.expectRevert("TokenVault: loan is healthy");
        vm.prank(dana);
        vault.liquidate(charlie, 250 ether);
    }

    function test_RevertWhenLiquidationExceedsCloseFactor() public {
        _deposit(alice, 2_000 ether);
        _borrow(charlie, 1 ether, 1_000 ether);
        vault.setEthPriceInILT(1_000 ether);
        vm.expectRevert("TokenVault: exceeds close factor");
        vm.prank(dana);
        vault.liquidate(charlie, 501 ether);
    }

    function test_RevertWhenRemovingRequiredCollateral() public {
        _deposit(alice, 1_000 ether);
        _borrow(charlie, 1 ether, 500 ether);
        vm.expectRevert("TokenVault: would exceed 50% LTV");
        vm.prank(charlie);
        vault.removeCollateral(1 ether);
    }

    function test_RevertWhenNonOwnerSetsPrice() public {
        vm.expectRevert("TokenVault: not owner");
        vm.prank(alice);
        vault.setEthPriceInILT(5_000 ether);
    }

    function testFuzz_DonationDoesNotChangeDepositorClaims(uint96 donation) public {
        donation = uint96(bound(donation, 1, 10_000 ether));
        _deposit(alice, 100 ether);
        uint256 claim = vault.depositBalance(alice);
        token.transfer(address(vault), donation);
        assertEq(vault.depositBalance(alice), claim);
        assertEq(vault.totalAssets(), 100 ether);
    }

    function testFuzz_AllBorrowersClosingLeavesNoPhantomAssets(
        uint96 firstLoan,
        uint96 secondLoan,
        uint32 firstElapsed,
        uint32 secondElapsed
    ) public {
        firstLoan = uint96(bound(firstLoan, 1_000_000_000, 900 ether));
        secondLoan = uint96(bound(secondLoan, 1_000_000_000, 900 ether));
        firstElapsed = uint32(bound(firstElapsed, 0, 365 days));
        secondElapsed = uint32(bound(secondElapsed, 0, 365 days));
        _deposit(alice, 2_000 ether);
        _borrow(charlie, 1 ether, firstLoan);
        vm.warp(block.timestamp + firstElapsed);
        _borrow(dana, 1 ether, secondLoan);
        vm.warp(block.timestamp + secondElapsed);
        uint256 partialPayment = vault.debtOf(charlie) / 3;
        vm.prank(charlie);
        vault.repay(partialPayment);
        vm.prank(dana);
        vault.repay(type(uint256).max);
        vm.warp(block.timestamp + 17);
        vm.prank(charlie);
        vault.repay(type(uint256).max);
        assertEq(vault.totalPrincipalBorrowed(), 0);
        assertEq(vault.debtOf(charlie), 0);
        assertEq(vault.debtOf(dana), 0);
        assertEq(vault.totalAssets(), token.balanceOf(address(vault)));
    }
}
